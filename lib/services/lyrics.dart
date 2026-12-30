import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart' show rootBundle;

import 'cues.dart';
export 'cues.dart';

import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:http/http.dart' as http;
import 'package:kuroshiro/kuroshiro.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:whisper_flutter_new/whisper_flutter_new.dart';

import '../models/track.dart';
import 'db_service.dart';
import 'offline.dart';

Future<List<Cue>> convertLyrics(List<Cue> lines) async {
  final useJapanese = lines.any(
    (x) => RegExp(r'[\u3040-\u30ff]').hasMatch(x.text),
  );
  if (useJapanese) return Isolate.run(() => readings(lines));
  if (!lines.any((x) => RegExp(r'[^\u0000-\u024f]').hasMatch(x.text)))
    return lines;
  final data = await rootBundle.loadString('assets/transliteration/blocks.txt');
  final blocks = <int, List<String>>{};
  final needed = lines.expand((c) => c.text.runes).map((n) => n >> 8).toSet();
  for (final block in data.split('\n')) {
    if (block.length < 4) continue;
    final id = int.parse(block.substring(0, 3), radix: 16);
    if (needed.contains(id)) blocks[id] = block.substring(4).split('\t');
  }
  for (final c in lines) {
    if (c.latin != c.text) continue;
    final out = StringBuffer();
    for (final n in c.text.runes) {
      final row = blocks[n >> 8];
      final col = n & 255;
      if (n <= 0x24f || row == null || col >= row.length || row[col].isEmpty) {
        out.writeCharCode(n);
      } else {
        out.write(row[col]);
        if (n >= 0x3400 && n <= 0x9fff) out.write(' ');
      }
    }
    c.latin = out.toString().trim();
  }
  return lines;
}

Future<List<Cue>> readings(List<Cue> lines) async {
  final jp = RegExp(r'[\u3040-\u30ff]');
  if (!lines.any((x) => jp.hasMatch(x.text))) return lines;
  final k = Kuroshiro();
  await k.init();
  for (final c in lines) {
    if (c.text != c.latin || c.text.isEmpty) continue;
    try {
      c.latin = expandVowels(
        await k.convert(c.text, to: ConvertTo.romaji, mode: ConvertMode.spaced),
      );
    } catch (_) {
      c.latin = c.text;
    }
  }
  return lines;
}

Future<void> storeLyrics(String key, List<Cue> lines) async {
  await (await DbService.db).insert('lyrics', {
    'id': key,
    'body': jsonEncode(lines.map((c) => c.json()).toList()),
  }, conflictAlgorithm: ConflictAlgorithm.replace);
}

Future<List<Cue>> lyricsFor(TrackItem t) async {
  final rows = await (await DbService.db).query(
    'lyrics',
    where: 'id=?',
    whereArgs: [t.trackKey],
  );
  if (rows.isNotEmpty) {
    final body = jsonDecode(rows.first['body'] as String) as List;
    return body.map((r) => Cue(r[0], r[1], r[2])).toList();
  }
  final title = t.title
      .replaceAll(
        RegExp(
          r'\s*[\[(](official|lyrics?|mv|audio|music video).*?[\])]',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
  final r = await http
      .get(
        Uri.https('lrclib.net', '/api/get', {
          'artist_name': t.artist,
          'track_name': title.startsWith(t.artist + ' - ')
              ? title.substring(t.artist.length + 3)
              : title,
        }),
      )
      .timeout(const Duration(seconds: 12));
  if (r.statusCode != 200) return [];
  final json = jsonDecode(utf8.decode(r.bodyBytes));
  final raw = parseLyrics(json['syncedLyrics'] ?? json['plainLyrics'] ?? '');
  final lines = await convertLyrics(raw);
  if (lines.isNotEmpty) await storeLyrics(t.trackKey, lines);
  return lines;
}

bool _running = false;
Future<List<Cue>> analyze(
  TrackItem t,
  List<Cue> base,
  bool Function() active, {
  File? localAudio,
}) async {
  if (_running) throw StateError('busy');
  _running = true;
  Directory? tmp;
  try {
    final source = localAudio ?? await Offline.find(t.trackKey);
    if (source == null || !await source.exists() || await source.length() == 0) {
      throw StateError('offline');
    }
    if (!active()) throw StateError('cancelled');
    tmp = await (await getTemporaryDirectory()).createTemp('mvt-');
    // Snapshot the complete local file so cache eviction or a track switch
    // cannot replace the source halfway through analysis.
    final stableAudio = await source.copy('${tmp.path}/input.audio');
    final wav = tmp.path + '/voice.wav';
    final whisper = Whisper(
      model: WhisperModel.tiny,
      downloadHost: 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main',
    );
    final heard = <Cue>[];
    for (int start = 0; active() && start < 1800; start += 30) {
      final job = await FFmpegKit.executeWithArguments([
        '-y',
        '-ss',
        '$start',
        '-i',
        stableAudio.path,
        '-t',
        '30',
        '-vn',
        '-ac',
        '1',
        '-ar',
        '16000',
        '-c:a',
        'pcm_s16le',
        wav,
      ]);
      if ((await job.getReturnCode())?.getValue() != 0)
        throw StateError('decode');
      if (!active() || await File(wav).length() < 1000) break;
      final response = await whisper.transcribe(
        transcribeRequest: TranscribeRequest(audio: wav, threads: 2),
      );
      for (final seg in response.segments ?? <WhisperTranscribeSegment>[]) {
        if (seg.text.trim().isNotEmpty)
          heard.add(
            Cue(seg.text.trim(), start * 1000 + seg.fromTs.inMilliseconds),
          );
      }
      if (await File(wav).length() < 959000) break;
    }
    if (!active() || heard.isEmpty) throw StateError('cancelled');
    final converted = await convertLyrics(heard);
    return alignCues(base, converted);
  } finally {
    _running = false;
    await tmp?.delete(recursive: true);
  }
}

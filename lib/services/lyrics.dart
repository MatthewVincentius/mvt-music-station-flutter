import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart' show rootBundle;

import 'cues.dart';
import 'lyrics_match.dart';
import 'japanese_readings.dart';
import 'japanese_dictionary.dart';
export 'cues.dart';

import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:http/http.dart' as http;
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

Future<void> storeLyrics(String key, List<Cue> lines) async {
  await (await DbService.db).insert('lyrics', {
    'id': key,
    'body': jsonEncode(lines.map((c) => c.json()).toList()),
  }, conflictAlgorithm: ConflictAlgorithm.replace);
}

class LyricsLookupException implements Exception {
  final String reason;
  const LyricsLookupException(this.reason);
}

DateTime? _lyricsRetryAt;
const _lyricsHeaders = {
  'User-Agent':
      'MVT Music Station Mobile 2.1.2 (https://github.com/MatthewVincentius/mvt-music-station-flutter)',
  'Accept': 'application/json',
};

Future<List<Cue>> lyricsFor(
  TrackItem t, {
  int? durationSec,
  bool Function()? isActive,
}) async {
  final rows = await (await DbService.db).query(
    'lyrics',
    where: 'id=?',
    whereArgs: [t.trackKey],
  );
  if (rows.isNotEmpty) {
    try {
      final body = jsonDecode(rows.first['body'] as String) as List;
      var saved = body.map((r) => Cue.fromJson(r as List<dynamic>)).toList();
      if (saved.any((c) => c.text.trim().isNotEmpty)) {
        if (needsJapaneseMigration(saved)) {
          try {
            final cached = saved;
            saved = await Isolate.run(() => readings(cached, migrateLegacy: true));
            if (isActive?.call() ?? true) {
              final db = await DbService.db;
              // Do not overwrite a manual edit saved while conversion ran.
              final count = await db.update('lyrics', {
                'body': jsonEncode(saved.map((c) => c.json()).toList()),
              }, where: 'id=? AND body=?', whereArgs: [t.trackKey, rows.first['body']]);
              if (count == 0) {
                final current = await db.query('lyrics',
                    where: 'id=?', whereArgs: [t.trackKey]);
                if (current.isNotEmpty) {
                  final newer = jsonDecode(current.first['body'] as String) as List;
                  saved = newer.map((r) => Cue.fromJson(r as List<dynamic>)).toList();
                }
              }
            }
          } catch (_) {
            // The cached lyrics remain available if the converter is unavailable.
          }
        }
        return saved;
      }
    } catch (_) {}
  }
  final sig = LyricsSignature.fromMetadata(
    t.title, t.artist, durationSec ?? t.durationSec,
  );
  if (sig.titles.isEmpty) return [];
  final cooldown = _lyricsRetryAt;
  if (cooldown != null && DateTime.now().isBefore(cooldown)) {
    throw const LyricsLookupException('rate limit');
  }
  final client = http.Client();
  var requests = 0;
  bool active() => isActive?.call() ?? true;
  Future<List<Object?>> fetch(String path, Map<String, String> query) async {
    if (!active()) return [];
    if (requests++ > 0) await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!active()) return [];
    final response = await client.get(
      Uri.https('lrclib.net', path, query), headers: _lyricsHeaders,
    ).timeout(const Duration(seconds: 6));
    if (response.statusCode == 429 || response.statusCode == 503) {
      final seconds = int.tryParse(response.headers['retry-after'] ?? '') ??
          (response.statusCode == 429 ? 60 : 5);
      _lyricsRetryAt = DateTime.now().add(Duration(seconds: seconds < 1 ? 1 : seconds));
      throw const LyricsLookupException('rate limit');
    }
    if (response.statusCode == 404 || response.statusCode == 400) return [];
    if (response.statusCode != 200) throw const LyricsLookupException('service');
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is List) return data;
    if (data is Map) return [data];
    return [];
  }

  LyricsChoice? best;
  void consider(Iterable<Object?> entries) {
    final found = chooseLyrics(sig, entries);
    if (found != null && (best == null || found.score > best!.score)) best = found;
  }
  try {
    if (sig.artists.isNotEmpty) {
      try {
        consider(await fetch('/api/get', {
          'track_name': sig.titles.first,
          'artist_name': sig.artists.first,
          if (t.album.isNotEmpty) 'album_name': t.album,
          if (sig.duration > 0 && sig.duration <= 3600)
            'duration': sig.duration.toString(),
        }));
      } on TimeoutException {} on FormatException {}
    }
    if (best?.timed != true) {
      for (final query in sig.queries.take(3)) {
        if (!active()) return [];
        try {
          consider(await fetch('/api/search', {'q': query}));
        } on TimeoutException {} on FormatException {} on LyricsLookupException {
          if (best != null) break;
          rethrow;
        }
        if (best?.timed == true) break;
      }
    }
    final selection = best;
    if (selection == null || !active()) return [];
    var lines = selection.lines;
    try {
      lines = await convertLyrics(lines);
    } catch (_) {
      // Transliteration can fail on device; still display the original text.
    }
    if (lines.isNotEmpty && active()) await storeLyrics(t.trackKey, lines);
    return lines;
  } finally {
    client.close();
  }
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
    // The current mobile Whisper wrapper supplies text and timestamps, not
    // independently scored phonetic alternatives. It can align timings, but
    // must not use the same ambiguous kanji transcript to override any reading.
    final converted = await convertLyrics(heard);
    return alignCues(base, converted);
  } finally {
    _running = false;
    await tmp?.delete(recursive: true);
  }
}

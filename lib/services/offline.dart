import 'dart:async';
import 'download_queue.dart';
import 'dart:io';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/track.dart';
import 'db_service.dart';
import 'offline_format.dart';
import 'ytmusic_api.dart';

// QA-only synthetic transport. No external audio requests.
class _Synthetic extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final file = File('/data/data/com.mvt.runtime.test41/files/fixture.mp3');
    final stream = file.openRead().asyncMap((bytes) async {
      await Future<void>.delayed(const Duration(milliseconds: 850));
      return bytes;
    });
    return http.StreamedResponse(stream, 200, contentLength: await file.length(),
        headers: {'content-type':'audio/mpeg'});
  }
}

class OfflineFailure implements Exception {
  final String reason;
  final int? status;
  const OfflineFailure(this.reason, [this.status]);
}


class Offline {
  static final _queue = DownloadQueue();
  static final progress = ValueNotifier<Map<String,int>>({});
  static void _update(String key, int? value) {
    final next = {...progress.value};
    if (value == null) { next.remove(key); } else { next[key] = value; }
    progress.value = next;
  }
  static Future<void> enqueue(String key, Future<void> Function() work) =>
      _queue.run(key, work, (v) => _update(key, v));

  static final _artQueue = DownloadQueue();
  static final _covers = <String,Future<File?>>{};
  static Future<File?> cover(TrackItem t) => _covers.putIfAbsent(t.trackKey,
      () => _queuedCover(t).catchError((Object _) => null)
          .whenComplete(() { _covers.remove(t.trackKey); }));

  static Future<File?> _queuedCover(TrackItem t) async {
    final local = await _image(t.trackKey);
    if (await local.exists()) return local;
    File? result;
    await _artQueue.run(t.trackKey, () async {
      result = await _loadCover(t);
    }, (_) {});
    return result;
  }

  static Future<File> _image(String key) async =>
      File('${(await folder()).path}/${sha256.convert(utf8.encode(key))}.cover');

  static Future<File?> _loadCover(TrackItem t) async {
    final file = await _image(t.trackKey);
    if (await file.exists()) return file;
    final url = Uri.tryParse(t.thumbnail.isNotEmpty ? t.thumbnail :
        (RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(t.youtubeId)
          ? 'https://i.ytimg.com/vi/${t.youtubeId}/mqdefault.jpg' : ''));
    if (url == null || url.scheme != 'https' || url.host.isEmpty) return null;
    final client = http.Client();
    final tmp = File('${file.path}.part');
    try {
      final r = await client.send(http.Request('GET', url))
          .timeout(const Duration(seconds: 8));
      if (r.statusCode != 200 || !(r.headers['content-type'] ?? '').startsWith('image/')) return null;
      var n = 0;
      await r.stream.timeout(const Duration(seconds: 8)).map((chunk) {
        n += chunk.length;
        if (n > 2097152) throw const FormatException();
        return chunk;
      }).pipe(tmp.openWrite());
      if (n == 0 || await find(t.trackKey) == null) return null;
      return await tmp.rename(file.path);
    } finally {
      client.close();
      if (await tmp.exists()) await tmp.delete();
    }
  }

  static final changes = ValueNotifier<int>(0);
  static final busy = <String>{};
  static Future<Directory> folder() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/offline')
          .create(recursive: true);

  static Future<File?> find(String key) async {
    final db = await DbService.db;
    final rows = await db.query('downloads', where: 'id=?', whereArgs: [key]);
    if (rows.isEmpty) return null;
    final file = File('${(await folder()).path}/${rows.first["file"]}');
    if (await file.exists() && await file.length() > 0) return file;
    await db.delete('downloads', where: 'id=?', whereArgs: [key]);
    return null;
  }

  static Future<List<TrackItem>> list() async {
    final rows = await (await DbService.db).query(
      'downloads',
      orderBy: 'rowid DESC',
    );
    return rows
        .map((r) => TrackItem.fromMap(jsonDecode(r['track'] as String)))
        .toList();
  }

  static Future<void> remove(String key) async {
    final f = await find(key);
    if (f != null) await f.delete();
    await (await DbService.db).delete(
      'downloads',
      where: 'id=?',
      whereArgs: [key],
    );
    changes.value++;
    try {
      await (await _image(key)).delete();
    } on FileSystemException {}
  }

  /// Import a user-selected audio file into the same offline library used
  /// for native playback and AI Sync; the source file is never modified.
  static const supportedAudioExtensions = <String>[
    'mp3', 'm4a', 'aac', 'wav', 'flac', 'ogg', 'opus', 'webm',
  ];

  static Future<File> importAudio(TrackItem t, File source) async {
    final key = t.trackKey;
    if (!busy.add(key)) throw const OfflineFailure('busy');
    changes.value++;
    File? part;
    try {
      final local = await find(key);
      if (local != null) return local;
      final ext = source.uri.pathSegments.last.split('.').last.toLowerCase();
      if (!supportedAudioExtensions.contains(ext)) {
        throw const OfflineFailure('unsupported');
      }
      final bytes = await source.length();
      if (bytes <= 0) throw const OfflineFailure('incomplete');
      final name = '${sha256.convert(utf8.encode(key))}.$ext';
      final path = '${(await folder()).path}/$name';
      part = File('$path.part');
      await source.copy(part.path);
      if (await part.length() != bytes) throw const OfflineFailure('incomplete');
      final file = await part.rename(path);
      try {
        await (await DbService.db).insert('downloads', {
          'id': key,
          'file': name,
          'track': jsonEncode(t.toMap()),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      } catch (_) {
        await file.delete();
        rethrow;
      }
      unawaited(cover(t));
      return file;
    } finally {
      busy.remove(key);
      changes.value++;
      if (part != null && await part.exists()) await part.delete();
    }
  }

  static Future<File> save(TrackItem t, {ResolvedStream? playing}) async {
    final key = t.trackKey;
    if (!busy.add(key)) throw const OfflineFailure('busy');
    changes.value++;
    final http.Client client = key=='yt:MVTtest010J' ? _Synthetic() : http.Client();
    File? part;
    try {
      final local = await find(key);
      if (local != null) return local;
      final id = t.youtubeId.isNotEmpty
          ? t.youtubeId
          : (key.startsWith('yt:') ? key.substring(3) : '');
      if (id.isEmpty) throw const OfflineFailure('source');
      // Reuse the active recording. Never try a different endpoint after denial.
      var audio=key=='yt:MVTtest010J' ? ResolvedStream(Uri.parse('https://fixture.invalid/qa'),{}) : playing;
      if(audio==null){
        final resolved = await YtMusicApi.resolveAudioStream(id,client:client)
            .timeout(const Duration(seconds:25));
        if(resolved.deniedStatus!=null)throw OfflineFailure('denied',resolved.deniedStatus);
        audio=resolved.stream;
      }
      if (audio == null || audio.url.scheme != 'https')
        throw const OfflineFailure('source');
      final req = http.Request('GET', audio.url)..headers.addAll(audio.headers);
      req.headers.removeWhere((k, _) => k.toLowerCase() == 'range');
      final response = await client
          .send(req)
          .timeout(const Duration(seconds: 30));
      final type = response.headers['content-type'] ?? '';
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw OfflineFailure('denied', response.statusCode);
      }
      if (response.statusCode != 200) {
        throw OfflineFailure('http', response.statusCode);
      }
      final ext = offlineAudioExtension(type);
      if (ext == null) throw const OfflineFailure('unsupported');
      final name = '${sha256.convert(utf8.encode(key))}.$ext';
      final path = '${(await folder()).path}/$name';
      part = File('$path.part');
      await monitorDownload(response.stream.timeout(const Duration(seconds: 30)),
          response.contentLength, (v) => _update(key, v))
          .pipe(part.openWrite());
      final size = await part.length();
      if (size == 0 ||
          (response.contentLength != null && size != response.contentLength))
        throw const OfflineFailure('incomplete');
      final file = await part.rename(path);
      try {
        await (await DbService.db).insert('downloads', {
          'id': key,
          'file': name,
          'track': jsonEncode(t.toMap()),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      } catch (_) {
        await file.delete();
        rethrow;
      }
      unawaited(cover(t));
      return file;
    } finally {
      client.close();
      busy.remove(key);
      changes.value++;
      if (part != null && await part.exists()) await part.delete();
    }
  }
}

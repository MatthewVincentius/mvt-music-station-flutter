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

class OfflineFailure implements Exception {
  final String reason;
  final int? status;
  const OfflineFailure(this.reason, [this.status]);
}


class Offline {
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
    final client = http.Client();
    File? part;
    try {
      final local = await find(key);
      if (local != null) return local;
      final id = t.youtubeId.isNotEmpty
          ? t.youtubeId
          : (key.startsWith('yt:') ? key.substring(3) : '');
      if (id.isEmpty) throw const OfflineFailure('source');
      // Reuse the active recording. Never try a different endpoint after denial.
      var audio=playing;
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
      await response.stream
          .timeout(const Duration(seconds: 30))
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
      return file;
    } finally {
      client.close();
      busy.remove(key);
      changes.value++;
      if (part != null && await part.exists()) await part.delete();
    }
  }
}

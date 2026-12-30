import 'dart:async';
import 'dart:io';

/// Temporary player files only. User downloads live in a different directory.
class PlaybackCache {
  PlaybackCache(
    this.root, {
    this.limit = 96 * 1024 * 1024,
    this.budget = const Duration(seconds: 4),
  });
  final Future<Directory> Function() root;
  final int limit;
  final Duration budget;
  static const _extensions = ['m4a', 'webm', 'mp3', 'ogg', 'wav', 'flac'];
  final _jobs = <String, Future<File?>>{};
  final _clients = <String, HttpClient>{};
  final _owned = RegExp(
    r'^[a-zA-Z0-9_-]{1,128}\.(m4a|webm|mp3|ogg|wav|flac|part)$',
  );
  static final _valid = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');

  Future<Directory> _directory() async =>
      Directory((await root()).path + '/mvt-playback-v1')
          .create(recursive: true);

  final _saving = <String>{};
  Future<File?> forDownload(String key, Future<File?> Function() lookup) async {
    _saving.add(key);
    try {
      return await lookup();
    } finally {
      _saving.remove(key);
    }
  }

  void cancelExcept(String? keep) {
    for (final key in _clients.keys.toList()) {
      if (key != keep && !_saving.contains(key)) _clients[key]?.close(force: true);
    }
  }

  Future<File?> find(String key) async {
    if (!_valid.hasMatch(key)) return null;
    try {
      final d = await _directory();
      for (final ext in _extensions) {
        final file = File('${d.path}/$key.$ext');
        if (await file.exists() && await file.length() > 10000) {
          try {
            await file.setLastModified(DateTime.now());
          } on FileSystemException {}
          return file;
        }
      }
    } on FileSystemException {}
    return null;
  }

  /// Look only for existing complete audio files. No network transfer is
  /// started by saving or analysing a file already present on this device.
  Future<File?> findForLocalUse(
    String trackKey,
    String videoId,
    Future<File?> Function(String) findSaved,
  ) async {
    final saved = await findSaved(trackKey);
    if (saved != null) return saved;
    if (videoId.isEmpty) return null;
    // A tap during startup should share the transfer already in progress.
    final pending = _jobs[videoId];
    if (pending != null) {
      final file = await pending;
      if (file != null) return file;
    }
    return find(videoId);
  }

  Future<File?> fetch(String key, Uri uri, Map<String, String> headers) {
    if (!_valid.hasMatch(key) || uri.path.endsWith('.m3u8'))
      return Future.value(null);
    return _jobs.putIfAbsent(
      key,
      () => _transfer(key, uri, headers).whenComplete(() {
        _jobs.remove(key);
      }),
    );
  }

  Future<File?> _transfer(
    String key,
    Uri uri,
    Map<String, String> headers,
  ) async {
    final client = HttpClient()..autoUncompress = false;
    _clients[key] = client;
    final timer = Timer(budget, () => client.close(force: true));
    File? part;
    try {
      final d = await _directory();
      final request = await client.getUrl(uri);
      headers.forEach((k, v) {
        if (k.toLowerCase() != 'range') request.headers.set(k, v);
      });
      final response = await request.close();
      if (response.statusCode == 401 ||
          response.statusCode == 403 ||
          response.statusCode == 404 ||
          response.statusCode == 410) {
        throw RejectedAudio(response.statusCode);
      }
      final bytes = response.contentLength;
      if (response.statusCode != 200 || bytes <= 10000 || bytes > limit ~/ 3)
        return null;
      final ext = switch (response.headers.contentType?.mimeType) {
        'audio/mp4' || 'audio/x-m4a' => 'm4a',
        'audio/webm' => 'webm',
        'audio/mpeg' => 'mp3',
        'audio/ogg' => 'ogg',
        'audio/wav' => 'wav',
        'audio/flac' => 'flac',
        _ => null,
      };
      if (ext == null) return null;
      part = File('${d.path}/$key.part');
      final output = part.openWrite();
      final clock = Stopwatch()..start();
      try {
        int total = 0;
        await for (final chunk in response) {
          total += chunk.length;
          // On slow links let the native player stream instead of waiting
          // for the entire file or using a second background download.
          final elapsed = clock.elapsedMilliseconds;
          if (elapsed > 550 && elapsed * bytes > budget.inMilliseconds * total)
            return null;
          output.add(chunk);
          if (_crossedFlushBoundary(total, chunk.length)) await output.flush();
        }
      } finally {
        await output.close();
      }
      if (await part.length() != bytes) return null;
      await _trim(d, bytes);
      return await part.rename('${d.path}/$key.$ext');
    } on RejectedAudio {
      rethrow;
    } catch (_) {
      return null;
    } finally {
      timer.cancel();
      client.close(force: true);
      _clients.remove(key);
      if (part != null) {
        try {
          await part.delete();
        } on FileSystemException {}
      }
    }
  }

  bool _crossedFlushBoundary(int bytes, int chunk) =>
      (bytes >> 18) != ((bytes - chunk) >> 18);

  Future<void> _trim(Directory dir, int incoming) async {
    final old = <(File, FileStat)>[];
    await for (final f in dir.list(followLinks: false)) {
      if (f is! File) continue;
      final name = f.uri.pathSegments.last;
      if (!_owned.hasMatch(name)) continue;
      if (name.endsWith('.part')) {
        if (!_jobs.containsKey(name.split('.').first)) await f.delete();
        continue;
      }
      final info = await f.stat();
      incoming += info.size;
      old.add((f, info));
    }
    old.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    for (final entry in old) {
      if (incoming <= limit) break;
      await entry.$1.delete();
      incoming -= entry.$2.size;
    }
  }
}

class RejectedAudio implements Exception {
  final int status;
  const RejectedAudio([this.status=0]);
}

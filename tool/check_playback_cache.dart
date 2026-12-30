import '../lib/services/download_queue.dart';
import 'dart:io';

import '../lib/services/playback_cache.dart';
import '../lib/services/offline_format.dart';

void check(bool ok, String why) {
  if (!ok) throw StateError(why);
}

Future<void> main() async {
  final root = await Directory.systemTemp.createTemp('mvt-cache-test-');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var calls = 0;
  server.listen((request) async {
    calls++;
    final response = request.response;
    try {
      switch (request.uri.path) {
        case '/reject':
          response.statusCode = 403;
          break;
        case '/invalid':
          response.headers.contentType = ContentType.html;
          response.add(List.filled(16000, 1));
          break;
        case '/slow':
          await Future<void>.delayed(const Duration(milliseconds: 300));
          break;
        case '/partial':
          response.headers.contentType = ContentType('audio', 'mp4');
          response.contentLength = 20000;
          response.add(List.filled(12000, 1));
          break;
        default:
          response.headers.contentType = ContentType('audio', 'mp4');
          response.contentLength = 20000;
          response.add(List.filled(20000, 1));
      }
      await response.close();
    } catch (_) {}
  });
  Uri url(String path) => Uri.http('127.0.0.1:${server.port}', path);
  try {
    final cache = PlaybackCache(() async => root, limit: 60000);
    final first = await Future.wait([
      cache.fetch('A', url('/ok'), {}),
      cache.fetch('A', url('/ok'), {}),
    ]);
    check(
      calls == 1 &&
          first.first != null &&
          first.first!.path == first.last!.path,
      'one transfer per track',
    );
    final again = PlaybackCache(() async => root, limit: 60000);
    check(
      (await again.find('A'))?.path == first.first!.path && calls == 1,
      'warm replay',
    );
    final saved = File('${root.path}/saved.wav');
    await saved.writeAsBytes(List.filled(16000, 7));
    check(
      (await cache.findForLocalUse('track:A', 'A', (key) async {
                check(key == 'track:A', 'offline identity');
                return saved;
              }))?.path ==
              saved.path &&
          calls == 1,
      'prefer saved offline source without network',
    );
    check(
      (await cache.findForLocalUse('track:A', 'A', (_) async => null))?.path ==
              first.first!.path &&
          calls == 1,
      'reuse complete playback cache without network',
    );
    check(
      await cache.findForLocalUse(
                'track:missing',
                'missing',
                (_) async => null,
              ) ==
              null &&
          calls == 1,
      'no stream resolution for missing local source',
    );
    var denied = false;
    try {
      await cache.fetch('B', url('/reject'), {});
    } on RejectedAudio {
      denied = true;
    }
    check(denied && await cache.find('B') == null, 'expired URL');
    check(await cache.fetch('C', url('/invalid'), {}) == null, 'HTML rejected');
    check(
      await cache.fetch('D', url('/partial'), {}) == null &&
          await cache.find('D') == null,
      'truncated transfer',
    );
    final fast = PlaybackCache(
      () async => root,
      budget: const Duration(milliseconds: 60),
    );
    check(await fast.fetch('E', url('/slow'), {}) == null, 'deadline');
    check(await cache.fetch('../bad', url('/ok'), {}) == null, 'invalid key');
    for (final key in ['B', 'C', 'D']) {
      await Future<void>.delayed(const Duration(milliseconds: 12));
      await cache.fetch(key, url('/ok'), {});
    }
    check(
      await cache.find('A') == null && await cache.find('D') != null,
      'eviction',
    );
    check(
      !await root.list(recursive: true).any((f) => f.path.endsWith('.part')),
      'no partial files',
    );
    check(offlineAudioExtension('audio/mpeg') == 'mp3', 'MP3 suffix');
    check(
      offlineAudioExtension('audio/mp4; codecs=mp4a') == 'm4a',
      'M4A media type parameters',
    );
    check(offlineAudioExtension('text/html') == null, 'reject HTML');
    final before = calls;
    final inProgress = cache.fetch('Share', url('/ok'), {});
    final tapped = cache.findForLocalUse(
      'yt:Share',
      'Share',
      (_) async => null,
    );
    check(
      (await tapped)?.path == (await inProgress)?.path && calls == before + 1,
      'Download joins playback',
    );
    final deniedJob = cache.fetch('Denied', url('/reject'), {});
    final deniedTap = cache.findForLocalUse(
      'yt:Denied',
      'Denied',
      (_) async => null,
    );
    final states = await Future.wait(
      [deniedJob, deniedTap].map((job) async {
        try {
          await job;
          return 0;
        } on RejectedAudio catch (e) {
          return e.status;
        }
      }),
    );
    check(
      states.every((s) => s == 403) && calls == before + 2,
      'denied once without fallback',
    );
    final pinned = cache.fetch('Pinned', url('/ok'), {});
    final save = cache.forDownload('Pinned', () => pinned);
    cache.cancelExcept('NextSong');
    check(await save != null, 'switching tracks preserves the save');
    final events = <int>[];
    final bytes = await monitorDownload(Stream.fromIterable([[1,2],[3,4]]),
        4, events.add).expand((x)=>x).toList();
    check(bytes.join() == '1234' && events.join(',')=='0,50,100', 'real byte progress');
    events.clear();
    await monitorDownload(Stream.fromIterable([[0]]),null,events.add).drain();
    check(events.join(',')=='0,100', 'unknown length');
    final q=DownloadQueue();
    final order = <String>[];
    await Future.wait([
      q.run('one', () async {order.add('a');await Future<void>.delayed(Duration.zero);order.add('b');}, (_){}),
      q.run('one', () async {order.add('duplicate');}, (_){}),
      q.run('two', () async {order.add('c');}, (_){}),
    ]);
    check(order.join()=='abc','no duplicate or competing saves');
    print('21 cache/offline checks passed');
  } finally {
    await server.close(force: true);
    await root.delete(recursive: true);
  }
}

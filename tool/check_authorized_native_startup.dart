import 'dart:async';
import 'dart:io';

import '../lib/services/playback_attempt.dart';

int passed = 0;
void check(bool condition, String description) {
  if (!condition) throw StateError(description);
  passed++;
}

Future<void> main() async {
  final strict = NativeStartupPolicy.forSource(authorizedMedia:false);
  final allowed = NativeStartupPolicy.forSource(authorizedMedia:true);
  check(strict.sourceSetup == const Duration(seconds:4) &&
      strict.firstSample == const Duration(seconds:3) &&
      strict.buffering == const Duration(seconds:12),
      'unverified/provider routes retain original deadline');
  check(allowed.sourceSetup == const Duration(seconds:8) &&
      allowed.firstSample == const Duration(seconds:6) &&
      allowed.buffering == const Duration(seconds:20),
      'authorized media has more tolerance, all limits remain finite');

  // This is loopback-only original test bytes, not a copyrighted recording
  // or a provider request. Delay the HTTP headers and first data independently.
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4,0);
  server.listen((request) async {
    await Future<void>.delayed(const Duration(milliseconds:4300));
    request.response.contentLength = 2;
    request.response.bufferOutput = false;
    request.response.add([0]); // synthetic header marker
    await request.response.flush();
    await Future<void>.delayed(const Duration(milliseconds:3300));
    request.response.add([42]); // synthetic first data byte
    await request.response.close();
  });
  final client = HttpClient();
  try {
    final request = await client.getUrl(
        Uri.parse('http://127.0.0.1:${server.port}/authorized-fixture'));
    final headerClock = Stopwatch()..start();
    final response = await allowed.waitForSource(request.close());
    final headerMs = headerClock.elapsedMilliseconds;
    check(response.statusCode == 200 && headerMs >= strict.sourceSetup.inMilliseconds &&
        headerMs < allowed.sourceSetup.inMilliseconds,
        'slow authorized headers arrive within tolerant source limit');
    final stream = StreamIterator<List<int>>(response);
    try {
      check(await stream.moveNext() && stream.current.length == 1 &&
          stream.current.single == 0,'received separate fixture header marker');
      final sampleClock = Stopwatch()..start();
      check(await allowed.waitForFirstSample(stream.moveNext()) &&
          stream.current.single == 42,'delayed authorized first sample accepted');
      final sampleMs=sampleClock.elapsedMilliseconds;
      check(sampleMs >= strict.firstSample.inMilliseconds &&
          sampleMs < allowed.firstSample.inMilliseconds,
          'authorized first data arrives after strict but before tolerant limit');
      print('Authorized loopback fixture: headers=${headerMs}ms first sample=${sampleMs}ms');
    } finally {
      await stream.cancel();
    }
  } finally {
    client.close(force:true);
    await server.close(force:true);
  }

  final attempt=PlaybackAttempt();
  final intent=PlaybackIntent()..begin();
  final id=attempt.begin(const Duration(seconds:20),(_){});
  final delayed=Completer<bool>();
  check(intent.pause(starting:true,hasSource:false)==TransportAction.cancelStartup &&
      !intent.requested,'explicit Pause during startup cancels the current attempt');
  attempt.cancel();
  delayed.complete(true);
  final result=await allowed.waitForFirstSample(delayed.future);
  check(result && !attempt.current(id) && !intent.requested,
      'late authorized sample cannot restart a cancelled selection/task');
  final oldId=attempt.begin(const Duration(seconds:20),(_){});
  attempt.cancel();
  check(!attempt.current(oldId) && !attempt.waiting,'task removal invalidates deadline');
  check(webEmbedOrigin('com.mvt.musicstation.mvt_music_station') ==
      'https://com.mvt.musicstation.mvt_music_station',
      'truthful app identity is HTTPS plus actual OS package');
  var refused=false;
  try {
    webEmbedOrigin('https://example.invalid/unknown');
  } on FormatException { refused=true; }
  check(refused,'reject arbitrary URL instead of actual package identity');
  print('$passed authorized native startup and identity checks passed');
}

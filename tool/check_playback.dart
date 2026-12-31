import 'dart:async';

import '../lib/services/playback_attempt.dart';

void check(bool ok, String name) {
  if (!ok) throw StateError(name);
}

Future<void> main() async {
  final a = PlaybackAttempt();
  int failures = 0;
  int begin() => a.begin(const Duration(seconds: 1), (_) => failures++);
  var id = begin();
  final calls = <String>[];
  final late = Completer<String?>();
  final ok = await a.trySources<String>(
    id,
    [() => late.future, () async => 'failed', () async => 'works'],
    (v) async {
      calls.add(v);
      return v == 'works';
    },
    stagger: const Duration(milliseconds: 3),
  );
  check(
    ok && calls.join(',') == 'failed,works',
    'stalled primary and secondary failure',
  );
  late.complete('late');
  a.started();
  check(!a.waiting && failures == 0, 'success cancels deadline');
  final slow = Completer<String?>();
  final old = a.trySources<String>(begin(), [() => slow.future], (v) async {
    calls.add(v);
    return true;
  });
  begin();
  id = begin();
  slow.complete('old');
  check(!await old && !calls.contains('old'), 'A-B-A race');
  check(
    !await a.trySources<String>(
      id,
      [() async => throw Exception(), () async => null],
      (v) async => true,
      stagger: Duration.zero,
    ),
    'all sources fail',
  );
  a.begin(const Duration(milliseconds: 10), (request) {
    failures++;
    a.cancel();
  });
  await Future<void>.delayed(const Duration(milliseconds: 30));
  check(failures == 1 && !a.waiting, 'timeout propagates once');
  int extra = 0;
  check(
    await a.trySources<String>(
      begin(),
      [
        () async => 'first',
        () async {
          extra++;
          return 'other';
        },
      ],
      (v) async => true,
      stagger: const Duration(milliseconds: 5),
    ),
    'fast primary',
  );
  await Future<void>.delayed(const Duration(milliseconds: 15));
  check(extra == 0, 'do not waste network on quick start');
  a.cancel();
  // Removing the app task must also cancel a pending startup so a late
  // provider response cannot restart audio after the user closes the app.
  final pendingStop = Completer<String?>();
  final stopped = a.trySources<String>(begin(), [() => pendingStop.future], (
    v,
  ) async {
    calls.add(v);
    return true;
  });
  a.cancel();
  pendingStop.complete('after task removed');
  check(
    !await stopped && !a.waiting && !calls.contains('after task removed'),
    'task removal cancels pending startup',
  );
  check(
    PlaybackIssue.classify('HTTP 403', started: true) == PlaybackIssue.denied,
    'access denied',
  );
  check(
    PlaybackIssue.classify(TimeoutException('load'), started: false) ==
        PlaybackIssue.timeout,
    'timeout',
  );
  check(
    PlaybackIssue.classify(TimeoutException('buffer'), started: true) ==
        PlaybackIssue.buffering,
    'stall',
  );
  check(
    PlaybackIssue.classify('decoder', started: true) == PlaybackIssue.format,
    'format',
  );
  check(
    PlaybackIssue.classify('unknown', started: true) ==
        PlaybackIssue.interrupted,
    'interrupted',
  );
  check(
    retryPoint(
          const Duration(seconds: 9),
          const Duration(minutes: 3),
        ).inSeconds ==
        9,
    'resume at nine seconds',
  );
  check(
    retryPoint(const Duration(seconds: 9), const Duration(seconds: 9)) ==
        Duration.zero,
    'restart at end',
  );
  final intent = PlaybackIntent();
  intent.begin();
  check(intent.requested, 'start advertises foreground playback before first sample');
  check(intent.play(hasTrack:true, hasSource:false, loading:true, failed:false) ==
      TransportAction.none, 'duplicate media play during lookup never restarts');
  check(intent.play(hasTrack:true, hasSource:true, loading:true, failed:false) ==
      TransportAction.none, 'duplicate media play during rebuffer never restarts');
  check(intent.pause(starting:false, hasSource:true) == TransportAction.pause &&
      !intent.requested, 'pause existing stream during buffering');
  check(intent.pause(starting:false, hasSource:true) == TransportAction.none,
      'duplicate pause does not reload');
  check(intent.play(hasTrack:true, hasSource:true, loading:false, failed:false) ==
      TransportAction.resume && intent.requested, 'resume same native or web source');
  check(intent.pause(starting:true, hasSource:false) ==
      TransportAction.cancelStartup && !intent.requested, 'pause startup cancels resolver');
  check(intent.play(hasTrack:true, hasSource:false, loading:false, failed:false) ==
      TransportAction.retry, 'explicit play after cancelled startup selects once');
  intent.clear();
  check(intent.play(hasTrack:true, hasSource:false, loading:false, failed:true) ==
      TransportAction.retry, 'explicit failed-source retry');
  intent.clear();
  check(intent.play(hasTrack:false, hasSource:false, loading:false, failed:false) ==
      TransportAction.none && !intent.requested, 'no media after task removal');
  print('25 playback checks passed');
}

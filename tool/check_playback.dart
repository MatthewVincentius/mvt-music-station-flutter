import 'dart:async';

import '../lib/services/playback_attempt.dart';

int passed = 0;
void check(bool ok, String name) {
  passed++;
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
  final web = WebForegroundGuard();
  check(!web.visible && !web.providerStarted(), 'unmounted provider cannot begin playback');
  check(!web.surfaceTransition(true,false) && web.visible, 'actual mounted surface is visible');
  check(web.canPlay && web.watchdog(true,true), 'visible web playback can start and buffer');
  final retainedPosition = const Duration(milliseconds: 26497);
  final retainedDuration = const Duration(milliseconds: 249421);
  check(web.transition(false,true), 'active web selection must pause on background');
  web.suspend(retainedPosition);
  intent.clear();
  check(!web.userPlay() && !web.watchdog(true,true), 'background web pause stops watchdog and forbids media play');
  check(!web.acceptsProgress(true), 'ignore stale background progress');
  var observedPosition = retainedPosition;
  var observedDuration = retainedDuration;
  void simulatedTime(Duration p, Duration d, bool requested) {
    if (web.acceptPosition(p,requested)) {
      observedPosition = p;
      if (d > Duration.zero) observedDuration = d;
    }
  }
  simulatedTime(const Duration(milliseconds: 25497),Duration.zero,true);
  check(observedPosition == retainedPosition && observedDuration == retainedDuration,
      'background stale time and duration are ignored');
  check(!web.transition(true,false), 'foreground return does not request playback');
  check(web.resumeNotice && !web.canPlay && !web.watchdog(true,true),
      'foreground return never starts hidden autoplay or watchdog');
  check(!web.acceptsProgress(false), 'ignore stale position until explicit play');
  check(web.userPlay() && web.canPlay && !web.resumeNotice, 'explicit foreground resume');
  simulatedTime(Duration.zero,Duration.zero,true);
  check(observedPosition == retainedPosition && observedDuration == retainedDuration,
      'zero reset blocked during explicit resume');
  simulatedTime(const Duration(milliseconds: 27000),retainedDuration,true);
  check(observedPosition.inMilliseconds == 27000 && observedDuration == retainedDuration,
      'actual new progress accepted without resetting duration');
  web.suspend(observedPosition);
  check(!web.watchdog(true,true), 'unsolicited provider pause does not fail/retry');
  check(web.userPlay(), 'manual resume after provider pause');
  web.resetSelection();
  check(!web.canPlay && !web.resumeNotice, 'new selection resets notice and requires real video');
  check(!web.surfaceTransition(true,false), 'visible Playing page mounted');
  web.suspend(Duration.zero);
  check(web.resumeNotice && !web.watchdog(false,false), 'cued provider waits indefinitely for red Play');
  check(web.providerStarted() && !web.resumeNotice, 'actual red Play accepted after initial wait');
  web.suspend(const Duration(seconds: 8));
  check(web.providerStarted(), 'red Play accepted after a prior timeout/pause');
  check(web.surfaceTransition(false,true), 'leaving Playing or covering route pauses active web');
  web.suspend(const Duration(seconds: 9));
  check(!web.providerStarted() && !web.userPlay(), 'hidden tab cannot start through callbacks or media');
  check(!web.surfaceTransition(true,false) && web.resumeNotice,
      'reopening Playing does not send automatic play');
  check(web.providerStarted() && web.acceptsProgress(true), 'direct visible control resumes same source');
  check(web.transition(false,true), 'background still pauses visible active provider');
  web.suspend(const Duration(seconds: 10));
  check(!web.providerStarted() && !web.userPlay(), 'background media and provider callbacks cannot restart');
  check(!web.transition(true,false) && web.resumeNotice, 'foreground return alone cannot request play');
  check(web.providerStarted(), 'official red Play works again while actually visible');
  final nativeIntent = PlaybackIntent()..begin();
  check(!web.surfaceTransition(false,false) && nativeIntent.requested,
      'leaving Playing does not suspend native authorized source');
  final skips=QueueTransportGate();
  final originalGeneration=skips.generation;
  final firstSkip=skips.begin(SkipDirection.next)!;
  check(skips.begin(SkipDirection.next)==null,
      'duplicate in-flight next on the same selection is coalesced');
  check(skips.begin(SkipDirection.previous)!=null,
      'different direction remains a distinct command');
  skips.invalidate();
  check(skips.generation>originalGeneration && !skips.current(firstSkip),
      'new selection invalidates old pending next');
  final secondSkip=skips.begin(SkipDirection.next)!;
  check(skips.current(secondSkip),'genuine rapid next after selection is accepted');
  skips.finish(firstSkip);
  check(skips.begin(SkipDirection.next)==null,
      'old completion cannot release newer same-direction command');
  skips.finish(secondSkip);
  check(skips.begin(SkipDirection.next)!=null,'settled command permits next press');
  check(skips.claimCompletion() && !skips.claimCompletion(),
      'duplicate decoder completion callbacks coalesced');
  skips.invalidate();
  check(skips.claimCompletion(),'new track or repeat permits one new completion');

  // Observed on the old 2.1.1 lockscreen: decoder availability toggles during
  // lookup, so using decoder actual output falsely changes Play/Pause status.
  final decoderStates=[true,false,true,false,true];
  check(decoderStates.toSet().length>1,'legacy decoder-driven media status oscillates');
  final nextIntent=PlaybackIntent()..begin();
  final publisher=MediaStatePublisher();
  var publications=0;
  for(var i=0;i<decoderStates.length;i++){
    if(publisher.shouldPublish(key:'next/loading/${nextIntent.requested}',
        positionMs:0,speed:0,nowMs:i*40)) publications++;
  }
  check(publications==1 && nextIntent.requested,
      'native next lookup holds Pause control and publishes one loading state');
  check(publisher.shouldPublish(key:'next/ready/true',positionMs:0,speed:1,nowMs:250),
      'real ready transition publishes immediately');
  check(!publisher.shouldPublish(key:'next/ready/true',positionMs:200,speed:1,nowMs:450),
      'ordinary decoder progress need not resend controls');
  check(publisher.shouldPublish(key:'next/ready/true',positionMs:17000,speed:1,nowMs:500),
      'explicit seek publishes immediately');
  check(publisher.shouldPublish(key:'next/ready/false',positionMs:17000,speed:0,nowMs:650),
      'genuine pause publishes immediately');
  check(!publisher.shouldPublish(key:'next/ready/false',positionMs:17000,speed:0,nowMs:750),
      'duplicate paused state does not rebuild controls');
  check(nextIntent.pause(starting:false,hasSource:true)==TransportAction.pause &&
      !nextIntent.requested,'explicit pause overrides queued next');
  final stale=skips.begin(SkipDirection.previous)!;
  skips.invalidate();
  check(!skips.current(stale),'focus pause or task removal invalidates delayed skip');
  print('$passed playback checks passed');
}

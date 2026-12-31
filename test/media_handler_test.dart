import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mvt_music_station/models/track.dart';
import 'package:mvt_music_station/services/audio_service.dart';
import 'package:mvt_music_station/services/media_handler.dart';
import 'package:mvt_music_station/services/playback_attempt.dart';

class FakeController implements MvtAudioController {
  final intent = PlaybackIntent();
  final transport = QueueTransportGate();
  int index=0;
  int nextStarts=0;
  Completer<void>? delayedFirstSample;
  TrackItem? currentTrack = const TrackItem(
    trackKey: 'fixture', source: 'local', title: 'Test tone', artist: 'QA',
  );
  Duration position = Duration.zero;
  Duration duration = const Duration(seconds: 120);
  bool isPlaying = false;
  bool isLoading = true;
  bool hasSource = false;
  int starts = 0;
  int pauses = 0;
  bool stopped = false;
  @override
  bool get wantsPlayback => intent.requested;
  @override
  Future<void> play() async {
    final action = intent.play(
      hasTrack: currentTrack != null, hasSource: hasSource,
      loading: isLoading, failed: false,
    );
    if (action == TransportAction.retry || action == TransportAction.resume) {
      starts++;
    }
  }
  @override
  Future<void> pause() async {
    final action = intent.pause(starting: !hasSource, hasSource: hasSource);
    if (action != TransportAction.none) {
      pauses++;
      transport.invalidate();
      isLoading = false;
    }
  }
  @override
  Future<void> playNext({bool automatic=false}) async {
    final ticket=transport.begin(SkipDirection.next);
    if(ticket==null) return;
    final requested=intent.requested;
    try {
      // Same selection-generation contract as the production controller.
      // These fixtures are invented local tracks; no real media is fetched.
      transport.invalidate();
      final selected=transport.generation;
      index++;
      currentTrack=TrackItem(trackKey:'fixture-$index',source:'local',
          title:'Test tone $index',artist:'QA',durationSec:120);
      position=Duration.zero;
      duration=const Duration(seconds:120);
      isPlaying=false;
      isLoading=requested;
      hasSource=false;
      if(!requested) return;
      final delay=delayedFirstSample;
      if(delay!=null) await delay.future;
      if(transport.generation!=selected || !intent.requested) return;
      hasSource=true;
      isLoading=false;
      isPlaying=true;
      nextStarts++;
    } finally {
      transport.finish(ticket);
    }
  }
  @override
  Future<void> playPrevious() async {
    final ticket=transport.begin(SkipDirection.previous);
    if(ticket==null) return;
    try {
      transport.invalidate();
      index--;
      currentTrack=TrackItem(trackKey:'fixture-$index',source:'local',
          title:'Test tone $index',artist:'QA',durationSec:120);
      position=Duration.zero;
      isLoading=false;
      isPlaying=intent.requested;
    } finally {transport.finish(ticket);}
  }
  @override
  Future<void> stopAndClearAll() async {
    transport.invalidate();
    intent.clear();
    currentTrack = null;
    isLoading = false;
    stopped = true;
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('media session remains active resolving and buffering', () async {
    final c = FakeController()..intent.begin();
    final h = MvtAudioHandler()..attach(c);
    expect(h.playbackState.value.playing, true);
    expect(h.playbackState.value.processingState, AudioProcessingState.loading);
    expect(h.playbackState.value.controls, contains(MediaControl.pause));
    await h.play();
    expect(c.starts, 0);
    c.hasSource = true;
    c.position = const Duration(seconds: 25);
    h.syncFromController();
    expect(h.playbackState.value.playing, true);
    expect(h.playbackState.value.processingState, AudioProcessingState.buffering);
    expect(h.playbackState.value.updatePosition, c.position);
    await h.play();
    expect(c.starts, 0);
    await h.pause();
    await h.pause();
    expect(c.pauses, 1);
    h.syncFromController();
    expect(h.playbackState.value.playing, false);
    expect(h.playbackState.value.controls, contains(MediaControl.play));
    await h.play();
    expect(c.starts, 1);
    expect(c.position, const Duration(seconds: 25));
  });
  test('lockscreen next keeps Pause action during slow authorized native startup', () async {
    final c=FakeController()..intent.begin()..isLoading=false..isPlaying=true;
    c.delayedFirstSample=Completer<void>();
    final h=MvtAudioHandler()..attach(c);
    final pending=h.skipToNext();
    h.syncFromController();
    expect(c.index,1);
    expect(h.mediaItem.value?.id,'fixture-1');
    expect(h.playbackState.value.playing,true);
    expect(h.playbackState.value.controls,contains(MediaControl.pause));
    expect(h.playbackState.value.processingState,AudioProcessingState.loading);
    // Repeated UI refreshes do not change the control during loading.
    var emissions=0;
    final subscription=h.playbackState.listen((_)=>emissions++);
    await Future<void>.delayed(Duration.zero);
    final initial=emissions;
    h.syncFromController();
    h.syncFromController();
    await Future<void>.delayed(Duration.zero);
    expect(emissions,initial);
    c.delayedFirstSample!.complete();
    await pending;
    h.syncFromController();
    expect(c.nextStarts,1);
    expect(h.playbackState.value.playing,true);
    expect(h.playbackState.value.processingState,AudioProcessingState.ready);
    await subscription.cancel();
  });

  test('next while paused selects metadata without starting native audio', () async {
    final c=FakeController()..isLoading=false;
    final h=MvtAudioHandler()..attach(c);
    await h.skipToNext();
    h.syncFromController();
    expect(h.mediaItem.value?.id,'fixture-1');
    expect(h.playbackState.value.playing,false);
    expect(h.playbackState.value.controls,contains(MediaControl.play));
    expect(c.nextStarts,0);
    expect(c.isLoading,false);
  });

  test('rapid distinct next commands keep newest generation and ignore old sample', () async {
    final c=FakeController()..intent.begin();
    c.delayedFirstSample=Completer<void>();
    final h=MvtAudioHandler()..attach(c);
    final one=h.skipToNext();
    final two=h.skipToNext();
    h.syncFromController();
    expect(c.index,2);
    expect(h.mediaItem.value?.id,'fixture-2');
    expect(h.playbackState.value.playing,true);
    c.delayedFirstSample!.complete();
    await Future.wait([one,two]);
    h.syncFromController();
    expect(c.nextStarts,1);
    expect(h.mediaItem.value?.id,'fixture-2');
    expect(h.playbackState.value.playing,true);
  });

  test('auto-next retains real intent and pause/task removal cancel stale start', () async {
    final c=FakeController()..intent.begin()..isPlaying=true..isLoading=false;
    c.delayedFirstSample=Completer<void>();
    final h=MvtAudioHandler()..attach(c);
    final pending=c.playNext(automatic:true);
    h.syncFromController();
    expect(h.playbackState.value.playing,true);
    await h.pause();
    h.syncFromController();
    expect(h.playbackState.value.playing,false);
    await h.onTaskRemoved();
    c.delayedFirstSample!.complete();
    await pending;
    h.syncFromController();
    expect(c.nextStarts,0);
    expect(h.mediaItem.value,isNull);
    expect(h.playbackState.value.playing,false);
  });

  test('swipe task away stops media and prevents stale resume', () async {
    final c = FakeController()..intent.begin();
    final h = MvtAudioHandler()..attach(c);
    await h.onTaskRemoved();
    expect(c.stopped, true);
    expect(c.currentTrack, isNull);
    await h.play();
    expect(c.starts, 0);
  });
}

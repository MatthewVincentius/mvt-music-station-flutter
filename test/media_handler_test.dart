import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mvt_music_station/models/track.dart';
import 'package:mvt_music_station/services/audio_service.dart';
import 'package:mvt_music_station/services/media_handler.dart';
import 'package:mvt_music_station/services/playback_attempt.dart';

class FakeController implements MvtAudioController {
  final intent = PlaybackIntent();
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
      isLoading = false;
    }
  }
  @override
  Future<void> stopAndClearAll() async {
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

import 'package:audio_service/audio_service.dart';
import 'audio_service.dart';
import 'playback_diagnostics.dart';
import 'playback_diagnostic_ring.dart';

class MvtAudioHandler extends BaseAudioHandler with SeekHandler {
  MvtAudioController? _controller;
  String? _lastMediaId;

  void attach(MvtAudioController controller) {
    _controller = controller;
    syncFromController();
  }

  void syncFromController() {
    final c = _controller;
    if (c == null) return;
    final track = c.currentTrack;

    if (track != null) {
      final newId = track.trackKey;
      final dur = c.duration.inMilliseconds > 0
          ? c.duration
          : (track.durationSec > 0 ? Duration(seconds: track.durationSec) : null);
      final currentArt = track.thumbnail.isNotEmpty ? Uri.tryParse(track.thumbnail) : null;

      if (_lastMediaId != newId || mediaItem.value?.duration != dur) {
        _lastMediaId = newId;
        mediaItem.add(MediaItem(
          id: newId,
          title: track.title,
          artist: track.artist,
          album: 'MVT Music Station',
          duration: dur,
          artUri: currentArt,
        ));
      }
    } else {
      _lastMediaId = null;
      mediaItem.add(null);
    }

    final procState = track == null
        ? AudioProcessingState.idle
        : c.isLoading
            ? (c.position > Duration.zero
                ? AudioProcessingState.buffering : AudioProcessingState.loading)
            : AudioProcessingState.ready;

    playbackState.add(PlaybackState(
      controls: const [
        MediaControl.skipToPrevious,
        MediaControl.pause,
        MediaControl.skipToNext,
      ].map((ctrl) {
        if (ctrl == MediaControl.pause && !c.wantsPlayback) {
          return MediaControl.play;
        }
        return ctrl;
      }).toList(),
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.playPause,
        MediaAction.skipToNext,
        MediaAction.skipToPrevious,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: procState,
      playing: c.wantsPlayback,
      updatePosition: c.position,
      bufferedPosition: c.position,
      speed: c.isPlaying && !c.isLoading ? 1.0 : 0.0,
    ));
  }

  @override
  Future<void> play() async {
    final c = _controller;
    if (c == null) return;
    PlaybackDiagnostics.instance.record(PlaybackDiagEvent.mediaPlay);
    await c.play();
  }

  @override
  Future<void> pause() async {
    final c = _controller;
    if (c == null) return;
    PlaybackDiagnostics.instance.record(PlaybackDiagEvent.mediaPause);
    await c.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    await _controller?.seek(position);
  }

  @override
  Future<void> skipToNext() async {
    await _controller?.playNext();
  }

  @override
  Future<void> skipToPrevious() async {
    await _controller?.playPrevious();
  }

  @override
  Future<void> onTaskRemoved() async {
    // Android invokes this when the user removes the activity's task
    // from Recents, not on Home, screen lock, or app switching.
    PlaybackDiagnostics.instance.record(PlaybackDiagEvent.taskRemoved);
    await stop();
  }

  @override
  Future<void> stop() async {
    try {
      await _controller?.stopAndClearAll();
    } finally {
      // Publish idle to release the foreground service and notification.
      await super.stop();
    }
  }
}

import 'dart:async';
import 'dart:math';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../models/track.dart';
import 'db_service.dart';

class MvtAudioController extends ChangeNotifier {
  static bool bgInitialized = false;
  final AudioPlayer player = AudioPlayer();
  final YoutubeExplode _yt = YoutubeExplode();

  static const List<String> _defaultSeeds = [
    'top music hits indonesia 2026',
    'trending songs global music',
    'pop hits playlist music',
    'j-pop anime hits music',
    'lofi chill beats music',
  ];

  List<TrackItem> queue = [];
  int currentIndex = -1;
  bool isLoading = false;
  bool shuffle = false;
  bool repeat = false;
  bool autoplay = true;
  double volume = 1.0;
  String? errorMessage;

  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  bool isPlaying = false;

  TrackItem? get currentTrack =>
      (currentIndex >= 0 && currentIndex < queue.length) ? queue[currentIndex] : null;

  MvtAudioController() {
    _init();
  }

  Future<void> _init() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    player.positionStream.listen((pos) {
      position = pos;
      notifyListeners();
    });
    player.durationStream.listen((dur) {
      if (dur != null) {
        duration = dur;
        notifyListeners();
      }
    });
    player.playerStateStream.listen((state) {
      isPlaying = state.playing;
      if (state.processingState == ProcessingState.completed) {
        playNext();
      }
      notifyListeners();
    });
  }

  Future<void> setVolume(double v) async {
    volume = v.clamp(0.0, 1.0);
    await player.setVolume(volume);
    notifyListeners();
  }

  Future<List<TrackItem>> searchYouTube(String query) async {
    final results = await _yt.search.search(query);
    return results.take(24).map((v) {
      final id = v.id.value;
      return TrackItem(
        trackKey: 'yt:$id',
        source: 'youtube',
        youtubeId: id,
        title: v.title,
        artist: v.author,
        durationSec: v.duration?.inSeconds ?? 0,
        thumbnail: v.thumbnails.highResUrl,
      );
    }).toList();
  }

  Future<List<TrackItem>> loadRecommendations({List<TrackItem>? history}) async {
    final rng = Random();
    String seed;
    if (history != null && history.isNotEmpty) {
      final sample = history[rng.nextInt(history.length.clamp(1, 10))];
      seed = '${sample.artist} music'.trim();
    } else {
      seed = _defaultSeeds[rng.nextInt(_defaultSeeds.length)];
    }
    try {
      return await searchYouTube(seed);
    } catch (_) {
      return await searchYouTube(_defaultSeeds[rng.nextInt(_defaultSeeds.length)]);
    }
  }

  Future<void> playTrack(TrackItem track, {List<TrackItem>? contextQueue}) async {
    if (contextQueue != null && contextQueue.isNotEmpty) {
      queue = List.of(contextQueue);
      final idx = queue.indexWhere((t) => t.trackKey == track.trackKey);
      currentIndex = idx >= 0 ? idx : 0;
    } else {
      final existing = queue.indexWhere((t) => t.trackKey == track.trackKey);
      if (existing >= 0) {
        currentIndex = existing;
      } else {
        queue.add(track);
        currentIndex = queue.length - 1;
      }
    }

    errorMessage = null;
    isLoading = true;
    notifyListeners();

    try {
      final vid = track.youtubeId.isNotEmpty
          ? track.youtubeId
          : track.trackKey.replaceFirst('yt:', '');

      StreamManifest manifest;
      try {
        manifest = await _yt.videos.streamsClient.getManifest(
          vid,
          ytClients: [YoutubeApiClient.androidVr, YoutubeApiClient.ios],
        );
      } catch (_) {
        manifest = await _yt.videos.streamsClient.getManifest(vid);
      }

      if (manifest.audioOnly.isEmpty) {
        throw Exception('No playable audio stream found');
      }
      final audioInfo = manifest.audioOnly.withHighestBitrate();

      final source = AudioSource.uri(
        audioInfo.url,
        headers: const {
          'User-Agent': 'com.google.android.youtube/19.29.37 (Linux; U; Android 14)',
        },
        tag: bgInitialized
            ? MediaItem(
                id: vid,
                title: track.title,
                artist: track.artist,
                duration: track.durationSec > 0 ? Duration(seconds: track.durationSec) : null,
                artUri: track.thumbnail.isNotEmpty ? Uri.tryParse(track.thumbnail) : null,
              )
            : null,
      );

      await player.setAudioSource(source);
      await player.setVolume(volume);
      await player.play();
      await DbService.addHistory(track);
    } catch (e) {
      errorMessage = e.toString();
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> togglePlay() async {
    if (isPlaying) {
      await player.pause();
    } else {
      await player.play();
    }
  }

  Future<void> seek(Duration to) async {
    await player.seek(to);
  }

  Future<void> playNext() async {
    if (queue.isEmpty) return;
    if (repeat && currentIndex >= 0) {
      await seek(Duration.zero);
      await player.play();
      return;
    }
    if (shuffle && queue.length > 1) {
      int next = Random().nextInt(queue.length);
      if (next == currentIndex) next = (next + 1) % queue.length;
      await playTrack(queue[next]);
      return;
    }
    final nextIdx = currentIndex + 1;
    if (nextIdx < queue.length) {
      await playTrack(queue[nextIdx]);
    }
  }

  Future<void> playPrevious() async {
    if (queue.isEmpty) return;
    if (position.inSeconds > 4) {
      await seek(Duration.zero);
      return;
    }
    final prevIdx = currentIndex - 1;
    if (prevIdx >= 0) {
      await playTrack(queue[prevIdx]);
    }
  }

  @override
  void dispose() {
    player.dispose();
    _yt.close();
    super.dispose();
  }
}
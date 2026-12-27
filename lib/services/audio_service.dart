import 'dart:async';
import 'dart:math';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../models/track.dart';
import 'db_service.dart';
import 'ytmusic_api.dart';

class MvtAudioController extends ChangeNotifier {
  static bool bgInitialized = false;

  final AudioPlayer player = AudioPlayer();
  final YoutubeExplode _yt = YoutubeExplode();

  static const List<String> _defaultSeeds = [
    'top music hits indonesia 2026',
    'trending songs global music',
    'pop hits playlist music',
    'j-pop anime hits music',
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
    try {
      final res = await YtMusicApi.searchMusic(query);
      if (res.isNotEmpty) return res;
    } catch (_) {}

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
    try {
      final home = await YtMusicApi.fetchHomeFeed();
      if (home.isNotEmpty) return home;
    } catch (_) {}

    final rng = Random();
    String seed;
    if (history != null && history.isNotEmpty) {
      final sample = history[rng.nextInt(history.length.clamp(1, 10))];
      seed = '${sample.artist} music'.trim();
    } else {
      seed = _defaultSeeds[rng.nextInt(_defaultSeeds.length)];
    }
    return await YtMusicApi.searchMusic(seed);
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
      if (vid.isEmpty) {
        throw Exception('Video ID kosong');
      }

      Uri? streamUri;
      Map<String, String> streamHeaders = const {};
      final notes = <String>[];

      // 1. Multi-client InnerTube resolver with 200/206 Range probe
      final resolved = await YtMusicApi.resolveAudioStream(vid);
      if (resolved != null && resolved.url.hasScheme && resolved.url.host.isNotEmpty) {
        streamUri = resolved.url;
        streamHeaders = resolved.headers;
      } else {
        notes.add('InnerTube:none');
        // 2. Fallback to youtube_explode_dart (validate URI host!)
        try {
          StreamManifest manifest;
          try {
            manifest = await _yt.videos.streamsClient.getManifest(
              vid,
              ytClients: [YoutubeApiClient.androidVr, YoutubeApiClient.ios, YoutubeApiClient.safari],
            );
          } catch (e) {
            notes.add('yt_exp_clients:$e');
            manifest = await _yt.videos.streamsClient.getManifest(vid);
          }
          final candidates = manifest.audioOnly.toList()
            ..sort((a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
          for (final s in candidates) {
            if (s.url.hasScheme && s.url.host.isNotEmpty) {
              streamUri = s.url;
              break;
            }
          }
        } catch (e) {
          notes.add('yt_exp:$e');
        }
      }

      if (streamUri == null || !streamUri.hasScheme || streamUri.host.isEmpty) {
        throw Exception('Stream tidak ditemukan (${notes.join(" | ")})');
      }

      final artUri = (track.thumbnail.isNotEmpty && track.thumbnail.startsWith('http'))
          ? Uri.tryParse(track.thumbnail)
          : null;

      final source = AudioSource.uri(
        streamUri,
        headers: streamHeaders.isEmpty ? null : streamHeaders,
        tag: bgInitialized
            ? MediaItem(
                id: vid,
                title: track.title,
                artist: track.artist,
                duration: track.durationSec > 0 ? Duration(seconds: track.durationSec) : null,
                artUri: (artUri != null && artUri.host.isNotEmpty) ? artUri : null,
              )
            : null,
      );

      await player.setAudioSource(source);
      await player.setVolume(volume);
      await player.play();
      await DbService.addHistory(track);
    } catch (e) {
      errorMessage = e.toString();
      isPlaying = false;
      try {
        await player.stop();
      } catch (_) {}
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
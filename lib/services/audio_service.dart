import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../models/track.dart';
import 'db_service.dart';
import 'ytmusic_api.dart';

class MvtAudioController extends ChangeNotifier {
  final AudioPlayer player = AudioPlayer();
  final YoutubeExplode _yt = YoutubeExplode();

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
    return await YtMusicApi.searchMusic(query);
  }

  Future<List<HomeShelf>> loadHomeShelves({List<TrackItem>? history}) async {
    try {
      final shelves = await YtMusicApi.fetchHomeShelves();
      if (shelves.isNotEmpty) return shelves;
    } catch (_) {}

    final out = <HomeShelf>[];
    final mixes = await YtMusicApi.searchMusic(
      (history != null && history.isNotEmpty)
          ? '${history.first.artist} music'
          : 'top music hits indonesia 2026',
    );
    if (mixes.isNotEmpty) out.add(HomeShelf('Song mixes', mixes));
    final jpop = await YtMusicApi.searchMusic('j-pop anime hits music video');
    if (jpop.isNotEmpty) out.add(HomeShelf('Music videos for you', jpop));
    return out;
  }

  Future<File> _downloadToCache(String vid, Uri url, Map<String, String> headers) async {
    final tmp = await getTemporaryDirectory();
    final cacheDir = Directory('${tmp.path}/mvt_audio_cache');
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }

    // Keep cache compact (max 5 files)
    try {
      final existing = cacheDir.listSync().whereType<File>().toList()
        ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      if (existing.length > 5) {
        for (final f in existing.skip(5)) {
          try {
            f.deleteSync();
          } catch (_) {}
        }
      }
    } catch (_) {}

    final file = File('${cacheDir.path}/$vid.m4a');
    if (await file.exists() && await file.length() > 16384) {
      return file;
    }

    const int chunkSize = 256 * 1024; // 256 KB
    final client = http.Client();
    final sink = file.openWrite();
    try {
      int start = 0;
      int? total;
      while (total == null || start < total) {
        final end = total != null ? (start + chunkSize - 1).clamp(start, total - 1) : (start + chunkSize - 1);
        var res = await client.get(
          url,
          headers: {...headers, 'Range': 'bytes=$start-$end'},
        ).timeout(const Duration(seconds: 15));
        if (res.statusCode != 200 && res.statusCode != 206) {
          final sep = url.hasQuery ? '&' : '?';
          final qUrl = Uri.parse('${url.toString()}${sep}range=$start-$end');
          res = await client.get(qUrl, headers: headers).timeout(const Duration(seconds: 15));
        }
        if (res.statusCode != 200 && res.statusCode != 206) {
          throw Exception('Cache HTTP ${res.statusCode} @$start');
        }
        sink.add(res.bodyBytes);
        if (res.statusCode == 200) {
          break;
        }
        final cr = res.headers['content-range'] ?? '';
        final slash = cr.lastIndexOf('/');
        if (slash > 0) {
          total = int.tryParse(cr.substring(slash + 1).trim());
        }
        if (res.bodyBytes.isEmpty) break;
        start += res.bodyBytes.length;
        if (total == null && res.bodyBytes.length < chunkSize) break;
      }
      await sink.close();
      if (await file.length() < 4096) {
        try { file.deleteSync(); } catch (_) {}
        throw Exception('Audio cache terlalu kecil (${await file.length()} B)');
      }
      return file;
    } catch (e) {
      await sink.close();
      try { if (file.existsSync()) file.deleteSync(); } catch (_) {}
      rethrow;
    } finally {
      client.close();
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
      if (vid.isEmpty) throw Exception('Video ID kosong');

      final res = await YtMusicApi.resolveAudioStream(vid);
      if (res.stream == null) {
        throw Exception('Stream gagal [${res.diagnostic}]');
      }

      // 1. Try direct streaming first
      bool played = false;
      try {
        final source = AudioSource.uri(
          res.stream!.url,
          headers: res.stream!.headers.isEmpty ? null : res.stream!.headers,
        );
        await player.setAudioSource(source);
        await player.setVolume(volume);
        await player.play();
        played = true;
      } catch (_) {
        played = false;
      }

      // 2. Fallback: download to local cache & play via ExoPlayer setFilePath (fixes Source error)
      if (!played) {
        File cached; try { cached = await _downloadToCache(vid, res.stream!.url, res.stream!.headers); } catch (ce) { throw Exception("$ce [${res.diagnostic}]"); }
        await player.setFilePath(cached.path);
        await player.setVolume(volume);
        await player.play();
      }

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
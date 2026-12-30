import 'offline.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yt_ex;
import '../models/track.dart';
import 'db_service.dart';
import 'media_handler.dart';
import 'spotify_service.dart';
import 'ytmusic_api.dart';

class MvtAudioController extends ChangeNotifier {
  static MvtAudioController? instance;
  static MvtAudioHandler? mediaHandler;
  static final ValueNotifier<bool> webViewReadyNotifier = ValueNotifier<bool>(false);

  static const MethodChannel _newPipeChannel = MethodChannel('com.mvt.musicstation/newpipe');
  final AudioPlayer _player = AudioPlayer();
  bool _useNative = false;
  String engineLabel = 'IDLE';

  WebViewController? webViewController;
  bool _iframeReady = false;
  bool _initializingWebView = false;
  bool _isRefillingQueue = false;
  String? _pendingVideoId;

  List<TrackItem> queue = [];
  int currentIndex = -1;
  bool isLoading = false;
  bool shuffle = false;
  bool repeat = false;
  bool autoplay = true;
  bool historySyncEnabled = true;
  String _reportedTrackKey = '';
  double volume = 1.0;
  String? errorMessage;

  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  bool isPlaying = false;

  TrackItem? get currentTrack =>
      (currentIndex >= 0 && currentIndex < queue.length) ? queue[currentIndex] : null;

  MvtAudioController() {
    instance = this;
    _initAudioSession();
    _initNativeListeners();
    _loadHistorySyncPref();
  }

  Future<void> _loadHistorySyncPref() async {
    final v = await DbService.getSetting('YTM_HISTORY_SYNC', '1');
    historySyncEnabled = v != '0';
  }

  Future<void> setHistorySyncEnabled(bool enabled) async {
    historySyncEnabled = enabled;
    await DbService.setSetting('YTM_HISTORY_SYNC', enabled ? '1' : '0');
    notifyListeners();
  }

  void _maybeReportHistory(TrackItem? track, Duration pos, Duration dur) {
    if (!historySyncEnabled || track == null) return;
    if (pos.inSeconds < 15) return;
    if (_reportedTrackKey == track.trackKey) return;
    final vid = track.youtubeId.isNotEmpty
        ? track.youtubeId
        : (track.source == 'youtube' ? track.trackKey.replaceFirst('yt:', '') : '');
    if (vid.isEmpty) return;
    _reportedTrackKey = track.trackKey;
    unawaited(YtMusicApi.reportPlaybackHistory(
      vid,
      playedSec: pos.inMilliseconds / 1000.0,
      durationSec: dur.inMilliseconds > 0 ? dur.inMilliseconds / 1000.0 : pos.inMilliseconds / 1000.0,
    ));
  }

  void _initNativeListeners() {
    _player.playerStateStream.listen((st) {
      if (!_useNative) return;
      if (st.processingState == ProcessingState.completed) {
        isPlaying = false;
        isLoading = false;
        notifyListeners();
        playNext();
        return;
      }
      isPlaying = st.playing;
      isLoading = st.processingState == ProcessingState.loading ||
          st.processingState == ProcessingState.buffering;
      if (isPlaying) errorMessage = null;
      notifyListeners();
    });
    _player.positionStream.listen((pos) {
      if (!_useNative) return;
      position = pos;
      _maybeReportHistory(currentTrack, position, duration);
      notifyListeners();
    });
    _player.durationStream.listen((dur) {
      if (!_useNative) return;
      if (dur != null && dur > Duration.zero) {
        duration = dur;
        notifyListeners();
      }
    });
  }

  @override
  void notifyListeners() {
    mediaHandler?.syncFromController();
    super.notifyListeners();
  }

  Future<void> _initAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (_) {}
  }

  Future<void> _ensureWebViewReady(String initialVideoId) async {
    if (webViewController != null || _initializingWebView) return;
    _initializingWebView = true;

    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel(
        'MvtBridge',
        onMessageReceived: (JavaScriptMessage msg) {
          _handleJsMessage(msg.message);
        },
      );

    if (ctrl.platform is AndroidWebViewController) {
      final androidCtrl = ctrl.platform as AndroidWebViewController;
      await androidCtrl.setMediaPlaybackRequiresUserGesture(false);
    }

    await ctrl.loadHtmlString(
      _buildMinimalHtml(initialVideoId),
      baseUrl: 'https://www.youtube-nocookie.com',
    );
    webViewController = ctrl;
    webViewReadyNotifier.value = true;
    _initializingWebView = false;
  }

  String _buildMinimalHtml(String vid) {
    final safeVid = Uri.encodeQueryComponent(vid);
    return '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width,initial-scale=1.0">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body,iframe{margin:0;padding:0;border:0;background:transparent;overflow:hidden;width:1px;height:1px;}</style>
</head>
<body>
<iframe id="p" width="1" height="1" frameborder="0"
  referrerpolicy="strict-origin-when-cross-origin"
  allow="autoplay; encrypted-media"
  src="https://www.youtube-nocookie.com/embed/$safeVid?enablejsapi=1&autoplay=1&playsinline=1&controls=0&rel=0&origin=https%3A%2F%2Fwww.youtube-nocookie.com"></iframe>
<script>
try{
  Object.defineProperty(document,'hidden',{get:function(){return false;},configurable:true});
  Object.defineProperty(document,'visibilityState',{get:function(){return 'visible';},configurable:true});
  document.addEventListener('visibilitychange',function(e){e.stopImmediatePropagation();},true);
  window.addEventListener('pagehide',function(e){e.stopImmediatePropagation();},true);
}catch(e){}
</script>
<script src="https://www.youtube.com/iframe_api"></script>
<script>
var player=null,timer=null;
window.mvtWantPlay=true;
try{
  document.addEventListener('webkitvisibilitychange',function(e){e.stopImmediatePropagation();},true);
  window.addEventListener('freeze',function(e){e.stopImmediatePropagation();},true);
  window.addEventListener('blur',function(e){e.stopImmediatePropagation();},true);
}catch(e){}
function send(o){try{MvtBridge.postMessage(JSON.stringify(o));}catch(e){}}
function stopTimer(){if(timer){clearInterval(timer);timer=null;}}
function startTimer(){
  stopTimer();
  timer=setInterval(function(){
    if(!player||!player.getCurrentTime)return;
    var c=player.getCurrentTime()||0;
    var d=player.getDuration()||0;
    send({t:'time',c:c,d:d});
  },500);
}
function onYouTubeIframeAPIReady(){
  player=new YT.Player('p',{
    events:{
      onReady:function(){
        send({t:'ready'});
        if(window.mvtWantPlay&&player.playVideo){try{player.playVideo();}catch(e){}}
      },
      onStateChange:function(e){
        if(e.data===2&&window.mvtWantPlay){
          try{player.playVideo();}catch(err){}
          return;
        }
        if(e.data===0){window.mvtWantPlay=false;}
        send({t:'state',s:e.data});
        if(e.data===1){startTimer();}else if(e.data!==3){stopTimer();}
      },
      onError:function(e){window.mvtWantPlay=false;stopTimer();send({t:'error',code:e.data});}
    }
  });
}
window.mvtLoad=function(id,vol){
  window.mvtWantPlay=true;
  if(!player||!player.loadVideoById)return;
  try{player.setVolume(Math.round((vol||1)*100));}catch(e){}
  player.loadVideoById(id);
};
window.mvtPlay=function(){window.mvtWantPlay=true;if(player&&player.playVideo)player.playVideo();};
window.mvtPause=function(){window.mvtWantPlay=false;if(player&&player.pauseVideo)player.pauseVideo();};
window.mvtSeek=function(sec){if(player&&player.seekTo)player.seekTo(sec,true);};
window.mvtVol=function(vol){if(player&&player.setVolume)player.setVolume(Math.round(vol*100));};
</script>
</body>
</html>
''';
  }

  void _handleJsMessage(String raw) {
    if (_useNative) return;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final type = data['t'] as String?;
      if (type == 'ready') {
        _iframeReady = true;
        final pending = _pendingVideoId;
        if (pending != null && pending.isNotEmpty) {
          _pendingVideoId = null;
          _loadIntoPlayer(pending);
        }
      } else if (type == 'state') {
        final s = (data['s'] as num?)?.toInt() ?? -1;
        if (s == 1) {
          isPlaying = true;
          isLoading = false;
          errorMessage = null;
        } else if (s == 2) {
          isPlaying = false;
          isLoading = false;
        } else if (s == 3) {
          isLoading = true;
        } else if (s == 0) {
          isPlaying = false;
          isLoading = false;
          playNext();
        }
        notifyListeners();
      } else if (type == 'time') {
        final c = (data['c'] as num?)?.toDouble() ?? 0.0;
        final d = (data['d'] as num?)?.toDouble() ?? 0.0;
        position = Duration(milliseconds: (c * 1000).round());
        if (d > 0) {
          duration = Duration(milliseconds: (d * 1000).round());
        }
        _maybeReportHistory(currentTrack, position, duration);
        notifyListeners();
      } else if (type == 'error') {
        final code = data['code']?.toString() ?? 'unknown';
        errorMessage = 'Player error (kode: $code)';
        isPlaying = false;
        isLoading = false;
        notifyListeners();
      }
    } catch (_) {}
  }

  String _cleanArtist(String raw) {
    final skipWords = {'video', 'lagu', 'song', 'live', 'music', 'official', 'podcast', 'album', 'ep', 'single', 'playlist'};
    final parts = raw.split('•').map((s) => s.replaceAll(' - Topic', '').trim()).where((s) => s.isNotEmpty);
    for (final p in parts) {
      final low = p.toLowerCase();
      if (skipWords.contains(low)) continue;
      if (low.contains('ditonton') || low.contains('view')) continue;
      if (RegExp(r'^[\d.,\s]+(rb|jt|k|m|b|x)?$').hasMatch(low)) continue;
      return p;
    }
    return '';
  }

  bool isInQueue(String trackKey) => queue.any((t) => t.trackKey == trackKey);

  void addToQueue(TrackItem track) {
    if (isInQueue(track.trackKey)) return;
    queue.add(track);
    if (currentIndex < 0) {
      currentIndex = 0;
    }
    notifyListeners();
  }

  Future<void> removeFromQueue(String trackKey) async {
    final idx = queue.indexWhere((t) => t.trackKey == trackKey);
    if (idx < 0) return;
    final removingCurrent = idx == currentIndex;
    queue.removeAt(idx);
    if (queue.isEmpty) {
      currentIndex = -1;
      isPlaying = false;
      isLoading = false;
      position = Duration.zero;
      duration = Duration.zero;
      if (_useNative) {
        await _player.stop();
      } else if (_iframeReady) {
        await webViewController?.runJavaScript('window.mvtPause();');
      }
      notifyListeners();
      return;
    }
    if (removingCurrent) {
      final nextIdx = idx < queue.length ? idx : queue.length - 1;
      currentIndex = nextIdx;
      await playTrack(queue[nextIdx]);
    } else if (idx < currentIndex) {
      currentIndex -= 1;
      notifyListeners();
    } else {
      notifyListeners();
    }
  }

  Future<void> clearQueue() async {
    final cur = currentTrack;
    if (cur != null) {
      queue
        ..clear()
        ..add(cur);
      currentIndex = 0;
    } else {
      queue.clear();
      currentIndex = -1;
      isPlaying = false;
      isLoading = false;
      position = Duration.zero;
      duration = Duration.zero;
      errorMessage = null;
      if (_useNative) {
        await _player.stop();
      } else if (_iframeReady) {
        await webViewController?.runJavaScript('window.mvtPause();');
      }
    }
    notifyListeners();
  }

  /// Stop current playback and clear the entire queue (used by swipe-to-dismiss Mini-Player).
  Future<void> stopAndClearAll() async {
    queue.clear();
    currentIndex = -1;
    isPlaying = false;
    isLoading = false;
    position = Duration.zero;
    duration = Duration.zero;
    errorMessage = null;
    if (_useNative) {
      await _player.stop();
    } else if (_iframeReady) {
      await webViewController?.runJavaScript('window.mvtPause();');
    }
    notifyListeners();
  }

  Future<bool> _refillQueueIfNeeded(TrackItem seed, {bool force = false}) async {
    if (!autoplay || _isRefillingQueue) return false;
    final remaining = queue.length - currentIndex - 1;
    if (!force && remaining > 1) return false;

    _isRefillingQueue = true;
    try {
      final vid = seed.youtubeId.isNotEmpty
          ? seed.youtubeId
          : seed.trackKey.replaceFirst('yt:', '');
      final existingKeys = queue.map((t) => t.trackKey).toSet();
      final existingIds = queue
          .map((t) => t.youtubeId)
          .where((id) => id.isNotEmpty)
          .toSet();
      final curTitleLow = seed.title.trim().toLowerCase();

      final added = <TrackItem>[];

      // 1) Primary: YouTube Music Radio Mix (RDAMVM<vid>) — parity with Desktop src/app.rs
      if (vid.isNotEmpty) {
        try {
          final radio = await YtMusicApi.fetchRadioTracks(vid);
          for (final t in radio) {
            if (existingKeys.contains(t.trackKey)) continue;
            if (t.youtubeId.isNotEmpty && existingIds.contains(t.youtubeId)) continue;
            existingKeys.add(t.trackKey);
            if (t.youtubeId.isNotEmpty) existingIds.add(t.youtubeId);
            added.add(t);
          }
        } catch (_) {}
      }

      // 2) Fallback: Search only if radio returned < 3 tracks (parity with Desktop)
      if (added.length < 3) {
        final rawClean = seed.artist
            .replaceAll(' - Topic', '')
            .replaceAll('VEVO', '')
            .replaceAll('Official', '')
            .trim();
        final cleanedArtist = _cleanArtist(rawClean);
        final artistLow = cleanedArtist.toLowerCase();
        final fallbackQuery = (cleanedArtist.isNotEmpty &&
                artistLow != 'youtube' &&
                artistLow != 'youtube music' &&
                artistLow != 'unknown')
            ? '$cleanedArtist songs mix'
            : '${seed.title} similar songs';

        try {
          final fallback = await YtMusicApi.searchMusic(fallbackQuery);
          for (final t in fallback) {
            if (added.length >= 15) break;
            if (existingKeys.contains(t.trackKey)) continue;
            if (t.youtubeId.isNotEmpty && existingIds.contains(t.youtubeId)) continue;
            if (t.title.trim().toLowerCase() == curTitleLow) continue;
            existingKeys.add(t.trackKey);
            if (t.youtubeId.isNotEmpty) existingIds.add(t.youtubeId);
            added.add(t);
          }
        } catch (_) {}
      }

      if (added.isNotEmpty) {
        queue.addAll(added);
        notifyListeners();
        return true;
      }
      return false;
    } finally {
      _isRefillingQueue = false;
    }
  }

  Future<void> _loadIntoPlayer(String vid) async {
    final ctrl = webViewController;
    if (ctrl == null) return;
    final safeId = jsonEncode(vid);
    await ctrl.runJavaScript('window.mvtLoad($safeId, $volume);');
  }

  Future<void> setVolume(double v) async {
    volume = v.clamp(0.0, 1.0);
    try {
      await _player.setVolume(volume);
    } catch (_) {}
    if (_iframeReady && webViewController != null) {
      await webViewController!.runJavaScript('window.mvtVol($volume);');
    }
    notifyListeners();
  }

  Future<List<TrackItem>> searchYouTube(String query) async {
    return await YtMusicApi.searchMusic(query);
  }

  Future<List<HomeShelf>> loadHomeShelves({
    List<TrackItem>? history,
    List<TrackItem>? likes,
  }) async {
    // 1. Gather local taste artists (most recent history + liked songs)
    final tasteArtists = <String>[];
    final seenArtists = <String>{};
    void addTaste(String raw) {
      final clean = _cleanArtist(raw.split('•').first.trim());
      if (clean.length < 2) return;
      final low = clean.toLowerCase();
      if (low == 'youtube' || low == 'youtube music' || low == 'spotify' || low == 'spotify artist') return;
      if (seenArtists.add(low)) tasteArtists.add(clean);
    }

    if (history != null) {
      for (final t in history.take(25)) {
        addTaste(t.artist);
      }
    }
    if (likes != null) {
      for (final t in likes.take(20)) {
        addTaste(t.artist);
      }
    }

    // 2. Fetch YT Music Home shelves + Spotify token/taste in parallel
    List<HomeShelf> ytShelves = [];
    String? spToken;
    await Future.wait([
      () async {
        try {
          ytShelves = await YtMusicApi.fetchHomeShelves();
        } catch (_) {}
      }(),
      () async {
        try {
          spToken = await SpotifyService.getWebAccessToken();
          if (spToken != null && spToken!.isNotEmpty) {
            final spArtists = await SpotifyService.fetchUserTasteArtists(spToken!);
            for (final a in spArtists) {
              addTaste(a);
            }
          }
        } catch (_) {}
      }(),
    ]);

    // 3. Also pull taste artists from YT Music home shelves if local/Spotify history is still sparse
    if (tasteArtists.length < 3) {
      for (final s in ytShelves) {
        for (final t in s.tracks.take(4)) {
          addTaste(t.artist);
          if (tasteArtists.length >= 6) break;
        }
        if (tasteArtists.length >= 6) break;
      }
    }

    // 4. Fetch related New Releases from Spotify & YT Music in parallel
    List<TrackItem> spReleases = [];
    List<TrackItem> ytReleases = [];
    await Future.wait([
      () async {
        if (spToken != null && spToken!.isNotEmpty) {
          try {
            spReleases = await SpotifyService.fetchRelatedNewReleases(
              token: spToken!,
              tasteArtists: tasteArtists,
              limit: 16,
            );
          } catch (_) {}
        }
      }(),
      () async {
        if (tasteArtists.isNotEmpty) {
          try {
            ytReleases = await YtMusicApi.fetchRelatedNewReleases(tasteArtists);
          } catch (_) {}
        }
      }(),
    ]);

    final combinedReleases = <TrackItem>[];
    final seenRel = <String>{};
    void addRel(TrackItem t) {
      final norm = '${t.title.toLowerCase().trim()}|${t.artist.split('•').first.toLowerCase().trim()}';
      if (seenRel.add(norm)) combinedReleases.add(t);
    }

    // Interleave Spotify & YT Music matched new releases for variety
    final maxLen = max(spReleases.length, ytReleases.length);
    for (var i = 0; i < maxLen && combinedReleases.length < 24; i++) {
      if (i < spReleases.length) addRel(spReleases[i]);
      if (i < ytReleases.length && combinedReleases.length < 24) addRel(ytReleases[i]);
    }

    if (ytShelves.isNotEmpty) {
      final out = List<HomeShelf>.of(ytShelves);
      if (combinedReleases.isNotEmpty) {
        final insertAt = out.length.clamp(0, 1);
        out.insert(
          insertAt,
          HomeShelf(
            'Rilisan Terbaru untuk Anda',
            combinedReleases,
            isCompact: true,
          ),
        );
      }
      return out;
    }

    // Fallback when YT Music Home is empty/unreachable
    final out = <HomeShelf>[];
    if (combinedReleases.isNotEmpty) {
      out.add(HomeShelf('Rilisan Terbaru untuk Anda', combinedReleases, isCompact: true));
    }
    final mixes = await YtMusicApi.searchMusic(
      tasteArtists.isNotEmpty
          ? '${tasteArtists.first} music'
          : 'top music hits indonesia 2026',
    );
    if (mixes.isNotEmpty) out.add(HomeShelf('Mix lagu', mixes, isCompact: true));
    final jpop = await YtMusicApi.searchMusic('j-pop anime hits music video');
    if (jpop.isNotEmpty) out.add(HomeShelf('Music videos for you', jpop));
    return out;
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
    position = Duration.zero;
    duration = Duration.zero;
    notifyListeners();

    try {
      final cached = await Offline.find(track.trackKey);
      if (currentTrack?.trackKey != track.trackKey) return;
      if (cached != null) {
        if (_iframeReady) await webViewController?.runJavaScript('window.mvtPause();');
        _useNative = true;
        engineLabel = 'Offline';
        await _player.setFilePath(cached.path);
        await _player.setVolume(volume);
        unawaited(_player.play());
        await DbService.addHistory(track);
        return;
      }
      var vid = track.youtubeId.isNotEmpty
          ? track.youtubeId
          : (track.source == 'youtube' ? track.trackKey.replaceFirst('yt:', '') : '');
      if (vid.isEmpty && track.source == 'spotify') {
        final cleanArtist = track.artist.split('\u2022').first.trim();
        final hits = await YtMusicApi.searchMusic('$cleanArtist ${track.title}');
        if (hits.isNotEmpty && hits.first.youtubeId.isNotEmpty) {
          vid = hits.first.youtubeId;
          final resolvedTrack = TrackItem(
            trackKey: track.trackKey,
            source: track.source,
            youtubeId: vid,
            spotifyId: track.spotifyId,
            title: track.title,
            artist: track.artist,
            album: track.album,
            durationSec: track.durationSec > 0 ? track.durationSec : hits.first.durationSec,
            thumbnail: track.thumbnail.isNotEmpty ? track.thumbnail : hits.first.thumbnail,
          );
          if (currentIndex >= 0 && currentIndex < queue.length) {
            queue[currentIndex] = resolvedTrack;
          }
        }
      }
      if (vid.isEmpty) throw Exception('Video ID kosong');

      // 1) Primary (Android): NewPipeExtractor native stream -> just_audio / ExoPlayer (0ms background gap)
      bool playedNative = false;
      if (defaultTargetPlatform == TargetPlatform.android) {
        try {
          final npUrl = await _newPipeChannel
              .invokeMethod<String>('getAudioUrl', {'videoId': vid})
              .timeout(const Duration(seconds: 12));
          if (npUrl != null && npUrl.isNotEmpty) {
            if (_iframeReady) {
              try {
                await webViewController?.runJavaScript('window.mvtPause();');
              } catch (_) {}
            }
            _useNative = true;
            engineLabel = 'NP';
            await _player.setAudioSource(AudioSource.uri(Uri.parse(npUrl)));
            await _player.setVolume(volume);
            unawaited(_player.play());
            playedNative = true;
          }
        } catch (_) {
          playedNative = false;
        }
      }

      // 2) Secondary native extractor: InnerTube direct stream -> just_audio
      if (!playedNative) {
        try {
          final resolved = await YtMusicApi.resolveAudioStream(vid);
          if (resolved.stream != null) {
            if (_iframeReady) {
              try {
                await webViewController?.runJavaScript('window.mvtPause();');
              } catch (_) {}
            }
            _useNative = true;
            engineLabel = 'EXO';
            await _player.setAudioSource(
              AudioSource.uri(resolved.stream!.url, headers: resolved.stream!.headers),
            );
            await _player.setVolume(volume);
            unawaited(_player.play());
            playedNative = true;
          }
        } catch (_) {
          playedNative = false;
        }
      }

      // 2) Secondary native extractor: youtube_explode_dart audio-only stream
      if (!playedNative) {
        yt_ex.YoutubeExplode? yt;
        try {
          yt = yt_ex.YoutubeExplode();
          final manifest = await yt.videos.streamsClient
              .getManifest(vid)
              .timeout(const Duration(seconds: 10));
          final audioOnly = manifest.audioOnly;
          if (audioOnly.isNotEmpty) {
            final best = audioOnly.withHighestBitrate();
            if (_iframeReady) {
              try {
                await webViewController?.runJavaScript('window.mvtPause();');
              } catch (_) {}
            }
            _useNative = true;
            engineLabel = 'YTEX';
            await _player.setAudioSource(AudioSource.uri(best.url));
            await _player.setVolume(volume);
            unawaited(_player.play());
            playedNative = true;
          }
        } catch (_) {
          playedNative = false;
        } finally {
          yt?.close();
        }
      }

      // 3) Fallback: YouTube IFrame WebView if direct streams could not be resolved
      if (!playedNative) {
        _useNative = false;
        engineLabel = 'WEB';
        try {
          await _player.stop();
        } catch (_) {}
        final firstInit = webViewController == null;
        await _ensureWebViewReady(vid);
        if (!firstInit) {
          if (_iframeReady) {
            await _loadIntoPlayer(vid);
          } else {
            _pendingVideoId = vid;
          }
        }
      }

      await DbService.addHistory(track);
      unawaited(_refillQueueIfNeeded(track));
    } catch (e) {
      errorMessage = e.toString();
      isPlaying = false;
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> togglePlay() async {
    if (_useNative) {
      if (isPlaying) {
        await _player.pause();
      } else {
        unawaited(_player.play());
      }
      return;
    }
    final ctrl = webViewController;
    if (!_iframeReady || ctrl == null) {
      final track = currentTrack;
      if (track != null) await playTrack(track);
      return;
    }
    if (isPlaying) {
      await ctrl.runJavaScript('window.mvtPause();');
    } else {
      await ctrl.runJavaScript('window.mvtPlay();');
    }
  }

  Future<void> seek(Duration to) async {
    position = to;
    notifyListeners();
    if (_useNative) {
      await _player.seek(to);
      return;
    }
    final ctrl = webViewController;
    if (_iframeReady && ctrl != null) {
      final sec = to.inMilliseconds / 1000.0;
      await ctrl.runJavaScript('window.mvtSeek($sec);');
    }
  }

  Future<void> playNext() async {
    if (queue.isEmpty) return;
    if (repeat && currentIndex >= 0) {
      await seek(Duration.zero);
      if (_useNative) {
        unawaited(_player.play());
      } else {
        await webViewController?.runJavaScript('window.mvtPlay();');
      }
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
      return;
    }
    // Auto-refill when queue reaches the end
    final seed = currentTrack;
    if (autoplay && seed != null) {
      final added = await _refillQueueIfNeeded(seed, force: true);
      if (added && (currentIndex + 1) < queue.length) {
        await playTrack(queue[currentIndex + 1]);
      }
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
    if (instance == this) instance = null;
    _player.dispose();
    webViewReadyNotifier.value = false;
    webViewController = null;
    super.dispose();
  }
}



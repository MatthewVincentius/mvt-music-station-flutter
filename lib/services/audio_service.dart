import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'playback_cache.dart';
import 'playback_attempt.dart';
import 'playback_diagnostics.dart';
import 'playback_diagnostic_ring.dart';
import 'offline.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:io';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yt_ex;
import '../models/track.dart';
import 'db_service.dart';
import 'media_handler.dart';
import 'spotify_service.dart';
import 'ytmusic_api.dart';

class MvtAudioController extends ChangeNotifier {
  static MvtAudioController? instance;
  static MvtAudioHandler? mediaHandler;
  static bool mediaServiceInitFailed = false;
  static final ValueNotifier<bool> webViewReadyNotifier = ValueNotifier<bool>(false);

  static const MethodChannel _newPipeChannel = MethodChannel('com.mvt.musicstation/newpipe');
  final AudioPlayer _player = AudioPlayer();
  bool _useNative = false;
  String engineLabel = 'IDLE';
  PlaybackRoute diagnosticRoute = PlaybackRoute.idle;
  NativeStartupPolicy _activeNativePolicy = NativeStartupPolicy.standard;
  PlaybackIssue? _nativeStartupIssue;
  NativeCandidateStage? _nativeStartupStage;
  bool webAutoplayBlocked = false;
  ProcessingState _diagnosticNativeState = ProcessingState.idle;
  int _diagnosticWebState = -1;
  Timer? _diagnosticTimer;
  String? _lastDiagnosticState;

  void _watchDiagnostics() {
    final diagnostics = PlaybackDiagnostics.instance;
    if (!diagnostics.enabled.value) {
      _diagnosticTimer?.cancel();
      _diagnosticTimer = null;
      _lastDiagnosticState = null;
      return;
    }
    recordDiagnosticState(PlaybackDiagEvent.state,force:true);
    _diagnosticTimer ??= Timer.periodic(const Duration(seconds:3), (_) {
      if (currentTrack != null || wantsPlayback) {
        recordDiagnosticState(PlaybackDiagEvent.heartbeat,force:true);
        unawaited(diagnostics.snapshotPlatform());
      }
    });
  }

  void recordDiagnosticState(PlaybackDiagEvent event, {bool force=false,
      PlaybackIssue? failure}) {
    final diagnostics = PlaybackDiagnostics.instance;
    if (!diagnostics.enabled.value) return;
    final signature = '$diagnosticRoute/$engineLabel/$_diagnosticNativeState/'
        '$_diagnosticWebState/$wantsPlayback/$isPlaying/$isLoading/'
        '${errorMessage != null}/$_nativeReady/$_iframeReady';
    if (!force && _lastDiagnosticState == signature) return;
    _lastDiagnosticState = signature;
    diagnostics.record(event,{
      'engine':engineLabel, 'route':diagnosticRoute.name,
      'nativeState':_diagnosticNativeState.name, 'webState':_diagnosticWebState,
      'requested':wantsPlayback, 'playing':isPlaying, 'loading':isLoading,
      'nativeReady':_nativeReady, 'webReady':_iframeReady,
      'webForeground':_webForeground.foreground,
      'webSurfaceVisible':_webForeground.surfaceVisible,
      'webResumeNotice':webResumeNotice,
      'webAutoplayBlocked':webAutoplayBlocked,
      'positionMs':position.inMilliseconds, 'durationMs':duration.inMilliseconds,
      'serviceInitialized':mediaHandler != null,
      if (failure != null || errorMessage != null) 'issue':(failure ?? issue).name,
    });
  }

  WebViewController? webViewController;
  bool _iframeReady = false;
  final _webForeground = WebForegroundGuard();
  String? _pendingWebVideoId;
  bool _preparingWeb = false;
  bool get isWebRoute => diagnosticRoute == PlaybackRoute.web;
  bool get webResumeNotice => isWebRoute && _webForeground.resumeNotice;

  void setPlaybackForeground(bool foreground) {
    if (_webForeground.transition(foreground, isWebRoute && wantsPlayback)) {
      _suspendWeb();
    }
  }

  void setWebSurfaceVisible(bool visible) {
    if (_webForeground.surfaceTransition(visible, isWebRoute && wantsPlayback)) {
      _suspendWeb();
    }
  }

  // Build a visible, cued provider player on the Playing page only. No Play
  // request is emitted here or when the app returns to the foreground.
  Future<void> prepareWebPlayer() async {
    final video = _pendingWebVideoId;
    if (!isWebRoute || !_webForeground.foreground || video == null ||
        webViewController != null || _preparingWeb) return;
    _preparingWeb = true;
    try {
      await _ensureWebViewReady(video, _request);
    } catch (e) {
      if (isWebRoute) _fail(_request, PlaybackIssue.classify(e, started:false));
    } finally {
      _preparingWeb = false;
    }
  }

  void _suspendWeb() {
    if (!isWebRoute) return;
    _transport.invalidate();
    _webForeground.suspend(position);
    _intent.clear();
    _attempt.started();
    _stall?.cancel();
    _stall = null;
    isPlaying = false;
    isLoading = false;
    // Keep the selected source and last confirmed time/duration. No attempt
    // to defeat a provider pause, no hidden autoplay, and no source reload.
    unawaited(webViewController?.runJavaScript('window.mvtPause();')
        .catchError((Object _) {}));
    notifyListeners();
  }
  http.Client? _resolving;
  void _cancelResolver() {
    _resolving?.close();
    _resolving = null;
  }

  final _cache = PlaybackCache(getTemporaryDirectory);
  final _attempt = PlaybackAttempt();
  final _intent = PlaybackIntent();
  final _transport = QueueTransportGate();
  bool get wantsPlayback => _intent.requested;
  int _request = 0;
  int _source = 0;
  bool _nativeReady = false;
  Timer? _stall;
  StreamSubscription<void>? _noisySubscription;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSubscription;
  Completer<bool>? _firstAudio;

  void _signal(bool value) {
    final first = _firstAudio;
    if (first != null && !first.isCompleted) first.complete(value);
  }

  void _invalidate({String? keep}) {
    _transport.invalidate();
    diagnosticRoute = PlaybackRoute.idle;
    _webForeground.resetSelection();
    _pendingWebVideoId = null;
    webAutoplayBlocked = false;
    _activeNativePolicy = NativeStartupPolicy.standard;
    _nativeStartupIssue = null;
    _nativeStartupStage = null;
    _diagnosticNativeState = ProcessingState.idle;
    _diagnosticWebState = -1;
    _intent.clear();
    _cancelResolver();
    _playingStream=null;
    _cache.cancelExcept(keep);
    _attempt.cancel();
    _stall?.cancel();
    _stall = null;
    _signal(false);
    _source++;
    _nativeReady = false;
    final old = webViewController;
    webViewController = null;
    _iframeReady = false;
    if (old != null) {
      webViewReadyNotifier.value = false;
      unawaited(old.loadRequest(Uri.parse('about:blank')).catchError((Object _) {}));
    }
  }

  ResolvedStream? _playingStream;
  Future<void> downloadTrack(TrackItem track) async {
    final playing = currentTrack;
    final selected = playing?.trackKey==track.trackKey ? playing! : track;
    final request = _request;
    final stream = playing?.trackKey==track.trackKey ? _playingStream : null;
    final denied = errorMessage!=null && issue==PlaybackIssue.denied &&
        playing?.trackKey==track.trackKey;
    final key = selected.trackKey;
    final vid = selected.youtubeId.isNotEmpty ? selected.youtubeId :
        (key.startsWith('yt:') ? key.substring(3) : '');
    return Offline.enqueue(key, () async {
      File? local;
      try {
        local=await _cache.forDownload(vid, () =>
            _cache.findForLocalUse(key, vid, (_) async => null));
      } on RejectedAudio catch(e) {
        if(e.status==401 || e.status==403) throw OfflineFailure('denied',e.status);
        throw OfflineFailure('http',e.status);
      }
      if(local!=null){
        await Offline.importAudio(selected,local);
        return;
      }
      if(denied || (request==_request && currentTrack?.trackKey==track.trackKey &&
         errorMessage!=null && issue==PlaybackIssue.denied)){
        throw const OfflineFailure('restricted');
      }
      final active = currentTrack?.trackKey == key ? _playingStream : null;
      await Offline.save(selected, playing: active ?? stream);
    });
  }

  PlaybackIssue issue = PlaybackIssue.start;
  Duration _resumeAt = Duration.zero;
  void _fail(int id, [PlaybackIssue? reason]) {
    if (!_attempt.current(id)) return;
    recordDiagnosticState(PlaybackDiagEvent.failure,force:true,
      failure:reason ?? PlaybackIssue.timeout);
    unawaited(PlaybackDiagnostics.instance.snapshotPlatform());
    _invalidate();
    _useNative = false;
    unawaited(_player.stop().catchError((Object _) {}));
    isLoading = false;
    isPlaying = false;
    issue = reason ?? PlaybackIssue.timeout;
    errorMessage = issue.name;
    notifyListeners();
  }

  void _progress(Duration pos) {
    if (pos <= _resumeAt || pos <= position || (_useNative ? !_player.playing || !_nativeReady : !isPlaying)) return;
    if (_attempt.waiting) {
      _signal(true);
      _attempt.started();
      _resumeAt=Duration.zero;
      _cancelResolver();
      isPlaying = true;
      isLoading = false;
    }
    if (!isLoading) {
      _stall?.cancel();
      _stall = null;
    }
  }

  void _watchBuffer() {
    if (_attempt.waiting) return;
    final id = _request;
    final watching = isWebRoute
        ? _webForeground.watchdog(wantsPlayback,isLoading)
        : isLoading && wantsPlayback;
    if (watching) {
      _stall ??= Timer(isWebRoute ? const Duration(seconds:12) : _activeNativePolicy.buffering, () {
        if (!_attempt.current(id)) return;
        if (isWebRoute) {
          if (_webForeground.watchdog(wantsPlayback,isLoading)) _suspendWeb();
        } else if (isLoading && wantsPlayback) {
          _fail(id, PlaybackIssue.buffering);
        }
      });
    } else {
      _stall?.cancel();
      _stall = null;
    }
  }

  void _playNative(int id) {
    if (!wantsPlayback || !_attempt.current(id)) return;
    final source = _source;
    unawaited(
      _player.play().catchError((Object e) {
        if (source != _source || !_attempt.current(id)) return;
        final reason = PlaybackIssue.classify(e, started: !_attempt.waiting);
        if (_attempt.waiting) {
          _nativeStartupIssue = reason;
          _nativeStartupStage = NativeCandidateStage.play;
          _signal(false);
        } else {
          _fail(id, reason);
        }
      }),
    );
  }

  Future<bool> _startNative(int id, AudioSource input, String engine,
      PlaybackRoute route) async {
    if (!_attempt.current(id)) return false;
    // The offline library is explicitly imported/saved user-local media.
    // Existing resolver/cache paths are not proof of direct source authorization.
    final authorized = route == PlaybackRoute.offlineFile;
    final policy = NativeStartupPolicy.forSource(authorizedMedia: authorized);
    _activeNativePolicy = policy;
    _nativeStartupIssue = null;
    _nativeStartupStage = null;
    final clock = Stopwatch()..start();
    var stage = NativeCandidateStage.sourceSetup;
    var setupMs=0;
    var firstMs=0;
    diagnosticRoute = route;
    engineLabel = engine;
    recordDiagnosticState(PlaybackDiagEvent.route,force:true);
    final source = ++_source;
    _useNative = true;
    _nativeReady = false;
    position = _resumeAt;
    duration = Duration.zero;
    final first = Completer<bool>();
    _firstAudio = first;
    try {
      await policy.waitForSource(_player.setAudioSource(input,initialPosition:_resumeAt));
      setupMs=clock.elapsedMilliseconds;
      if (!_attempt.current(id)) return false;
      stage = NativeCandidateStage.volume;
      // The decoder persists across tracks; avoid unnecessary platform calls
      // when user volume is already correct, without changing source audio.
      if ((_player.volume-volume).abs()>0.0001) {
        await _player.setVolume(volume).timeout(const Duration(seconds:1));
      }
      if (!_attempt.current(id)) return false;
      engineLabel = engine;
      _nativeReady = true;
      stage = NativeCandidateStage.firstSample;
      final beforeFirst=clock.elapsedMilliseconds;
      _playNative(id);
      if (await policy.waitForFirstSample(first.future)) {
        firstMs=clock.elapsedMilliseconds-beforeFirst;
        if (_attempt.current(id) && source==_source) {
          PlaybackDiagnostics.instance.record(PlaybackDiagEvent.nativeCandidateReady,{
            'engine':engine,'route':route.name,'authorizedNative':authorized,
            'candidateElapsedMs':clock.elapsedMilliseconds,
            'sourceSetupMs':setupMs,'firstSampleMs':firstMs,
          });
          return true;
        }
        return false;
      }
    } catch (error) {
      if (_attempt.current(id) && source == _source) {
        _nativeStartupIssue ??= PlaybackIssue.classify(error, started:false);
        _nativeStartupStage ??= stage;
      }
    }
    if (_attempt.current(id) && source == _source) {
      final reason = _nativeStartupIssue ?? PlaybackIssue.start;
      PlaybackDiagnostics.instance.record(PlaybackDiagEvent.nativeCandidateFailure,{
        'engine':engine, 'route':route.name, 'issue':reason.name,
        'candidateStage':(_nativeStartupStage ?? stage).name,
        'candidateElapsedMs':clock.elapsedMilliseconds,
        'authorizedNative':authorized,
      });
      if (reason == PlaybackIssue.denied) {
        _fail(id,reason);
        return false;
      }
      _source++;
      _nativeReady = false;
      _useNative = false;
      try {
        await _player.stop().timeout(const Duration(seconds: 1));
      } catch (_) {}
    }
    return false;
  }

  Future<bool>? _refillInFlight;
  int? _refillGeneration;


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
    PlaybackDiagnostics.instance.enabled.addListener(_watchDiagnostics);
    if (PlaybackDiagnostics.instance.enabled.value) _watchDiagnostics();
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
    _player.playbackEventStream.listen(
      (_) {},
      onError: (Object error) {
        if (!_useNative || !_nativeReady) return;
        final reason = PlaybackIssue.classify(error, started: !_attempt.waiting);
        if (_attempt.waiting) {
          _nativeStartupIssue = reason;
          _nativeStartupStage = NativeCandidateStage.decoder;
          _signal(false);
        } else {
          _fail(_request, reason);
        }
      },
    );
    _player.playerStateStream.listen((st) {
      if (!_useNative || !_nativeReady || !_attempt.current(_request)) return;
      _diagnosticNativeState = st.processingState;
      recordDiagnosticState(PlaybackDiagEvent.state);
      if (_attempt.waiting) return;
      if (st.processingState == ProcessingState.completed) {
        _advanceCompleted();
        return;
      }
      isPlaying = st.playing && wantsPlayback;
      // A decoder can buffer while paused. Only live playback should trigger
      // the media-session buffering state and the stall watchdog.
      isLoading = wantsPlayback &&
          (st.processingState == ProcessingState.loading ||
           st.processingState == ProcessingState.buffering);
      _watchBuffer();
      if (isPlaying) errorMessage = null;
      notifyListeners();
    });
    _player.positionStream.listen((pos) {
      if (!_useNative || !_attempt.current(_request)) return;
      if (!_nativeReady) return;
      _progress(pos);
      position = pos;
      _maybeReportHistory(currentTrack, position, duration);
      notifyListeners();
    });
    _player.durationStream.listen((dur) {
      if (!_useNative || !_attempt.current(_request)) return;
      if (dur != null && dur > Duration.zero) {
        duration = dur;
        notifyListeners();
      }
    });
  }

  @override
  void notifyListeners() {
    mediaHandler?.syncFromController();
    recordDiagnosticState(PlaybackDiagEvent.state);
    super.notifyListeners();
  }

  Future<void> _initAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      if (instance != this) return;
      // A permanent focus loss or headphone unplug must clear media intent,
      // even though just_audio handles temporary interruptions itself.
      _noisySubscription = session.becomingNoisyEventStream.listen((_) {
        recordDiagnosticState(PlaybackDiagEvent.noisy,force:true);
        unawaited(pause());
      });
      _interruptionSubscription = session.interruptionEventStream.listen((event) {
        PlaybackDiagnostics.instance.record(PlaybackDiagEvent.focus,
          {'focusType': event.type.name,'focusBegin':event.begin,
           'positionMs':position.inMilliseconds,'requested':wantsPlayback});
        if (event.begin && event.type == AudioInterruptionType.unknown) {
          unawaited(pause());
        }
      });
    } catch (_) {}
  }

  Future<void> _ensureWebViewReady(String initialVideoId, int id) async {

    if (!_webForeground.foreground || !isWebRoute) return;
    // Flutter loadHtmlString uses native WebView.loadDataWithBaseURL. Set
    // the documented actual app-identity Referer and matching IFrame origin.
    final appId = defaultTargetPlatform == TargetPlatform.android
        ? await const MethodChannel('com.mvt.musicstation/playback-diagnostics')
            .invokeMethod<String>('appId').timeout(const Duration(seconds:2))
        : 'com.mvt.musicstation.mvtMusicStation';
    if (appId == null) throw const FormatException('Missing app identity');
    final origin = webEmbedOrigin(appId);
    if (!_attempt.current(id) || !_webForeground.foreground || !isWebRoute) return;
    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel(
        'MvtBridge',
        onMessageReceived: (JavaScriptMessage msg) {
          if(_attempt.current(id)) _handleJsMessage(msg.message);
        },
      );

    if(!_attempt.current(id) || !_webForeground.foreground || !isWebRoute)return;
    webViewController=ctrl;
    webViewReadyNotifier.value=true;
    await ctrl.loadHtmlString(
      _buildMinimalHtml(initialVideoId,origin),
      baseUrl: '$origin/',
    );

  }

  String _buildMinimalHtml(String vid,String origin) {
    final safeVid = Uri.encodeQueryComponent(vid);
    final encodedOrigin = Uri.encodeQueryComponent(origin);
    final start = _resumeAt.inSeconds;
    return '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width,initial-scale=1.0">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body,iframe{margin:0;padding:0;border:0;background:#000;width:100%;height:100%;min-width:200px;min-height:200px;}</style>
</head>
<body>
<iframe id="p" width="100%" height="100%" frameborder="0"
  referrerpolicy="strict-origin-when-cross-origin"
  allow="autoplay; encrypted-media"
  src="https://www.youtube-nocookie.com/embed/$safeVid?enablejsapi=1&autoplay=0&start=$start&playsinline=1&controls=1&rel=0&origin=$encodedOrigin"></iframe>
<script src="https://www.youtube.com/iframe_api"></script>
<script>
var player=null,timer=null;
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
      },
      onStateChange:function(e){
        send({t:'state',s:e.data});
        if(e.data===1){startTimer();}else if(e.data!==3){stopTimer();}
      },
      onError:function(e){stopTimer();send({t:'error',code:e.data});},
      onAutoplayBlocked:function(){send({t:'autoplay-blocked'});}
    }
  });
}
window.mvtPlay=function(){if(player&&player.playVideo)player.playVideo();};
window.mvtPause=function(){if(player&&player.pauseVideo)player.pauseVideo();};
window.mvtSeek=function(sec){if(player&&player.seekTo)player.seekTo(sec,true);};
window.mvtVol=function(vol){if(player&&player.setVolume)player.setVolume(Math.round(vol*100));};
</script>
</body>
</html>
''';
  }

  void _handleJsMessage(String raw) {
    if (_useNative || !isWebRoute) return;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final type = data['t'] as String?;
      if (type == 'ready') {
        _iframeReady = true;
        // The user's actual standard player Play control starts playback.
        // Loading a view or returning to this route never starts audio.
        unawaited(webViewController?.runJavaScript('window.mvtVol($volume);')
            .catchError((Object _) {}));
        notifyListeners();
      } else if (type == 'state') {
        final s = (data['s'] as num?)?.toInt() ?? -1;
        _diagnosticWebState = s;
        recordDiagnosticState(PlaybackDiagEvent.state);
        if (s == 2 && wantsPlayback) {
          recordDiagnosticState(PlaybackDiagEvent.webPauseObserved,force:true);
          _suspendWeb();
          return;
        }
        if (s == 1) {
          if (!_webForeground.providerStarted()) {
            unawaited(webViewController?.runJavaScript('window.mvtPause();')
                .catchError((Object _) {}));
            return;
          }
          // A genuine start from the visible provider controls must not be
          // rejected merely because our intent was cleared by a prior pause.
          _intent.begin();
          webAutoplayBlocked = false;
          isPlaying = true;
          isLoading = _attempt.waiting;
          errorMessage = null;
        } else if (!_webForeground.visible) {
          return;
        } else if (s == 2) {
          isPlaying = false;
          isLoading = false;
        } else if (s == 3) {
          isPlaying = false;
          isLoading = wantsPlayback;
        } else if (s == 0) {
          _advanceCompleted();
          return;
        }
        _watchBuffer();
        notifyListeners();
      } else if (type == 'time') {
        if (!_webForeground.acceptsProgress(wantsPlayback) || !isPlaying) return;
        final c = (data['c'] as num?)?.toDouble() ?? 0.0;
        final d = (data['d'] as num?)?.toDouble() ?? 0.0;
        final next=Duration(milliseconds:(c*1000).round());
        if (!_webForeground.acceptPosition(next,wantsPlayback)) return;
        _progress(next);
        position=next;
        if (d > 0) {
          duration = Duration(milliseconds: (d * 1000).round());
        }
        _maybeReportHistory(currentTrack, position, duration);
        notifyListeners();
      } else if (type == 'autoplay-blocked') {
        PlaybackDiagnostics.instance.record(PlaybackDiagEvent.webAutoplayBlocked,{
          'route':'web', 'webSurfaceVisible':_webForeground.surfaceVisible,
          'webForeground':_webForeground.foreground, 'requested':wantsPlayback,
        });
        webAutoplayBlocked = true;
        if (_webForeground.visible && wantsPlayback) _suspendWeb();
        else notifyListeners();
      } else if (type == 'error') {
        final code = int.tryParse(data['code']?.toString() ?? '');
        final reason = switch(code){
          101||150=>PlaybackIssue.denied,
          100=>PlaybackIssue.unavailable,
          153=>PlaybackIssue.providerIdentity,
          2||5=>PlaybackIssue.format,
          _=>_attempt.waiting?PlaybackIssue.start:PlaybackIssue.interrupted,
        };
        PlaybackDiagnostics.instance.record(PlaybackDiagEvent.webProviderError,{
          'route':'web', 'issue':reason.name, 'webErrorCode':code,
          'webSurfaceVisible':_webForeground.surfaceVisible,
          'webForeground':_webForeground.foreground,
        });
        // A genuine provider error can arrive while the view is still
        // mounting. Surface it instead of losing it as a silent cue failure.
        if (isWebRoute) _fail(_request,reason);
      }
    } catch (_) {}
  }

  String _cleanArtist(String raw) {
    final skipWords = {'video', 'lagu', 'song', 'live', 'music', 'official', 'podcast', 'album', 'ep', 'single', 'playlist'};
    final parts = raw.split('â€¢').map((s) => s.replaceAll(' - Topic', '').trim()).where((s) => s.isNotEmpty);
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
      _invalidate();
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
      _invalidate();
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
    // Cancel startup, buffering and pending resolver callbacks before stopping.
    // _invalidate also unloads the previous WebView.
    _invalidate();
    _useNative = false;
    queue.clear();
    currentIndex = -1;
    isPlaying = false;
    isLoading = false;
    position = Duration.zero;
    duration = Duration.zero;
    errorMessage = null;
    engineLabel = 'IDLE';
    notifyListeners();
    // Stop unconditionally: a native setAudioSource may still be pending.
    try {
      await _player.stop().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  Future<bool> _refillQueueIfNeeded(TrackItem seed, {bool force = false}) {
    if (!autoplay) return Future.value(false);
    final generation=_transport.generation;
    // Share existing metadata work for the same current selection; do not start
    // redundant lookups or accept a prior track's late queue responses.
    final pending=_refillInFlight;
    if (pending!=null) {
      if (_refillGeneration==generation) return pending;
      // A prior selection's metadata result is stale. Do not start yet
      // another concurrent request; manual forced Next may await it once.
      if (!force) return Future.value(false);
      return pending.then<bool>((_) async {
        if (_transport.generation!=generation) return false;
        return await _refillQueueIfNeeded(seed,force:true);
      });
    }
    final remaining = queue.length - currentIndex - 1;
    if (!force && remaining > 1) return Future.value(false);
    late final Future<bool> task;
    task=_runQueueRefill(seed,generation).whenComplete(() {
      if (identical(_refillInFlight,task)) {
        _refillInFlight=null;
        _refillGeneration=null;
      }
    });
    _refillInFlight=task;
    _refillGeneration=generation;
    return task;
  }

  Future<bool> _runQueueRefill(TrackItem seed,int generation) async {
    bool current()=>_transport.generation==generation;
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

      // 1) Primary: YouTube Music Radio Mix (RDAMVM<vid>) â€” parity with Desktop src/app.rs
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
      if (!current()) return false;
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

      if (!current()) return false;
      if (added.isNotEmpty) {
        queue.addAll(added);
        notifyListeners();
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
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
      final clean = _cleanArtist(raw.split('â€¢').first.trim());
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
      final norm = '${t.title.toLowerCase().trim()}|${t.artist.split('â€¢').first.toLowerCase().trim()}';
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

  Future<void> playTrack(TrackItem track, {List<TrackItem>? contextQueue,
      Duration resumeAt=Duration.zero,bool startPlayback=true}) async {
    // A pending decoder/source setup still needs stopping, even if its
    // reported state is idle. Skip the extra stop only on a genuinely idle owner.
    final mustStop = _attempt.waiting || _nativeReady || _player.playing ||
        _player.processingState != ProcessingState.idle;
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

    _invalidate(
      keep: track.youtubeId.isEmpty ? track.trackKey.replaceFirst('yt:', '') : track.youtubeId,
    );
    diagnosticRoute = startPlayback ? PlaybackRoute.resolving : PlaybackRoute.idle;
    engineLabel = 'IDLE';
    _resumeAt = resumeAt;
    _useNative = false;
    isPlaying = false;
    errorMessage = null;
    isLoading = startPlayback;
    position = resumeAt;
    duration = startPlayback ? Duration.zero : Duration(seconds:track.durationSec>0?track.durationSec:0);
    // A lockscreen skip while intentionally paused selects metadata only.
    // It neither resolves a stream nor starts audio until explicit Play.
    if (!startPlayback) {
      PlaybackDiagnostics.instance.record(PlaybackDiagEvent.selectionStarted,{
        'selectionGeneration':_transport.generation,'requested':false});
      notifyListeners();
      if (mustStop) {
        try {await _player.stop().timeout(const Duration(seconds:1));} catch (_) {}
      }
      return;
    }
    final id = _attempt.begin(const Duration(seconds:20),_fail);
    _request = id;
    _intent.begin();
    PlaybackDiagnostics.instance.record(PlaybackDiagEvent.selectionStarted,{
      'selectionGeneration':_transport.generation,'requested':true});
    notifyListeners();

    try {
      if (mustStop) {
        try {await _player.stop().timeout(const Duration(seconds:1));} catch (_) {}
      }
      if (!_attempt.current(id)) return;
      final cached = await Offline.find(track.trackKey);
      if (!_attempt.current(id)) return;
      if (cached != null && await _startNative(id, AudioSource.file(cached.path), 'Offline', PlaybackRoute.offlineFile)) {
        if (_attempt.current(id)) unawaited(DbService.addHistory(track).catchError((Object _) {}));
        return;
      }
      if (!_attempt.current(id)) return;
      var vid = track.youtubeId.isNotEmpty
          ? track.youtubeId
          : (track.source == 'youtube' ? track.trackKey.replaceFirst('yt:', '') : '');
      if (vid.isEmpty && track.source == 'spotify') {
        final cleanArtist = track.artist.split('\u2022').first.trim();
        final hits = await YtMusicApi.searchMusic('$cleanArtist ${track.title}')
            .timeout(const Duration(seconds: 5));
        if (!_attempt.current(id)) return;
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
      if (vid.isEmpty) { _fail(id, PlaybackIssue.unavailable); return; }

      final local = await _cache.find(vid);
      if (!_attempt.current(id)) return;
      if (local != null) {
        if (await _startNative(id, AudioSource.file(local.path), 'Cache', PlaybackRoute.cacheFile)) {
          if (!_attempt.current(id)) return;
          unawaited(DbService.addHistory(track).catchError((Object _) {}));
          unawaited(_refillQueueIfNeeded(track));
          return;
        }
        if (!_attempt.current(id)) return;
        try {
          await local.delete();
        } catch (_) {}
      }
      if (!_attempt.current(id)) return;
      final seen = <Uri>{};
      var streamOnly = false;
      final played = await _attempt.trySources<(Uri, Map<String, String>, String)>(
        id,
        [
          if (defaultTargetPlatform == TargetPlatform.android)
            () async {
              final address = await _newPipeChannel.invokeMethod<String>('getAudioUrl', {
                'videoId': vid,
              });
              if (address == null || address.isEmpty) return null;
              return (Uri.parse(address), <String, String>{}, 'NP');
            },
          () async {
            final client = http.Client();
            _resolving = client;
            bool active() => _attempt.current(id) && _attempt.waiting && identical(client, _resolving);
            final timer = Timer(const Duration(seconds: 6), () {
              if (active()) _cancelResolver();
            });
            try {
              final resolved = await YtMusicApi.resolveAudioStream(
                vid,
                client: client,
                isActive: active,
              );
              if(active() && resolved.deniedStatus!=null){
                _fail(id,PlaybackIssue.denied);
                return null;
              }
              final audio=resolved.stream;
              if (audio == null || !active()) return null;
              return (audio.url, audio.headers, 'EXO');
            } finally {
              timer.cancel();
              if (identical(_resolving, client)) _cancelResolver();
            }
          },
          () async {
            final yt = yt_ex.YoutubeExplode();
            try {
              final manifest = await yt.videos.streamsClient
                  .getManifest(vid)
                  .timeout(const Duration(seconds: 6));
              final best = manifest.audioOnly.withHighestBitrate();
              return (best.url, <String, String>{}, 'YTEX');
            } finally {
              yt.close();
            }
          },
        ],
        (candidate) async {
          final (uri, headers, engine) = candidate;
          if (uri.scheme != 'https' || !seen.add(uri)) return false;
          if (!streamOnly) {
            try {
              final file = await _cache.fetch(vid, uri, headers);
              if (!_attempt.current(id)) return false;
              if (file != null) {
                final started = await _startNative(id, AudioSource.file(file.path), engine, PlaybackRoute.providerCache);
                if (started || !_attempt.current(id)) return started;
                try {
                  await file.delete();
                } catch (_) {}
                return false;
              }
              streamOnly = true;
            } on RejectedAudio catch (e) {
              if(e.status==401 || e.status==403) _fail(id,PlaybackIssue.denied);
              return false;
            }
          }
          final started = await _startNative(
            id,
            AudioSource.uri(uri, headers: headers.isEmpty ? null : headers),
            engine,
            PlaybackRoute.nativeHttp,
          );
          if(started && _attempt.current(id)) _playingStream=ResolvedStream(uri,headers);
          return started;
        },
      );
      if (!_attempt.current(id)) return;
      if (!played) {
        _useNative = false;
        engineLabel = 'WEB';
        diagnosticRoute = PlaybackRoute.web;
        recordDiagnosticState(PlaybackDiagEvent.route,force:true);
        _pendingWebVideoId = vid;
        // A visible WEB selection is cued, not autoplayed. Until the actual
        // Playing page is mounted, do not instantiate or start the provider.
        // The user's explicit red Play must remain usable even after waiting.
        _suspendWeb();
        if (!_attempt.current(id)) return;
      }
      unawaited(DbService.addHistory(track).catchError((Object _) {}));
      unawaited(_refillQueueIfNeeded(track));
    } catch (error) {
      _fail(id,PlaybackIssue.classify(error, started:false));
    }
  }

  /// Return a complete file that already exists in our local audio library
  /// or playback cache. This never resolves or downloads a new stream.
  Future<File?> localAudioFor(TrackItem track) async {
    final current = currentTrack;
    final resolved = current?.trackKey == track.trackKey ? current! : track;
    final vid = resolved.youtubeId.isNotEmpty
        ? resolved.youtubeId
        : (resolved.trackKey.startsWith('yt:')
            ? resolved.trackKey.substring(3)
            : '');
    return _cache.findForLocalUse(track.trackKey, vid, Offline.find);
  }

  Future<void> retry() async {
    final track = currentTrack;
    if (track == null || isLoading) return;
    if (isWebRoute && !_webForeground.visible) return;
    if (isWebRoute && errorMessage == null) {
      await play();
      return;
    }
    await playTrack(track, resumeAt: retryPoint(position, duration));
  }

  bool get _hasSource =>
      (_useNative && _nativeReady) ||
      (!_useNative && _iframeReady && webViewController != null);

  /// Media buttons issue explicit, idempotent commands. Do not call retry
  /// just because the source is resolving or the current stream is buffering.
  Future<void> play() async {
    if (isWebRoute) {
      if (!_webForeground.userPlay() || wantsPlayback) return;
      _intent.begin();
      isLoading = true;
      errorMessage = null;
      _watchBuffer();
      notifyListeners();
      if (_iframeReady && webViewController != null) {
        final seconds = position.inMilliseconds / 1000;
        await webViewController?.runJavaScript(
            'window.mvtSeek($seconds); window.mvtPlay();');
      } else {
        // No ready embedded player. Keep an honest paused state; the actual
        // visible player will become ready and the user can press its Play.
        _suspendWeb();
      }
      return;
    }
    final action = _intent.play(
      hasTrack: currentTrack != null, hasSource: _hasSource,
      loading: isLoading, failed: errorMessage != null,
    );
    if (action == TransportAction.none) return;
    if (action == TransportAction.retry) {
      await retry();
      return;
    }
    if (_useNative && _player.processingState==ProcessingState.completed) {
      final generation=_transport.generation;
      await seek(Duration.zero);
      if (_transport.generation!=generation || !wantsPlayback) return;
      _transport.invalidate();
    }
    notifyListeners();
    if (_useNative) {
      _playNative(_request);
    } else {
      await webViewController?.runJavaScript('window.mvtPlay();');
    }
  }

  Future<void> pause() async {
    if (isWebRoute) {
      if (wantsPlayback) _suspendWeb();
      return;
    }
    final action = _intent.pause(
      starting: _attempt.waiting, hasSource: _hasSource,
    );
    if (action == TransportAction.none) return;
    _transport.invalidate();
    _stall?.cancel();
    _stall = null;
    isPlaying = false;
    isLoading = false;
    if (action == TransportAction.cancelStartup) {
      // Explicit Pause before the first audio cancels pending resolution.
      // Preserve the selection and position for a later explicit Play.
      _invalidate();
      _useNative = false;
      notifyListeners();
      try {
        await _player.stop();
      } catch (_) {}
      return;
    }
    notifyListeners();
    if (_useNative) {
      await _player.pause();
    } else {
      await webViewController?.runJavaScript('window.mvtPause();');
    }
  }

  Future<void> togglePlay() => wantsPlayback ? pause() : play();

  Future<void> seek(Duration to) async {
    if (isWebRoute && !_webForeground.visible) return;
    if (isWebRoute) _webForeground.seek(to);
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

  void _advanceCompleted() {
    if (!wantsPlayback || !_transport.claimCompletion()) return;
    _stall?.cancel();
    _stall=null;
    isPlaying=false;
    // Keep MediaSession requested through an accepted next/refill transition,
    // rather than advertising a transient Pause before the next track starts.
    isLoading=true;
    notifyListeners();
    unawaited(playNext(automatic:true));
  }

  void _recordSkip(SkipDirection direction,bool automatic,bool accepted,bool requested) {
    PlaybackDiagnostics.instance.record(accepted
        ? PlaybackDiagEvent.skipAccepted : PlaybackDiagEvent.skipCoalesced,{
      'skipDirection':direction.name,'skipAutomatic':automatic,
      'selectionGeneration':_transport.generation,'requested':requested,
      'route':diagnosticRoute.name,
    });
  }

  Future<void> playNext({bool automatic=false}) async {
    if (queue.isEmpty) return;
    final shouldPlay=wantsPlayback && (!isWebRoute || _webForeground.visible);
    final ticket=_transport.begin(SkipDirection.next);
    _recordSkip(SkipDirection.next,automatic,ticket!=null,shouldPlay);
    if (ticket==null) return;
    try {
      // Repeat-one governs automatic completion, not a real Next press.
      if (automatic && repeat && currentIndex>=0 && _hasSource && shouldPlay) {
        await seek(Duration.zero);
        if (!_transport.current(ticket) || !wantsPlayback) return;
        _transport.invalidate();
        notifyListeners();
        if (_useNative) {
          _playNative(_request);
        } else if (_webForeground.visible) {
          await webViewController?.runJavaScript('window.mvtPlay();');
        }
        return;
      }

      final nextIdx = shuffle && queue.length>1
          ? (currentIndex+1+Random().nextInt(queue.length-1))%queue.length
          : currentIndex+1;
      if (nextIdx>=0 && nextIdx<queue.length) {
        await playTrack(queue[nextIdx],startPlayback:shouldPlay);
        return;
      }

      final seed=currentTrack;
      if (autoplay && seed!=null) {
        if (automatic && shouldPlay) {
          isLoading=true;
          notifyListeners();
        }
        final added=await _refillQueueIfNeeded(seed,force:true)
            .timeout(const Duration(seconds:8),onTimeout:()=>false);
        if (!_transport.current(ticket)) return;
        if (added && currentIndex+1<queue.length) {
          await playTrack(queue[currentIndex+1],startPlayback:shouldPlay && wantsPlayback);
          return;
        }
      }
      if ((automatic || _transport.completedCurrent) && _transport.current(ticket)) {
        // Queue really ended. It is now correct to report a stopped/paused
        // session, not during a successful next-track transition.
        _transport.invalidate();
        _intent.clear();
        isPlaying=false;
        isLoading=false;
        notifyListeners();
      }
    } finally {
      _transport.finish(ticket);
    }
  }

  Future<void> playPrevious() async {
    if (queue.isEmpty) return;
    final shouldPlay=wantsPlayback && (!isWebRoute || _webForeground.visible);
    final ticket=_transport.begin(SkipDirection.previous);
    _recordSkip(SkipDirection.previous,false,ticket!=null,shouldPlay);
    if (ticket==null) return;
    try {
      if (position.inSeconds>4 && (!isWebRoute || _webForeground.visible)) {
        await seek(Duration.zero);
        return;
      }
      final prevIdx=currentIndex-1;
      if (prevIdx>=0) {
        await playTrack(queue[prevIdx],startPlayback:shouldPlay);
      }
    } finally {
      _transport.finish(ticket);
    }
  }

  @override
  void dispose() {
    if (instance == this) instance = null;
    PlaybackDiagnostics.instance.enabled.removeListener(_watchDiagnostics);
    _diagnosticTimer?.cancel();
    unawaited(_noisySubscription?.cancel());
    unawaited(_interruptionSubscription?.cancel());
    _invalidate();
    _player.dispose();
    webViewReadyNotifier.value = false;
    webViewController = null;
    super.dispose();
  }
}



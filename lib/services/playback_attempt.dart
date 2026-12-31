import 'dart:async';

/// Only the latest selection may start playback or report a failure.
class PlaybackAttempt {
  int _serial = 0;
  Timer? _deadline;
  bool get waiting => _deadline != null;
  bool current(int id) => id == _serial;

  int begin(Duration limit, void Function(int) expired) {
    cancel();
    final id = _serial;
    _deadline = Timer(limit, () {
      if (current(id)) expired(id);
    });
    return id;
  }

  void started() {
    _deadline?.cancel();
    _deadline = null;
  }

  void cancel() {
    started();
    _serial++;
  }

  // Slow resolution must not block the next provider. Only one candidate
  // at a time gets access to the audio player.
  Future<bool> trySources<T>(
    int id,
    List<Future<T?> Function()> sources,
    Future<bool> Function(T) start, {
    Duration stagger = const Duration(milliseconds: 1200),
  }) async {
    var done = false;
    final pending = <int, Future<(int, T?)>>{};
    Future<(int, T?)> resolve(int i) async {
      if (i > 0) await Future<void>.delayed(stagger * i);
      if (done || !current(id)) return (i, null);
      try {
        return (i, await sources[i]().timeout(const Duration(seconds: 6)));
      } catch (_) {
        return (i, null);
      }
    }

    for (int i = 0; i < sources.length; i++) {
      pending[i] = resolve(i);
    }
    try {
      while (pending.isNotEmpty && current(id)) {
        final (i, source) = await Future.any(pending.values);
        pending.remove(i);
        if (!current(id)) return false;
        if (source != null && await start(source)) return current(id);
      }
      return false;
    } finally {
      done = true;
    }
  }
}

enum PlaybackIssue {
  denied,
  unavailable,
  timeout,
  buffering,
  network,
  format,
  interrupted,
  providerIdentity,
  start;

  static PlaybackIssue classify(Object error, {required bool started}) {
    final text = error.toString().toLowerCase();
    if (RegExp(r'\b(401|403)\b|forbidden|unauthorized').hasMatch(text))
      return denied;
    if (RegExp(r'\b(404|410)\b|not found').hasMatch(text)) return unavailable;
    if (error is TimeoutException || text.contains('timed out'))
      return started ? buffering : timeout;
    if (RegExp(r'network|socket|connection|host lookup|unknownhost')
        .hasMatch(text))
      return network;
    if (RegExp(r'decod|unsupported format|unrecognizedinputformat')
        .hasMatch(text))
      return format;
    return started ? interrupted : start;
  }

  String message(bool en) => switch (this) {
    denied => en ? 'The source denied playback.' : 'Sumber menolak pemutaran.',
    unavailable =>
      en ? 'This recording is unavailable.' : 'Rekaman tidak tersedia.',
    timeout =>
      en ? 'Playback took too long to start.' : 'Waktu tunggu pemutaran habis.',
    buffering => en ? 'Buffering timed out.' : 'Waktu tunggu buffering habis.',
    network =>
      en ? 'Check your network connection.' : 'Periksa koneksi internet.',
    format =>
      en ? 'Audio could not be decoded.' : 'Format audio tidak dapat dibaca.',
    interrupted => en ? 'Playback was interrupted.' : 'Pemutaran terputus.',
    providerIdentity => en ? 'Embedded player rejected app identification.' : 'Pemutar video menolak identitas aplikasi.',
    start => en ? 'Playback could not start.' : 'Lagu gagal diputar.',
  };
}

Duration retryPoint(Duration position, Duration duration) {
  if (position <= Duration.zero ||
      (duration > Duration.zero && position >= duration))
    return Duration.zero;
  return position;
}

/// Media-session transport intent, independent of audible output. While the
/// current source starts or buffers, a duplicate Play is not a new selection.
enum TransportAction { none, resume, pause, cancelStartup, retry }

class PlaybackIntent {
  bool _requested = false;
  bool get requested => _requested;

  void begin() => _requested = true;
  void clear() => _requested = false;

  TransportAction play({required bool hasTrack, required bool hasSource,
      required bool loading, required bool failed}) {
    if (!hasTrack || _requested) return TransportAction.none;
    // The source may be starting if a platform callback races this command.
    if (loading && !failed) return TransportAction.none;
    _requested = true;
    return failed || !hasSource ? TransportAction.retry : TransportAction.resume;
  }

  TransportAction pause({required bool starting, required bool hasSource}) {
    if (!_requested) return TransportAction.none;
    _requested = false;
    return starting || !hasSource
        ? TransportAction.cancelStartup : TransportAction.pause;
  }
}

// Embedded providers may require the actual video to remain visible.
// This guard never changes native playback policy or requests autoplay
// after a lifecycle transition or an unsolicited provider pause.
class WebForegroundGuard {
  bool foreground = true;
  bool surfaceVisible = false;
  bool resumeNotice = false;
  bool get visible => foreground && surfaceVisible;
  Duration? _resumePosition;
  void resetSelection() {
    resumeNotice = false;
    surfaceVisible = false;
    _resumePosition = null;
  }
  bool transition(bool visible, bool requested) {
    foreground = visible;
    return !visible && requested;
  }
  bool surfaceTransition(bool visible, bool requested) {
    surfaceVisible = visible;
    return !visible && requested;
  }
  // The standard embedded player owns its direct Play control. An observed
  // provider start may reconcile the UI only while its real surface is visible.
  // No Play command is emitted by this transition or by foreground return.
  bool providerStarted() {
    if (!visible) return false;
    resumeNotice = false;
    return true;
  }
  void suspend(Duration position) {
    resumeNotice = true;
    _resumePosition = position;
  }
  void seek(Duration position) => _resumePosition = position;
  bool acceptPosition(Duration candidate, bool requested) {
    if (!acceptsProgress(requested)) return false;
    final resume = _resumePosition;
    // Provider time may briefly report zero or stale data on explicit resume.
    // Keep last confirmed position until real progress near the selected time.
    if (resume != null && candidate + const Duration(milliseconds: 500) < resume) {
      return false;
    }
    _resumePosition = null;
    return true;
  }
  bool userPlay() {
    if (!visible) return false;
    resumeNotice = false;
    return true;
  }
  bool get canPlay => visible && !resumeNotice;
  bool acceptsProgress(bool requested) => canPlay && requested;
  bool watchdog(bool requested, bool loading) =>
      canPlay && requested && loading;
}

// Keep the existing strict provider-resolution deadlines. Only sources that
// the app can affirm are authorized (e.g. the user's own local library) get
// the more tolerant finite startup/first-progress and rebuffering policy.
class NativeStartupPolicy {
  const NativeStartupPolicy._(this.sourceSetup,this.firstSample,this.buffering);
  static const standard = NativeStartupPolicy._(
    Duration(seconds:4),Duration(seconds:3),Duration(seconds:12));
  static const authorized = NativeStartupPolicy._(
    Duration(seconds:8),Duration(seconds:6),Duration(seconds:20));
  final Duration sourceSetup;
  final Duration firstSample;
  final Duration buffering;
  static NativeStartupPolicy forSource({required bool authorizedMedia}) =>
      authorizedMedia ? authorized : standard;
  Future<T> waitForSource<T>(Future<T> operation) => operation.timeout(sourceSetup);
  Future<T> waitForFirstSample<T>(Future<T> operation) => operation.timeout(firstSample);
}

enum NativeCandidateStage { sourceSetup, volume, firstSample, play, decoder }

/// YouTube's documented mobile WebView Referer is HTTPS + the actual OS
/// application ID. It is an app identity, not a provider or proxy domain.
String webEmbedOrigin(String appId) {
  final normalized = appId.trim().toLowerCase();
  if (!RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$').hasMatch(normalized)) {
    throw const FormatException('Invalid app identity');
  }
  return 'https://$normalized';
}

// Each accepted selection/cancellation gets a new generation. Coalesce only
// duplicate in-flight commands on the *same* generation and direction;
// distinct rapid skips after selection advances still work.
enum SkipDirection { next, previous }

class SkipTicket {
  const SkipTicket(this.generation,this.direction);
  final int generation;
  final SkipDirection direction;
}

class QueueTransportGate {
  int _generation=0;
  int? _completedGeneration;
  final Set<(int,SkipDirection)> _pending={};
  int get generation=>_generation;
  bool get completedCurrent=>_completedGeneration==_generation;
  void invalidate() {
    _generation++;
    _completedGeneration=null;
    _pending.clear();
  }
  SkipTicket? begin(SkipDirection direction) {
    if (!_pending.add((_generation,direction))) return null;
    return SkipTicket(_generation,direction);
  }
  bool current(SkipTicket ticket)=>ticket.generation==_generation;
  void finish(SkipTicket ticket)=>_pending.remove((ticket.generation,ticket.direction));
  bool claimCompletion() {
    if (_completedGeneration==_generation) return false;
    _completedGeneration=_generation;
    return true;
  }
}

// Media-session position can extrapolate using speed. Do not resend identical
// lock-screen controls on every notifier tick; publish real state changes,
// meaningful seeks and at most one ordinary moving-position refresh/second.
class MediaStatePublisher {
  String? _key;
  int _position=0;
  int _time=0;
  bool shouldPublish({required String key,required int positionMs,
      required double speed,required int nowMs}) {
    final elapsed=nowMs-_time;
    final estimated=_position+elapsed*speed;
    final changed=_key!=key || (positionMs-estimated).abs()>750 ||
        (elapsed>=1000 && (speed!=0 || positionMs!=_position));
    if (!changed) return false;
    _key=key;_position=positionMs;_time=nowMs;
    return true;
  }
}

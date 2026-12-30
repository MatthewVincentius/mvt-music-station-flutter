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

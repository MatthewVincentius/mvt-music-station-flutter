import 'dart:async';

/// Serialize network saves so several taps cannot saturate the player link.
class DownloadQueue {
  Future<void> _tail = Future.value();
  final _active = <String>{};
  Future<void> run(
    String key,
    Future<void> Function() work,
    void Function(int?) update,
  ) async {
    if (!_active.add(key)) return;
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    try {
      update(_active.length > 1 ? -2 : -1);
      await previous;
      update(-1);
      await work();
    } finally {
      _active.remove(key);
      done.complete();
      update(null);
    }
  }
}

Stream<List<int>> monitorDownload(
  Stream<List<int>> input,
  int? size,
  void Function(int) update,
) async* {
  var count = 0, last = -1;
  final clock = Stopwatch()..start();
  update(0);
  await for (final chunk in input) {
    count += chunk.length;
    if (size != null && size > 0) {
      final percent = (100 * count ~/ size).clamp(1, 99);
      if (percent != last && (last < 0 || clock.elapsedMilliseconds >= 150)) {
        last = percent;
        clock.reset();
        update(percent);
      }
    }
    yield chunk;
  }
  update(100);
}

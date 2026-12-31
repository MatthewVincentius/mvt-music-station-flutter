import 'dart:convert';

/// Strictly bounded, allow-listed diagnostic data. This layer accepts no
/// track identifier/title, lyrics, URI, headers, credentials or raw exception.
enum PlaybackDiagEvent {
  appStart, recordingEnabled, serviceInit, lifecycle, platform, platformUnavailable,
  route, state, heartbeat, failure, focus, noisy, mediaPlay, mediaPause,
  taskRemoved, webPauseObserved, nativeCandidateFailure, webAutoplayBlocked, webProviderError,
  mediaSkipNext, mediaSkipPrevious, skipAccepted, skipCoalesced, selectionStarted, nativeCandidateReady,
}

enum PlaybackRoute { idle, resolving, offlineFile, cacheFile, providerCache, nativeHttp, web }

class PlaybackDiagnosticRing {
  PlaybackDiagnosticRing({this.capacity = 120});
  final int capacity;
  final List<Map<String, Object?>> _events = [];

  static const _boolKeys = {
    'enabled', 'serviceInitialized', 'requested', 'playing', 'loading', 'skipAutomatic',
    'nativeReady', 'webReady', 'authorizedNative', 'webAutoplayBlocked', 'webForeground', 'webSurfaceVisible', 'webResumeNotice', 'focusBegin', 'isInteractive', 'isDeviceIdle',
    'powerSaveMode', 'batteryOptimizationExempt', 'backgroundRestricted',
    'notificationsEnabled', 'serviceRunning', 'serviceForeground',
  };
  static const _intKeys = {
    'run', 'elapsedMs', 'positionMs', 'durationMs', 'webState', 'sdk',
    'notificationImportance', 'dataSaverStatus', 'candidateElapsedMs', 'sourceSetupMs', 'firstSampleMs', 'selectionGeneration',
  };
  static const _strings = {
    'engine': {'IDLE', 'Offline', 'Cache', 'NP', 'EXO', 'YTEX', 'WEB'},
    'route': {'idle', 'resolving', 'offlineFile', 'cacheFile', 'providerCache', 'nativeHttp', 'web'},
    'nativeState': {'idle', 'loading', 'buffering', 'ready', 'completed'},
    'lifecycle': {'detached', 'resumed', 'inactive', 'hidden', 'paused'},
    'issue': {'denied', 'unavailable', 'timeout', 'buffering', 'network', 'format', 'interrupted', 'providerIdentity', 'start'},
    'candidateStage': {'sourceSetup','volume','firstSample','play','decoder'},
    'skipDirection': {'next','previous'},
    'focusType': {'duck', 'pause', 'unknown'},
    'network': {'wifi', 'cellular', 'ethernet', 'vpn', 'other', 'none'},
    'serviceStatus': {'initialized', 'failed', 'unavailable'},
  };

  List<Map<String, Object?>> get events =>
      List<Map<String,Object?>>.unmodifiable(
        _events.map((event) => Map<String,Object?>.unmodifiable(event)));

  void add(PlaybackDiagEvent event, Map<String, Object?> fields) {
    final safe = <String, Object?>{'event':event.name};
    for (final entry in fields.entries) {
      final k = entry.key, value = entry.value;
      if (_boolKeys.contains(k) && value is bool) {
        safe[k] = value;
      } else if (k == 'webErrorCode' && value is int &&
          const {2,5,100,101,150,153}.contains(value)) {
        safe[k] = value;
      } else if (_intKeys.contains(k) && value is int &&
          value >= -1 && value <= 2147483647) {
        safe[k] = value;
      } else if (value is String && (_strings[k]?.contains(value) ?? false)) {
        safe[k] = value;
      }
    }
    _events.add(safe);
    if (_events.length > capacity) {
      _events.removeRange(0,_events.length-capacity);
    }
  }

  void restore(String raw) {
    _events.clear();
    try {
      final data = jsonDecode(raw);
      if (data is! List) return;
      for (final value in data) {
        if (value is! Map<String,dynamic>) continue;
        for (final event in PlaybackDiagEvent.values) {
          if (value['event'] == event.name) {
            add(event,value);
            break;
          }
        }
      }
    } catch (_) {
      _events.clear();
    }
  }

  String encode() => jsonEncode(_events);
}

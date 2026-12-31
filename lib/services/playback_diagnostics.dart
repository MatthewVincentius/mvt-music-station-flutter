import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'playback_diagnostic_ring.dart';

/// Opt-in local diagnostics. No telemetry, upload or track metadata.
class PlaybackDiagnostics {
  PlaybackDiagnostics._();
  static final instance = PlaybackDiagnostics._();
  static const _enabledKey = 'mvtPlaybackDiagnosticsEnabledV1';
  static const _eventsKey = 'mvtPlaybackDiagnosticsEventsV1';
  static const _runKey = 'mvtPlaybackDiagnosticsRunV1';
  static const _platform = MethodChannel('com.mvt.musicstation/playback-diagnostics');

  final enabled = ValueNotifier<bool>(false);
  final ring = PlaybackDiagnosticRing();
  final _clock = Stopwatch()..start();
  SharedPreferences? _preferences;
  Future<void> _pendingWrite = Future<void>.value();
  int _run = 0;
  bool _platformInFlight = false;

  Future<void> initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _preferences = prefs;
      ring.restore(prefs.getString(_eventsKey) ?? '[]');
      _run = (prefs.getInt(_runKey) ?? 0) + 1;
      enabled.value = prefs.getBool(_enabledKey) ?? false;
      if (enabled.value) await prefs.setInt(_runKey,_run);
      record(PlaybackDiagEvent.appStart);
    } catch (_) {
      // Diagnostics cannot prevent the app starting.
    }
  }

  Future<void> setEnabled(bool value) async {
    if (enabled.value == value) return;
    enabled.value = value;
    try {
      await _preferences?.setBool(_enabledKey,value);
      if (value) await _preferences?.setInt(_runKey,_run);
    } catch (_) {}
    if (value) {
      record(PlaybackDiagEvent.recordingEnabled);
      await snapshotPlatform();
    }
  }

  void record(PlaybackDiagEvent event, [Map<String,Object?> fields = const {}]) {
    if (!enabled.value) return;
    ring.add(event, {...fields,'run':_run,'elapsedMs':_clock.elapsedMilliseconds});
    final prefs = _preferences;
    if (prefs == null) return;
    final encoded = ring.encode();
    _pendingWrite = _pendingWrite.then((_) async {
      try { await prefs.setString(_eventsKey, encoded); } catch (_) {}
    });
  }

  Future<void> snapshotPlatform() async {
    if (!enabled.value || _platformInFlight || defaultTargetPlatform != TargetPlatform.android) return;
    _platformInFlight = true;
    try {
      final raw = await _platform.invokeMapMethod<String,Object?>('snapshot')
          .timeout(const Duration(seconds:2));
      if (raw == null) {
        record(PlaybackDiagEvent.platformUnavailable);
      } else {
        record(PlaybackDiagEvent.platform,raw);
      }
    } catch (_) {
      record(PlaybackDiagEvent.platformUnavailable);
    } finally {
      _platformInFlight = false;
    }
  }

  String report() => const JsonEncoder.withIndent('  ').convert({
    'schema': 1,
    'app': 'MVT playback diagnostic',
    'version': '2.1.2-transporttest',
    'build':49,
    'events': ring.events,
  });
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sleep_detector.dart';

/// Sleep Detect settings, the accelerometer stream (from the Air Gesture
/// plugin — no new sensor code) and the saved "fell asleep here" spots.
class SleepService {
  SleepService._();
  static final SleepService instance = SleepService._();

  static const _kSettings = 'sleep_detect_v1';
  static const _kSpots = 'sleep_spots_v1';

  /// Accelerometer change per reading, at SENSOR_DELAY_NORMAL. Native
  /// registers the sensor only while this is listened to.
  static const EventChannel _motion = EventChannel('com.vidnexa.videoplayer/air_gesture/motion');

  final ValueNotifier<SleepSettings> settings = ValueNotifier(const SleepSettings());

  /// Video id → spot. The Continue watching row listens for its moon icon.
  final ValueNotifier<Map<String, SleepSpot>> spots = ValueNotifier(const {});

  Future<void>? _loading;

  Future<void> load() => _loading ??= () async {
        try {
          final p = await SharedPreferences.getInstance();
          final s = p.getString(_kSettings);
          settings.value = SleepSettings.fromJson(s == null ? null : jsonDecode(s));
          final raw = p.getString(_kSpots);
          final m = raw == null ? const {} : jsonDecode(raw) as Map;
          spots.value = {
            for (final e in m.entries)
              if (e.value is Map) e.key as String: SleepSpot.fromJson(e.value as Map),
          };
        } catch (e) {
          debugPrint('SleepService load failed: $e');
        }
      }();

  Future<void> saveSettings(SleepSettings s) async {
    settings.value = s;
    try {
      (await SharedPreferences.getInstance()).setString(_kSettings, jsonEncode(s.toJson()));
    } catch (_) {}
  }

  Stream<double> motion() =>
      _motion.receiveBroadcastStream().map((e) => (e as num).toDouble()).handleError((_) {});

  Future<void> saveSpot(String videoId, Duration position) async {
    final next = Map<String, SleepSpot>.from(spots.value)
      ..[videoId] = SleepSpot(position, DateTime.now());
    // Only the latest few matter.
    if (next.length > 30) {
      final oldest = next.entries.reduce((a, b) => a.value.at.isBefore(b.value.at) ? a : b).key;
      next.remove(oldest);
    }
    await _saveSpots(next);
  }

  Future<void> clearSpot(String videoId) async {
    if (!spots.value.containsKey(videoId)) return;
    await _saveSpots(Map.of(spots.value)..remove(videoId));
  }

  Future<void> _saveSpots(Map<String, SleepSpot> m) async {
    spots.value = m;
    try {
      (await SharedPreferences.getInstance())
          .setString(_kSpots, jsonEncode({for (final e in m.entries) e.key: e.value.toJson()}));
    } catch (_) {}
  }
}

class SleepSpot {
  const SleepSpot(this.position, this.at);

  final Duration position;
  final DateTime at;

  Map<String, int> toJson() => {'p': position.inMilliseconds, 't': at.millisecondsSinceEpoch};

  static SleepSpot fromJson(Map j) => SleepSpot(
        Duration(milliseconds: (j['p'] as num?)?.toInt() ?? 0),
        DateTime.fromMillisecondsSinceEpoch((j['t'] as num?)?.toInt() ?? 0),
      );
}

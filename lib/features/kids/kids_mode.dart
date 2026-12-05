import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../ads/ads_manager.dart';
import '../recap/recap_log.dart';
import 'kids_clock.dart';

/// Parent-chosen Kids Mode settings.
class KidsSettings {
  const KidsSettings({
    this.folders = const [],
    this.limitMinutes = 60,
    this.volumeCapOn = true,
    this.volumeCap = 0.6,
    this.screenPinning = false,
    this.biometricExit = true,
  });

  /// Album ids the child may watch.
  final List<String> folders;
  final int limitMinutes;
  final bool volumeCapOn;
  final double volumeCap;
  final bool screenPinning;
  final bool biometricExit;

  KidsSettings copyWith({
    List<String>? folders,
    int? limitMinutes,
    bool? volumeCapOn,
    double? volumeCap,
    bool? screenPinning,
    bool? biometricExit,
  }) =>
      KidsSettings(
        folders: folders ?? this.folders,
        limitMinutes: limitMinutes ?? this.limitMinutes,
        volumeCapOn: volumeCapOn ?? this.volumeCapOn,
        volumeCap: volumeCap ?? this.volumeCap,
        screenPinning: screenPinning ?? this.screenPinning,
        biometricExit: biometricExit ?? this.biometricExit,
      );

  Map<String, Object> toJson() => {
        'f': folders,
        'l': limitMinutes,
        'vo': volumeCapOn,
        'v': volumeCap,
        'p': screenPinning,
        'b': biometricExit,
      };

  static KidsSettings fromJson(Object? j) {
    if (j is! Map) return const KidsSettings();
    return KidsSettings(
      folders: (j['f'] as List?)?.whereType<String>().toList() ?? const [],
      limitMinutes: (j['l'] as num?)?.toInt() ?? 60,
      volumeCapOn: j['vo'] as bool? ?? true,
      volumeCap: (j['v'] as num?)?.toDouble() ?? 0.6,
      screenPinning: j['p'] as bool? ?? false,
      biometricExit: j['b'] as bool? ?? true,
    );
  }
}

/// Kids Mode state. While [active], no ad of any kind is requested or
/// shown, and nothing is logged for the Monthly Recap. Survives app
/// restarts: the splash opens the child's screen again.
class KidsMode {
  KidsMode._();
  static final KidsMode instance = KidsMode._();

  static const _kSettings = 'kids_settings_v1';
  static const _kPin = 'kids_pin_v1';
  static const _kActive = 'kids_active_v1';
  static const _kUsage = 'kids_usage_v1';
  static const _lock = MethodChannel('com.vidnexa.videoplayer/kids_lock');

  final ValueNotifier<KidsSettings> settings = ValueNotifier(const KidsSettings());
  final ValueNotifier<bool> active = ValueNotifier(false);
  late final ValueNotifier<KidsUsage> usage = ValueNotifier(KidsUsage(day: kidsDayKey(DateTime.now())));

  bool _hasPin = false;
  Future<void>? _loading;

  bool get hasPin => _hasPin;

  /// Set up = a PIN and at least one folder.
  bool get isSetUp => _hasPin && settings.value.folders.isNotEmpty;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString(_kSettings);
      settings.value = KidsSettings.fromJson(s == null ? null : jsonDecode(s));
      _hasPin = p.getString(_kPin) != null;
      final u = p.getString(_kUsage);
      usage.value = KidsUsage.fromJson(u == null ? null : jsonDecode(u), DateTime.now());
      if (p.getBool(_kActive) ?? false) _applyActive(true);
    } catch (e) {
      debugPrint('KidsMode load failed: $e');
    }
  }

  Future<void> saveSettings(KidsSettings s) async {
    settings.value = s;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kSettings, jsonEncode(s.toJson()));
  }

  Future<void> setPin(String pin) async {
    final salt = newKidsSalt();
    final p = await SharedPreferences.getInstance();
    await p.setString(_kPin, jsonEncode({'s': salt, 'h': hashKidsPin(pin, salt)}));
    _hasPin = true;
  }

  Future<bool> verifyPin(String pin) async {
    try {
      final p = await SharedPreferences.getInstance();
      final j = jsonDecode(p.getString(_kPin) ?? '{}') as Map;
      final salt = j['s'] as String?, hash = j['h'] as String?;
      return salt != null && hash != null && hashKidsPin(pin, salt) == hash;
    } catch (_) {
      return false;
    }
  }

  Future<void> start() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kActive, true);
    _applyActive(true);
    if (settings.value.screenPinning) await setScreenPinning(true);
  }

  Future<void> exit() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kActive, false);
    await setScreenPinning(false);
    _applyActive(false);
  }

  void _applyActive(bool on) {
    active.value = on;
    AdsManager.setKidsMode(on);
    RecapLog.suppressed = on;
    if (on) {
      RecapLog.video.stop();
      RecapLog.music.stop();
    }
  }

  /// Android screen pinning (startLockTask): the child can't leave the app
  /// without the parent's unpin gesture.
  Future<void> setScreenPinning(bool on) async {
    try {
      await _lock.invokeMethod(on ? 'start' : 'stop');
    } catch (e) {
      debugPrint('Kids lock task failed: $e');
    }
  }

  /// Counts [seconds] of watching today (resets at midnight).
  Future<void> addWatched(int seconds) => _setUsage(usage.value.forDay(DateTime.now()).addSeconds(seconds));

  Future<void> addBonus() => _setUsage(usage.value.forDay(DateTime.now()).addBonus(kKidsBonusMinutes));

  /// Today's usage, rolled over if midnight passed.
  KidsUsage get today {
    final u = usage.value.forDay(DateTime.now());
    if (!identical(u, usage.value)) unawaited(_setUsage(u));
    return u;
  }

  Future<void> _setUsage(KidsUsage u) async {
    usage.value = u;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kUsage, jsonEncode(u.toJson()));
    } catch (_) {}
  }
}

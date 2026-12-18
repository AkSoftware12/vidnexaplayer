import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/themes/theme_system_channel.dart';

/// Features that a rewarded ad can unlock, and for how long the unlock lasts.
///
/// A rewarded ad buys a *window*, not a single use. Charging one ad per photo
/// would mean four ads to enhance four photos, which is the kind of pacing
/// that gets an app uninstalled rather than monetised.
class RewardedUnlock {
  RewardedUnlock._();

  static final RewardedUnlock instance = RewardedUnlock._();

  /// The Enhance-to-4K tool. The heaviest thing the gallery does — a full
  /// resample and sharpen pass per photo — so it is the one place where asking
  /// for something in return is honest.
  static const String enhance4k = 'enhance_4k';

  /// Saving a filtered photo. A separate key from [enhance4k] on purpose:
  /// each tool's window is its own, so an ad watched to save a filter does
  /// not quietly hand over 4K enhance as well, and vice versa. They are
  /// stored under different preference keys and expire independently.
  static const String filters = 'filters';

  /// The video player's HDR look. Its own window too — turning HDR on is free
  /// to try in the popup's before/after preview, and turning it off never
  /// needs an ad.
  static const String hdr = 'hdr';

  static const Duration window = Duration(minutes: 30);

  /// HDR's window is short on purpose: it is a look applied while watching,
  /// so the player switches it off again when the window ends (see the video
  /// player's `_scheduleHdrExpiry`) and one ad buys two minutes of it.
  /// Keep this a whole number of minutes: the popup and the post-ad note say
  /// "{minutes} minutes".
  static const Duration hdrWindow = Duration(minutes: 2);

  /// App themes (`app_theme_<id>`) and music player themes
  /// (`music_theme_<id>`): one ad = 24 hours.
  static const Duration themeWindow = Duration(hours: 24);

  static bool isThemeKey(String feature) =>
      feature.startsWith('app_theme_') || feature.startsWith('music_theme_');

  /// How long one ad unlocks [feature] for.
  static Duration windowFor(String feature) => feature == hdr
      ? hdrWindow
      : isThemeKey(feature)
          ? themeWindow
          : window;

  /// When [feature]'s current window ends, or null if it is not unlocked.
  Future<DateTime?> unlockedUntil(String feature) async {
    if (isThemeKey(feature)) {
      final left = await remaining(feature);
      return left == null ? null : DateTime.now().add(left);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final until = prefs.getInt(_key(feature));
      if (until == null) return null;
      final end = DateTime.fromMillisecondsSinceEpoch(until);
      return end.isAfter(DateTime.now()) ? end : null;
    } catch (error) {
      debugPrint('RewardedUnlock.unlockedUntil failed: $error');
      return null;
    }
  }

  static String _key(String feature) => 'rewarded_unlock_$feature';

  /// Whether [feature] is currently unlocked.
  ///
  /// Returns false on any storage failure — never throws. The caller then
  /// offers the ad, which is the recoverable direction to fail in.
  Future<bool> isUnlocked(String feature) async {
    if (isThemeKey(feature)) return await remaining(feature) != null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final until = prefs.getInt(_key(feature));
      if (until == null) return false;
      return DateTime.now().millisecondsSinceEpoch < until;
    } catch (error) {
      debugPrint('RewardedUnlock.isUnlocked failed: $error');
      return false;
    }
  }

  /// Opens the unlock window for [feature]. Called only after a reward was
  /// actually earned, or when no ad could be served at all.
  Future<void> unlock(String feature, {Duration? duration}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final length = duration ?? windowFor(feature);
      await prefs.setInt(
        _key(feature),
        DateTime.now().add(length).millisecondsSinceEpoch,
      );
      if (isThemeKey(feature)) {
        final now = await ThemeSystemChannel.clock();
        final wall = now?.wallMs ?? DateTime.now().millisecondsSinceEpoch;
        await prefs.setString(
          _clockKey(feature),
          _Anchor(
            boot: now?.boot ?? -1,
            elapsed: now?.elapsedMs ?? -1,
            used: 0,
            lastWall: wall,
            window: length.inMilliseconds,
          ).encode(),
        );
      }
    } catch (error) {
      debugPrint('RewardedUnlock.unlock failed: $error');
    }
  }

  // ---------------------------------------------------------------------------
  // Clock-proof windows (themes)
  //
  // There is no server time, so a plain "until <wall clock>" could be
  // stretched by setting the phone's date back. Instead the time already
  // USED is counted:
  //  * same boot: SystemClock.elapsedRealtime() — the user cannot change it;
  //  * after a reboot: elapsed since boot, plus the wall-clock gap between the
  //    last check and the boot, never negative (a clock set back adds 0);
  //  * no native clock (headless start): forward wall-clock steps only.
  // Every check re-anchors, so the stored "used" only ever grows.
  // ---------------------------------------------------------------------------

  static String _clockKey(String feature) => 'rewarded_unlock_${feature}_clock';

  /// Milliseconds of a window used so far, from the last stored check
  /// (anchor*) and a new clock reading (null [elapsed] = no native clock).
  @visibleForTesting
  static int usedMs({
    required int anchorBoot,
    required int anchorElapsed,
    required int anchorUsed,
    required int anchorWall,
    required int? boot,
    required int? elapsed,
    required int wall,
  }) {
    if (elapsed == null || elapsed < 0 || anchorElapsed < 0) {
      // Wall clock only: forward steps count, a clock set back counts 0.
      return anchorUsed + math.max<int>(0, wall - anchorWall);
    }
    final sameBoot =
        anchorBoot < 0 || boot == null || boot < 0 || boot == anchorBoot;
    if (sameBoot && elapsed >= anchorElapsed) {
      return anchorUsed + (elapsed - anchorElapsed);
    }
    // Rebooted: the wall time between the last check and this boot (never
    // negative), plus the time since this boot.
    final bootWall = wall - elapsed;
    return anchorUsed + math.max<int>(0, bootWall - anchorWall) + elapsed;
  }

  /// Time left on [feature]'s window, or null when it is not unlocked.
  Future<Duration?> remaining(String feature) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final until = prefs.getInt(_key(feature));
      if (until == null) return null;
      final anchor = _Anchor.decode(prefs.getString(_clockKey(feature)));
      if (anchor == null) {
        // Unlocked before this version: wall clock only.
        final left = until - DateTime.now().millisecondsSinceEpoch;
        return left > 0 ? Duration(milliseconds: left) : null;
      }

      final now = await ThemeSystemChannel.clock();
      final wall = now?.wallMs ?? DateTime.now().millisecondsSinceEpoch;
      final used = usedMs(
        anchorBoot: anchor.boot,
        anchorElapsed: anchor.elapsed,
        anchorUsed: anchor.used,
        anchorWall: anchor.lastWall,
        boot: now?.boot,
        elapsed: now?.elapsedMs,
        wall: wall,
      );

      final left = anchor.window - used;
      if (left <= 0) {
        await prefs.remove(_key(feature));
        await prefs.remove(_clockKey(feature));
        return null;
      }
      await prefs.setString(
        _clockKey(feature),
        _Anchor(
          boot: now?.boot ?? anchor.boot,
          elapsed: now?.elapsedMs ?? -1,
          used: used,
          lastWall: math.max(wall, anchor.lastWall),
          window: anchor.window,
        ).encode(),
      );
      return Duration(milliseconds: left);
    } catch (error) {
      debugPrint('RewardedUnlock.remaining failed: $error');
      return null;
    }
  }
}

/// Stored state of a clock-proof window.
class _Anchor {
  const _Anchor({
    required this.boot,
    required this.elapsed,
    required this.used,
    required this.lastWall,
    required this.window,
  });

  final int boot;
  final int elapsed;
  final int used;
  final int lastWall;
  final int window;

  String encode() => '$boot,$elapsed,$used,$lastWall,$window';

  static _Anchor? decode(String? raw) {
    if (raw == null) return null;
    final p = raw.split(',');
    if (p.length != 5) return null;
    final v = p.map(int.tryParse).toList();
    if (v.any((x) => x == null)) return null;
    return _Anchor(
      boot: v[0]!,
      elapsed: v[1]!,
      used: v[2]!,
      lastWall: v[3]!,
      window: v[4]!,
    );
  }
}

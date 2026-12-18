import 'package:flutter/services.dart';

/// One reading of the phone's clocks, taken together on the Android side.
class ThemeClockSample {
  const ThemeClockSample({
    required this.elapsedMs,
    required this.boot,
    required this.wallMs,
  });

  /// `SystemClock.elapsedRealtime()`: time since boot, unaffected by the user
  /// changing the date/time.
  final int elapsedMs;

  /// `Settings.Global.BOOT_COUNT`, or -1 where the phone does not report it.
  final int boot;

  /// `System.currentTimeMillis()`: the wall clock (can be changed by the user).
  final int wallMs;
}

/// Tiny bridge to ThemeSystemPlugin.kt: clocks for the 24-hour theme unlock
/// and the battery-saver state for theme effects.
class ThemeSystemChannel {
  ThemeSystemChannel._();

  static const MethodChannel _ch =
      MethodChannel('com.vidnexa.videoplayer/theme_system');

  /// Null when the channel is not reachable (e.g. the engine runs headless
  /// for background audio, before an Activity exists).
  static Future<ThemeClockSample?> clock() async {
    try {
      final m = await _ch
          .invokeMapMethod<String, dynamic>('clock')
          .timeout(const Duration(seconds: 2));
      if (m == null) return null;
      final elapsed = (m['elapsed'] as num?)?.toInt();
      final wall = (m['wall'] as num?)?.toInt();
      if (elapsed == null || wall == null) return null;
      return ThemeClockSample(
        elapsedMs: elapsed,
        boot: (m['boot'] as num?)?.toInt() ?? -1,
        wallMs: wall,
      );
    } catch (_) {
      return null;
    }
  }

  /// Whether Android's battery saver is on. False when unknown.
  static Future<bool> powerSave() async {
    try {
      return await _ch
              .invokeMethod<bool>('powerSave')
              .timeout(const Duration(seconds: 2)) ??
          false;
    } catch (_) {
      return false;
    }
  }
}

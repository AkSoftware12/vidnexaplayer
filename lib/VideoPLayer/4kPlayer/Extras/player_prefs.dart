import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The 4K player's "Player settings": how far the ± buttons and double-tap
/// jump, and whether a long press plays at 2× until released.
class VideoPlayerPrefs {
  VideoPlayerPrefs._();
  static final VideoPlayerPrefs instance = VideoPlayerPrefs._();

  static const String _seekKey = 'video_seek_seconds';
  static const String _holdKey = 'video_hold_2x';
  static const List<int> seekChoices = [5, 10, 15, 30];

  final ValueNotifier<int> seekSeconds = ValueNotifier<int>(10);
  final ValueNotifier<bool> holdFor2x = ValueNotifier<bool>(true);

  Future<void>? _load;

  Future<void> ensureLoaded() => _load ??= () async {
        try {
          final p = await SharedPreferences.getInstance();
          final s = p.getInt(_seekKey);
          if (s != null && seekChoices.contains(s)) seekSeconds.value = s;
          holdFor2x.value = p.getBool(_holdKey) ?? true;
        } catch (_) {}
      }();

  Future<void> setSeekSeconds(int s) async {
    seekSeconds.value = s;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt(_seekKey, s);
    } catch (_) {}
  }

  Future<void> setHoldFor2x(bool on) async {
    holdFor2x.value = on;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_holdKey, on);
    } catch (_) {}
  }
}

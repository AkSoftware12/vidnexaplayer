import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings that only the TV has (the phone's own settings — seek step,
/// preferred audio language, audio sync, hidden folders, theme, language,
/// Kids PIN — are reused as they are, see tv_settings.dart).
class TvPrefs {
  TvPrefs._();
  static final TvPrefs instance = TvPrefs._();

  static const subSizes = <double>[24, 30, 36, 44];
  static const subColors = <Color>[Colors.white, Color(0xFFFFE14D), Color(0xFF7DF9FF), Color(0xFFA6FF8F)];
  static const autoNextChoices = [0, 5, 10, 15];
  static const boostChoices = [100, 125, 150];
  static const screensaverChoices = [0, 2, 5, 10];
  static const slideChoices = [3, 5, 10, 15];
  static const sleepChoices = [0, 30, 60];

  final ValueNotifier<int> subSize = ValueNotifier(2);
  final ValueNotifier<int> subColor = ValueNotifier(0);

  /// Two-letter code, or null: whatever the file says.
  final ValueNotifier<String?> subLang = ValueNotifier(null);

  /// Seconds the "next episode" card counts down before an episode ends; 0 = off.
  final ValueNotifier<int> autoNext = ValueNotifier(10);
  final ValueNotifier<bool> resume = ValueNotifier(true);
  final ValueNotifier<bool> night = ValueNotifier(false);
  final ValueNotifier<int> boost = ValueNotifier(100);

  /// Minutes without a key press before the photo screensaver; 0 = off.
  final ValueNotifier<int> screensaver = ValueNotifier(5);
  final ValueNotifier<int> slideSecs = ValueNotifier(5);
  final ValueNotifier<bool> overscan = ValueNotifier(false);
  final ValueNotifier<bool> openUsb = ValueNotifier(false);

  /// Folder paths that need the Kids PIN.
  final ValueNotifier<Set<String>> locked = ValueNotifier(<String>{});

  /// Sleep timer started with every video, in minutes; 0 = off.
  final ValueNotifier<int> sleep = ValueNotifier(0);

  /// The PIN was given this session: locked folders show until the app closes.
  bool unlocked = false;

  late final Map<String, ValueNotifier<int>> _ints = {
    'tv_sub_size': subSize,
    'tv_sub_color': subColor,
    'tv_auto_next': autoNext,
    'tv_boost': boost,
    'tv_screensaver': screensaver,
    'tv_slide_secs': slideSecs,
    'tv_sleep_min': sleep,
  };
  late final Map<String, ValueNotifier<bool>> _bools = {
    'tv_resume': resume,
    'tv_night': night,
    'tv_overscan': overscan,
    'tv_open_usb': openUsb,
  };

  Future<void>? _load;

  Future<void> load() => _load ??= () async {
        try {
          final p = await SharedPreferences.getInstance();
          _ints.forEach((k, n) => n.value = p.getInt(k) ?? n.value);
          _bools.forEach((k, n) => n.value = p.getBool(k) ?? n.value);
          subLang.value = p.getString('tv_sub_lang');
          locked.value = (p.getStringList('tv_locked_dirs') ?? const []).toSet();
        } catch (_) {}
      }();

  Future<void> setInt(ValueNotifier<int> n, int v) async {
    n.value = v;
    final key = _ints.entries.firstWhere((e) => e.value == n).key;
    try {
      await (await SharedPreferences.getInstance()).setInt(key, v);
    } catch (_) {}
  }

  Future<void> setBool(ValueNotifier<bool> n, bool v) async {
    n.value = v;
    final key = _bools.entries.firstWhere((e) => e.value == n).key;
    try {
      await (await SharedPreferences.getInstance()).setBool(key, v);
    } catch (_) {}
  }

  Future<void> setSubLang(String? code) async {
    subLang.value = code;
    try {
      final p = await SharedPreferences.getInstance();
      code == null ? await p.remove('tv_sub_lang') : await p.setString('tv_sub_lang', code);
    } catch (_) {}
  }

  Future<void> setLocked(Set<String> dirs) async {
    locked.value = dirs;
    try {
      await (await SharedPreferences.getInstance()).setStringList('tv_locked_dirs', dirs.toList());
    } catch (_) {}
  }

  /// The next value after [v] in [choices] (wraps around).
  static int next(List<int> choices, int v) {
    final i = choices.indexOf(v);
    return choices[(i + 1) % choices.length];
  }
}

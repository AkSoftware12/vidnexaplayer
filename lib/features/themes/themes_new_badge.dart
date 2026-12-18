import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import 'theme_strings.dart';

/// "NEW" next to the Themes entries: for the first 2 weeks, until the Themes
/// screen has been opened once.
class ThemesNew {
  ThemesNew._();

  static const String _kFirst = 'themes_new_first_seen';
  static const String _kVisited = 'themes_new_visited';
  static const Duration _period = Duration(days: 14);

  /// Starts false so a badge never flashes on and off at start-up.
  static final ValueNotifier<bool> show = ValueNotifier<bool>(false);
  static bool _loaded = false;

  static Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_kVisited) ?? false) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      final first = prefs.getInt(_kFirst) ?? now;
      if (!prefs.containsKey(_kFirst)) await prefs.setInt(_kFirst, now);
      show.value = now - first < _period.inMilliseconds;
    } catch (_) {}
  }

  static Future<void> markVisited() async {
    show.value = false;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kVisited, true);
    } catch (_) {}
  }
}

/// The red "NEW" pill (same look as the app's NewBadge).
class ThemesNewBadge extends StatelessWidget {
  const ThemesNewBadge({super.key});

  @override
  Widget build(BuildContext context) {
    ThemesNew._load();
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    return ValueListenableBuilder<bool>(
      valueListenable: ThemesNew.show,
      builder: (context, on, _) {
        if (!on) return const SizedBox.shrink();
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
          decoration: BoxDecoration(
            color: const Color(0xFFE11D48),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            ThemeStrings.t(lang, 'tm_new'),
            textScaler: TextScaler.noScaling,
            style: const TextStyle(
              fontFamily: 'Outfit',
              fontSize: 9,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: 0.5,
            ),
          ),
        );
      },
    );
  }
}

/// The colourful square used as the Themes line's icon.
class ThemesRowIcon extends StatelessWidget {
  const ThemesRowIcon({super.key, required this.size, this.radius = 10});

  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: const SweepGradient(
          colors: [
            Color(0xFFF472B6),
            Color(0xFFFBBF24),
            Color(0xFF34D399),
            Color(0xFF38BDF8),
            Color(0xFF8B5CF6),
            Color(0xFFF472B6),
          ],
        ),
      ),
      child: Icon(Icons.palette_rounded, color: Colors.white, size: size * 0.5),
    );
  }
}

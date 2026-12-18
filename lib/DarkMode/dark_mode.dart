import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:videoplayer/DarkMode/accent_preset.dart';
import 'package:videoplayer/DarkMode/styles/theme_data_style.dart';
import 'package:videoplayer/Utils/color.dart';
import 'package:videoplayer/Utils/app_palette.dart';
import 'package:videoplayer/features/themes/app_theme.dart';
import 'package:videoplayer/features/themes/app_theme_controller.dart';
import 'package:videoplayer/features/themes/app_theme_data.dart';
import 'package:videoplayer/theme/theme_bridge.dart';

/// Holds the theme choice — light / dark / follow the system — and the accent
/// colour, and persists both.
///
/// Previously this only stored a light-or-dark bool, so "follow system" was
/// not expressible at all and the app ignored the device's own dark setting.
class ThemeProvider extends ChangeNotifier {
  ThemeProvider() {
    // The Themes feature (20 app themes, preview, night override) lives in
    // AppThemeController; while none of its new themes is on, everything
    // below behaves exactly as before.
    AppThemeController.instance.addListener(_onAppThemeChanged);
  }

  static const String _modeKey = 'themeMode';
  static const String _accentKey = 'themeAccent';
  static const String _textScaleKey = 'textScale';

  /// The text sizes offered in Profile → Text size. Small steps on purpose:
  /// the layout was sized for 1.0 and stays intact up to about 1.25.
  static const List<double> textScales = [0.9, 1.0, 1.1, 1.2];

  /// The pre-existing light/dark flag. Read once on upgrade so a user who had
  /// chosen dark keeps it instead of being reset to light.
  static const String _legacyDarkKey = 'isDarkMode';

  ThemeMode _mode = ThemeMode.light;
  AccentPreset _accent = AccentPreset.ultra;

  AppThemeController get _themes => AppThemeController.instance;

  /// The new theme on screen (preview / choice), or null for classic.
  AppTheme? get _special => _themes.effectiveSpecial;

  /// The mode MaterialApp uses: a new theme brings its own brightness, and
  /// the night override shows Midnight Ink (classic dark).
  ThemeMode get themeMode {
    final s = _special;
    if (s != null) return s.isDark ? ThemeMode.dark : ThemeMode.light;
    if (_themes.nightActive) return ThemeMode.dark;
    return _mode;
  }

  /// The Light / Dark / System choice to show as selected; null while one of
  /// the new themes is chosen (then none of the three chips is selected).
  ThemeMode? get chosenMode => _themes.hasSpecialChoice ? null : _mode;

  /// True while a new theme is chosen: it has its own accent, so the accent
  /// dots are dimmed and a tap on one goes back to classic light/dark.
  bool get usesThemeColours => _themes.hasSpecialChoice;

  /// The accent colour on screen now.
  Color get accentColor =>
      _special?.accent ?? (isDark ? _accent.onDarkSeed : _accent.seed);

  /// The full theme on screen now, the two classic ones included.
  AppTheme get currentAppTheme =>
      _special ?? AppThemes.classic(dark: isDark, accent: _accent);

  AccentPreset get accent => _accent;

  double _textScale = 1.0;

  /// The user's app-wide text size, one of [textScales].
  double get textScale => _textScale;

  /// Whether dark is *currently* being shown, system setting included.
  ///
  /// Kept because existing screens read it. Under [ThemeMode.system] it
  /// reflects the platform, which is why it needs the window's brightness
  /// rather than just the stored choice.
  bool get isDark {
    final s = _special;
    if (s != null) return s.isDark;
    return switch (themeMode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system =>
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark,
    };
  }

  ThemeData get lightTheme {
    final s = _special;
    return s != null ? AppThemeData.of(s) : ThemeDataStyle.light(_accent);
  }

  ThemeData get darkTheme {
    final s = _special;
    return s != null ? AppThemeData.of(s) : ThemeDataStyle.dark(_accent);
  }

  ThemeData get themeDataStyle => isDark ? darkTheme : lightTheme;

  /// Reads the stored preferences. Call once during app start-up.
  Future<void> load() async {
    try {
      await _themes.load();
    } catch (_) {
      // Classic theme.
    }
    try {
      final prefs = await SharedPreferences.getInstance();

      final storedMode = prefs.getString(_modeKey);
      if (storedMode != null) {
        _mode = ThemeMode.values.firstWhere(
          (mode) => mode.name == storedMode,
          orElse: () => ThemeMode.light,
        );
      } else {
        // First run after the upgrade: carry the old boolean across.
        _mode = (prefs.getBool(_legacyDarkKey) ?? false)
            ? ThemeMode.dark
            : ThemeMode.light;
      }

      _accent = AccentPreset.fromName(prefs.getString(_accentKey));
      _applyAccent();

      final storedScale = prefs.getDouble(_textScaleKey);
      if (storedScale != null && textScales.contains(storedScale)) {
        _textScale = storedScale;
      }
      notifyListeners();
    } catch (_) {
      // Keep the defaults if prefs are unavailable.
      _applyAccent();
    }
  }

  Future<void> setMode(ThemeMode mode) async {
    // Tapping Light/Dark/System while a new theme is on goes back to classic.
    final hadTheme = _themes.hasSpecialChoice;
    if (_mode == mode && !hadTheme) return;
    _mode = mode;
    if (hadTheme) await _themes.useClassic();
    _applyAccent();
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_modeKey, mode.name);
      // Keep the legacy flag roughly in step for anything still reading it.
      await prefs.setBool(_legacyDarkKey, mode == ThemeMode.dark);
    } catch (_) {
      // Non-fatal: the theme still changed for this session.
    }
  }

  Future<void> setAccent(AccentPreset accent) async {
    final hadTheme = _themes.hasSpecialChoice;
    if (_accent == accent && !hadTheme) return;
    _accent = accent;
    if (hadTheme) await _themes.useClassic();
    _applyAccent();
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_accentKey, accent.name);
    } catch (_) {
      // Non-fatal.
    }
  }

  Future<void> setTextScale(double scale) async {
    if (_textScale == scale || !textScales.contains(scale)) return;
    _textScale = scale;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_textScaleKey, scale);
    } catch (_) {
      // Non-fatal: the size still changed for this session.
    }
  }

  /// Pushes the accent into [ColorSelect], which ~116 call sites read directly
  /// rather than going through `Theme.of(context)`.
  ///
  /// A static bridge rather than a refactor of every one of those call sites:
  /// changing it here and then calling [notifyListeners] rebuilds `MaterialApp`
  /// and with it the whole tree, so the next build reads the new value. The
  /// long-term fix is for those screens to read `colorScheme.tertiary`; until
  /// then this is what makes the picker actually change the app.
  void _applyAccent() {
    final s = _special;
    ColorSelect.maineColor = s?.accent ?? _accent.seed;
    ColorSelect.maineColor2 = s?.bottomBar ?? AppThemes.classicBar;
    AppPalette.applyRoles(s?.paletteRoles);
    final t = currentAppTheme;
    ThemeBridge.notify(ThemeColorsSnapshot(
      themeId: t.id,
      isDark: t.isDark,
      background: t.background.toARGB32(),
      backgroundEnd: t.backgroundEnd.toARGB32(),
      card: t.card.toARGB32(),
      text: t.text.toARGB32(),
      textSecondary: t.textSecondary.toARGB32(),
      accent: t.accent.toARGB32(),
      onAccent: t.onAccent.toARGB32(),
    ));
  }

  void _onAppThemeChanged() {
    _applyAccent();
    notifyListeners();
  }

  Future<void> setDark(bool value) =>
      setMode(value ? ThemeMode.dark : ThemeMode.light);

  Future<void> toggleTheme() => setDark(!isDark);

  /// Kept for backwards compatibility with existing call sites.
  void changeTheme() => toggleTheme();
}

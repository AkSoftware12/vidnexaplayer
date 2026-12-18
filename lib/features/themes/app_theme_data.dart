import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

/// MaterialApp ThemeData for a new [AppTheme], on the app's conventions
/// (see ThemeDataStyle): colorScheme.surface = page, secondary = main text,
/// primary = card (NOT the accent), tertiary = accent.
class AppThemeData {
  AppThemeData._();

  static final Map<String, ThemeData> _cache = {};

  static ThemeData of(AppTheme t) => _cache.putIfAbsent(t.id, () => _build(t));

  static ThemeData _build(AppTheme t) {
    final accentSoft = Color.alphaBlend(t.accent.withValues(alpha: 0.22), t.card);
    final scheme = t.isDark
        ? ColorScheme.dark(
            primary: t.card,
            onPrimary: t.text,
            primaryContainer: t.raised,
            onPrimaryContainer: t.text,
            secondary: t.text,
            onSecondary: t.surface,
            secondaryContainer: t.raised,
            onSecondaryContainer: t.text,
            tertiary: t.accent,
            onTertiary: t.onAccent,
            tertiaryContainer: accentSoft,
            onTertiaryContainer: t.text,
            surface: t.surface,
            onSurface: t.text,
            onSurfaceVariant: t.textSecondary,
            surfaceContainerLowest: t.surface,
            surfaceContainerLow: t.card,
            surfaceContainer: t.card,
            surfaceContainerHigh: t.card,
            surfaceContainerHighest: t.raised,
            outline: t.textSecondary,
            outlineVariant: t.divider,
            inverseSurface: t.text,
            onInverseSurface: t.surface,
            surfaceTint: Colors.transparent,
          )
        : ColorScheme.light(
            primary: t.card,
            onPrimary: t.text,
            primaryContainer: t.raised,
            onPrimaryContainer: t.text,
            secondary: t.text,
            onSecondary: t.surface,
            secondaryContainer: t.raised,
            onSecondaryContainer: t.text,
            tertiary: t.accent,
            onTertiary: t.onAccent,
            tertiaryContainer: accentSoft,
            onTertiaryContainer: t.text,
            surface: t.surface,
            onSurface: t.text,
            onSurfaceVariant: t.textSecondary,
            surfaceContainerLowest: t.card,
            surfaceContainerLow: t.card,
            surfaceContainer: t.card,
            surfaceContainerHigh: t.card,
            surfaceContainerHighest: t.raised,
            outline: t.textSecondary,
            outlineVariant: t.divider,
            inverseSurface: t.text,
            onInverseSurface: t.surface,
            surfaceTint: Colors.transparent,
          );

    final a = t.accent;
    return ThemeData(
      useMaterial3: true,
      brightness: t.isDark ? Brightness.dark : Brightness.light,
      fontFamily: 'Poppins',
      scaffoldBackgroundColor: t.surface,
      canvasColor: t.surface,
      cardColor: t.card,
      dividerColor: t.divider,
      colorScheme: scheme,
      iconTheme: IconThemeData(color: t.icon),
      dividerTheme: DividerThemeData(color: t.divider),
      dialogTheme: DialogThemeData(
        backgroundColor: t.card,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontFamily: 'Poppins',
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: t.text,
        ),
        contentTextStyle: TextStyle(
          fontFamily: 'Poppins',
          fontSize: 14,
          color: t.body,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: t.card,
        modalBackgroundColor: t.card,
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: t.card,
        surfaceTintColor: Colors.transparent,
        textStyle: TextStyle(fontFamily: 'Poppins', color: t.text),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: t.text,
        contentTextStyle: TextStyle(fontFamily: 'Poppins', color: t.surface),
        actionTextColor: t.isDark ? t.surface : a,
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: t.bottomBar,
        selectedItemColor: t.onBottomBar,
        unselectedItemColor: t.onBottomBarMuted,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: a,
        selectionColor: a.withValues(alpha: 0.30),
        selectionHandleColor: a,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: a,
        foregroundColor: t.onAccent,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: a),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? t.onAccent : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? a : null,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: a,
        thumbColor: a,
        overlayColor: a.withValues(alpha: 0.16),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: a),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? a : null,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? a : null,
        ),
        checkColor: WidgetStateProperty.all(t.onAccent),
      ),
      tabBarTheme: TabBarThemeData(
        indicatorColor: a,
        labelColor: t.text,
        unselectedLabelColor: t.textSecondary,
      ),
    );
  }
}

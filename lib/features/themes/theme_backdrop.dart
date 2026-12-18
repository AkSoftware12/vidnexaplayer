import 'package:material_ui/material_ui.dart';

import '../../Utils/app_palette.dart';
import 'app_theme.dart';
import 'app_theme_controller.dart';
import 'theme_effects.dart';

/// The page background of the main screens: the theme's gentle gradient and,
/// for Live and some Premium themes, its background animation behind [child].
/// With the classic theme it is the plain page colour, exactly as before.
class ThemeBackdrop extends StatelessWidget {
  const ThemeBackdrop({super.key, required this.child});

  final Widget child;

  /// Scaffold colour for a page that sits on a [ThemeBackdrop]: transparent
  /// while a new theme paints its gradient, else the usual page colour.
  static Color get pageColor =>
      AppThemeController.instance.effectiveSpecial == null
          ? AppPalette.surface
          : Colors.transparent;

  /// Top glow for an app bar over the backdrop: from the gradient's first
  /// colour into [AppTheme.surface] (where the body gradient starts).
  static LinearGradient? appBarGradient() {
    final t = AppThemeController.instance.effectiveSpecial;
    if (t == null) return null;
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [t.background, t.surface],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppThemeController.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([c, c.powerSave]),
      builder: (context, child) {
        final AppTheme? t = c.effectiveSpecial;
        // Same widget structure for every theme, so switching themes (or
        // effects) never rebuilds the page below from scratch.
        return DecoratedBox(
          decoration: t == null
              ? BoxDecoration(color: AppPalette.surface)
              : BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: t.bodyGradient,
                  ),
                ),
          child: Stack(
            children: [
              Positioned.fill(
                child: t != null && c.effectVisible(t)
                    ? ThemeEffectLayer(
                        effect: t.effect,
                        color: t.effectAlpha > 0 ? t.effectColor : t.accent,
                      )
                    : const SizedBox.shrink(),
              ),
              child!,
            ],
          ),
        );
      },
      child: child,
    );
  }
}

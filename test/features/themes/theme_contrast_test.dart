import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:videoplayer/features/themes/app_theme.dart';
import 'package:videoplayer/features/themes/theme_strings.dart';

/// WCAG contrast of [fg] (blended over [bg] if translucent) against [bg].
double contrast(Color fg, Color bg) {
  final f = Color.alphaBlend(fg, bg).computeLuminance();
  final b = bg.computeLuminance();
  return (math.max(f, b) + 0.05) / (math.min(f, b) + 0.05);
}

void main() {
  final themes = [
    AppThemes.classic(dark: false),
    AppThemes.classic(dark: true),
    ...AppThemes.special,
  ];

  test('20 app themes: 6 Free, 9 Premium, 5 Live, unique ids', () {
    expect(themes.length, 20);
    expect(themes.where((t) => t.tab == ThemeTab.free).length, 6);
    expect(themes.where((t) => t.tab == ThemeTab.premium).length, 9);
    expect(themes.where((t) => t.tab == ThemeTab.live).length, 5);
    expect(themes.map((t) => t.id).toSet().length, 20);
    // Free tab: 2 always free + 4 by ad. Live: all by ad.
    expect(
      themes.where((t) => t.tab == ThemeTab.free && t.access == ThemeAccess.free).length,
      2,
    );
    expect(
      themes.where((t) => t.tab == ThemeTab.live).every((t) => t.access == ThemeAccess.ad),
      isTrue,
    );
  });

  for (final t in themes) {
    test('${t.name}: every colour pair passes WCAG', () {
      void check(String what, Color fg, Iterable<Color> on, double min) {
        for (final bg in on) {
          final r = contrast(fg, bg);
          expect(
            r,
            greaterThanOrEqualTo(min),
            reason: '${t.name}: $what on $bg is ${r.toStringAsFixed(2)}:1, needs $min:1',
          );
        }
      }

      // Both ends (and every stop) of the gradient, plus the solid page.
      final pages = <Color>[...t.gradient, t.surface];
      check('text', t.text, [...pages, t.card, t.raised], 4.5);
      check('textSecondary', t.textSecondary, [...pages, t.card], 4.5);
      check('body text', t.body, [...pages, t.card], 4.5);
      check('onAccent', t.onAccent, [t.accent], 4.5);
      check('onBottomBar', t.onBottomBar, [t.bottomBar], 4.5);
      check('onHomeButton', t.onHomeButton, [t.homeButton], 4.5);
      check('unselected bar item', t.onBottomBarMuted, [t.bottomBar], 3);

      // The two classic themes keep the exact pre-themes look, including the
      // user's accent preset, so only the text pairs above apply to them.
      if (t.isClassic) return;
      check('icon', t.icon, [...pages, t.card], 3);
      check('accent (icons, large text)', t.accent, [...pages, t.card], 3);
      check('home button', t.homeButton, [t.bottomBar], 3);
      check('player controls', t.playerControls, [const Color(0xFF000000)], 3);
      check('onCard', t.onCard, [t.card], 4.5);
      if (t.effectAlpha > 0) {
        // The effect's brightest area over the lightest end of the page.
        final lit = Color.alphaBlend(
          t.effectColor.withValues(alpha: t.effectAlpha),
          t.background,
        );
        check('text over effect', t.text, [lit], 4.5);
        check('textSecondary over effect', t.textSecondary, [lit], 4.5);
      }
    });
  }

  test('dark themes never have dark text, light ones never white text', () {
    for (final t in themes) {
      final l = Color.alphaBlend(t.text, t.surface).computeLuminance();
      if (t.isDark) {
        expect(l, greaterThan(0.5), reason: t.name);
      } else {
        expect(l, lessThan(0.2), reason: t.name);
      }
    }
  });

  test("today's free theme is a Premium theme and changes with the date", () {
    final a = AppThemes.dailyFree(DateTime(2026, 12, 17));
    final b = AppThemes.dailyFree(DateTime(2026, 12, 18));
    expect(a.tab, ThemeTab.premium);
    expect(b.tab, ThemeTab.premium);
    expect(a.id, isNot(b.id));
    expect(AppThemes.dailyFree(DateTime(2026, 12, 17, 23, 59)).id, a.id);
  });

  test('every Themes string has Hindi', () {
    for (final k in ThemeStrings.keys) {
      expect(ThemeStrings.hasHindi(k), isTrue, reason: k);
    }
  });
}

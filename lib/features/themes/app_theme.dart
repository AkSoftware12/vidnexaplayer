import 'package:material_ui/material_ui.dart';

import '../../DarkMode/accent_preset.dart';
import '../../Utils/app_palette.dart';

/// Which tab of the Themes screen a theme lives in.
enum ThemeTab { free, premium, live }

/// How a theme is unlocked for a free user. Premium users get everything.
enum ThemeAccess {
  /// Always free (Vidnexa Purple, Midnight Ink).
  free,

  /// One rewarded ad = 24 hours (the 4 extra Free-tab themes and all Live).
  ad,

  /// Premium only — or on the day it is "today's free theme".
  premium,
}

enum ThemeCategory { cricket, bhakti, bollywood, festival, nature, minimal, cosmic }

/// Light background animations, all drawn with a CustomPainter.
enum ThemeEffect {
  none,
  rain,
  floodlights,
  diya,
  vinyl,
  stars,
  goldDust,
  stadium,
  diwali,
  galaxy,
}

/// One app theme: every colour role the app paints with.
///
/// Colour formula: a gentle gradient of one deep colour for the page, cards
/// the same colour lifted with 6-10 % white (dark) or 75-85 % white (light),
/// and exactly one bright [accent]. Text roles are set per theme so a dark
/// theme never gets black text and a light one never gets white text; the
/// pairs are checked against WCAG in test/features/themes/theme_contrast_test.
@immutable
class AppTheme {
  const AppTheme._({
    required this.id,
    required this.name,
    required this.tab,
    required this.access,
    required this.category,
    required this.isDark,
    required this.gradient,
    required this.surface,
    required this.card,
    required this.raised,
    required this.cardBorder,
    required this.text,
    required this.body,
    required this.textSecondary,
    required this.caption,
    required this.icon,
    required this.accent,
    required this.onAccent,
    required this.divider,
    required this.bottomBar,
    required this.onBottomBar,
    required this.homeButton,
    required this.onHomeButton,
    required this.playerControls,
    this.effect = ThemeEffect.none,
    this.effectColor = const Color(0x00000000),
    this.effectAlpha = 0,
  });

  /// A new (non-classic) theme. Card, raised, border, icon and divider are
  /// derived from the base colours with the formula above.
  factory AppTheme.make({
    required String id,
    required String name,
    required ThemeTab tab,
    required ThemeAccess access,
    required ThemeCategory category,
    required bool dark,
    required List<Color> gradient,
    Color? surface,
    required Color accent,
    required Color onAccent,
    required Color text,
    required Color textSecondary,
    required Color bottomBar,
    required Color playerControls,
    Color? homeButton,
    Color? onHomeButton,
    ThemeEffect effect = ThemeEffect.none,
    Color effectColor = const Color(0x00000000),
    double effectAlpha = 0,
  }) {
    const white = Color(0xFFFFFFFF);
    final s = surface ?? Color.lerp(gradient.first, gradient.last, 0.5)!;
    final card =
        Color.alphaBlend(white.withValues(alpha: dark ? 0.08 : 0.80), s);
    final raised = dark
        ? Color.alphaBlend(white.withValues(alpha: 0.14), s)
        : Color.lerp(card, s, 0.6)!;
    final line = dark
        ? white.withValues(alpha: 0.10)
        : text.withValues(alpha: 0.10);
    return AppTheme._(
      id: id,
      name: name,
      tab: tab,
      access: access,
      category: category,
      isDark: dark,
      gradient: gradient,
      surface: s,
      card: card,
      raised: raised,
      cardBorder: line,
      text: text,
      body: Color.lerp(text, textSecondary, 0.5)!,
      textSecondary: textSecondary,
      caption: textSecondary,
      icon: Color.lerp(text, textSecondary, 0.35)!,
      accent: accent,
      onAccent: onAccent,
      divider: line,
      bottomBar: bottomBar,
      onBottomBar: white,
      homeButton: homeButton ?? accent,
      onHomeButton: onHomeButton ?? onAccent,
      playerControls: playerControls,
      effect: effect,
      effectColor: effectColor,
      effectAlpha: effectAlpha,
    );
  }

  final String id;

  /// Display name; the same in every language (as on the design canvas).
  final String name;
  final ThemeTab tab;
  final ThemeAccess access;
  final ThemeCategory category;
  final bool isDark;

  /// Page background, top to bottom (2 colours, Holi Rang 4).
  final List<Color> gradient;

  /// Solid page colour (screens that do not paint the gradient).
  final Color surface;
  final Color card;

  /// Chips / inputs sitting on a card.
  final Color raised;
  final Color cardBorder;

  /// Headings and main text.
  final Color text;

  /// Body text (between [text] and [textSecondary]).
  final Color body;

  /// "हल्का text": subtitles. Passes 4.5:1 on card and on both gradient ends.
  final Color textSecondary;

  /// Captions (AppPalette.textS). Same as [textSecondary] for new themes.
  final Color caption;
  final Color icon;
  final Color accent;
  final Color onAccent;
  final Color divider;
  final Color bottomBar;
  final Color onBottomBar;

  /// The round Home button of the bottom bar.
  final Color homeButton;
  final Color onHomeButton;

  /// Accent for the video player's controls (always over a dark video).
  final Color playerControls;
  final ThemeEffect effect;

  /// Brightest colour the effect paints over large areas, and its alpha
  /// (checked by the contrast test as an extra "lightest background").
  final Color effectColor;
  final double effectAlpha;

  Color get background => gradient.first;
  Color get backgroundEnd => gradient.last;
  Color get onCard => text;

  /// Music player accent ("music player का रंग").
  Color get musicAccent => accent;

  bool get isClassic =>
      id == AppThemes.classicLightId || id == AppThemes.classicDarkId;

  /// Unselected bottom-bar items.
  Color get onBottomBarMuted => Color.lerp(onBottomBar, bottomBar, 0.4)!;

  /// The page from the top of the screen down (Themes screen, previews).
  LinearGradient get pageGradient {
    if (gradient.length > 2) {
      return LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: gradient,
      );
    }
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [gradient.first, surface, gradient.last],
      stops: const [0, 0.35, 1],
    );
  }

  /// What AppPalette hands out while this theme is on screen.
  AppPaletteRoles get paletteRoles => AppPaletteRoles(
        surface: surface,
        surfaceEnd: backgroundEnd,
        gradient: bodyGradient,
        card: card,
        raised: raised,
        textH: text,
        textB: body,
        textS: caption,
        border: cardBorder,
        accent: accent,
        onAccent: onAccent,
        icon: icon,
        onCard: onCard,
        divider: divider,
      );

  /// The page below an app bar: starts at [surface] so it meets the app bar
  /// (which fades from [background] into [surface]) without a seam.
  List<Color> get bodyGradient =>
      gradient.length < 2 ? [surface, surface] : [surface, ...gradient.skip(1)];
}

/// The 20 app themes: 6 Free, 9 Premium, 5 Live.
class AppThemes {
  AppThemes._();

  /// Stored choice for "Light / Dark / System + accent colour" (today's look).
  static const String classicId = 'classic';
  static const String classicLightId = 'vidnexa_purple';
  static const String classicDarkId = 'midnight_ink';

  static const Color classicBar = Color(0xFF081740);

  /// Vidnexa Purple (light) / Midnight Ink (dark): exactly the colours the
  /// app had before themes (AppPalette's light / dark values), with the
  /// user's accent colour. Existing users see no change.
  static AppTheme classic({
    required bool dark,
    AccentPreset accent = AccentPreset.ultra,
  }) {
    const white = Color(0xFFFFFFFF);
    if (!dark) {
      return AppTheme._(
        id: classicLightId,
        name: 'Vidnexa Purple',
        tab: ThemeTab.free,
        access: ThemeAccess.free,
        category: ThemeCategory.minimal,
        isDark: false,
        gradient: const [Color(0xFFF0F1F6)],
        surface: const Color(0xFFF0F1F6),
        card: white,
        raised: const Color(0xFFF3F4F6),
        cardBorder: const Color(0xFFE5E7EB),
        text: const Color(0xFF111827),
        body: const Color(0xFF374151),
        textSecondary: const Color(0xFF374151),
        caption: const Color(0xFF9CA3AF),
        icon: const Color(0xFF374151),
        accent: accent.seed,
        onAccent: white,
        divider: const Color(0xFFE5E7EB),
        bottomBar: classicBar,
        onBottomBar: white,
        homeButton: accent.seed,
        onHomeButton: white,
        playerControls: accent.seed,
      );
    }
    return AppTheme._(
      id: classicDarkId,
      name: 'Midnight Ink',
      tab: ThemeTab.free,
      access: ThemeAccess.free,
      category: ThemeCategory.minimal,
      isDark: true,
      gradient: const [Color(0xFF0F172A)],
      surface: const Color(0xFF0F172A),
      card: const Color(0xFF1E293B),
      raised: const Color(0xFF283548),
      cardBorder: const Color(0x1FFFFFFF),
      text: white,
      body: const Color(0xB3FFFFFF),
      textSecondary: const Color(0xB3FFFFFF),
      caption: const Color(0x61FFFFFF),
      icon: const Color(0xB3FFFFFF),
      accent: accent.seed,
      onAccent: white,
      divider: const Color(0x1FFFFFFF),
      bottomBar: classicBar,
      onBottomBar: white,
      homeButton: accent.seed,
      onHomeButton: white,
      playerControls: accent.seed,
    );
  }

  /// The 18 new themes (everything but the two classic ones).
  static final List<AppTheme> special = [
    // ── Free tab: one ad = 24 hours ──
    AppTheme.make(
      id: 'teal_lagoon', name: 'Teal Lagoon', tab: ThemeTab.free,
      access: ThemeAccess.ad, category: ThemeCategory.nature, dark: true,
      gradient: const [Color(0xFF0F3B44), Color(0xFF071A20)],
      accent: const Color(0xFF22D3EE), onAccent: const Color(0xFF062A30),
      text: const Color(0xFFECFEFF), textSecondary: const Color(0xFF9CC7CE),
      bottomBar: const Color(0xFF06262C),
      playerControls: const Color(0xFF22D3EE),
    ),
    AppTheme.make(
      id: 'sunset_peach', name: 'Sunset Peach', tab: ThemeTab.free,
      access: ThemeAccess.ad, category: ThemeCategory.nature, dark: false,
      gradient: const [Color(0xFFFFE9DA), Color(0xFFF6C8A8)],
      accent: const Color(0xFFC2410C), onAccent: const Color(0xFFFFFFFF),
      text: const Color(0xFF2B1206), textSecondary: const Color(0xFF6B4A3A),
      bottomBar: const Color(0xFF431407),
      playerControls: const Color(0xFFFB923C),
      homeButton: const Color(0xFFFB923C),
      onHomeButton: const Color(0xFF2B1206),
    ),
    AppTheme.make(
      id: 'rose_blush', name: 'Rose Blush', tab: ThemeTab.free,
      access: ThemeAccess.ad, category: ThemeCategory.bollywood, dark: false,
      gradient: const [Color(0xFFFCE7F3), Color(0xFFF5C2DC)],
      accent: const Color(0xFFBE185D), onAccent: const Color(0xFFFFFFFF),
      text: const Color(0xFF2E0A1C), textSecondary: const Color(0xFF6E4A5A),
      bottomBar: const Color(0xFF500724),
      playerControls: const Color(0xFFF472B6),
      homeButton: const Color(0xFFF472B6),
      onHomeButton: const Color(0xFF2E0A1C),
    ),
    AppTheme.make(
      id: 'forest_mist', name: 'Forest Mist', tab: ThemeTab.free,
      access: ThemeAccess.ad, category: ThemeCategory.nature, dark: true,
      gradient: const [Color(0xFF13372A), Color(0xFF081A12)],
      accent: const Color(0xFF4ADE80), onAccent: const Color(0xFF052E16),
      text: const Color(0xFFECFDF3), textSecondary: const Color(0xFF9CC4AC),
      bottomBar: const Color(0xFF07211A),
      playerControls: const Color(0xFF4ADE80),
    ),

    // ── Premium tab ──
    AppTheme.make(
      id: 'royal_gold', name: 'Royal Gold', tab: ThemeTab.premium,
      access: ThemeAccess.premium, category: ThemeCategory.festival, dark: true,
      gradient: const [Color(0xFF4A360C), Color(0xFF0E0B06)],
      accent: const Color(0xFFF2C46B), onAccent: const Color(0xFF2A1D04),
      text: const Color(0xFFFFF3D6), textSecondary: const Color(0xFFD2BE93),
      bottomBar: const Color(0xFF1A1407),
      playerControls: const Color(0xFFF2C46B),
      effect: ThemeEffect.goldDust,
      effectColor: const Color(0xFFFFE8A3), effectAlpha: 0.08,
    ),
    AppTheme.make(
      id: 'wine_velvet', name: 'Wine Velvet', tab: ThemeTab.premium,
      access: ThemeAccess.premium, category: ThemeCategory.bollywood, dark: true,
      gradient: const [Color(0xFF4A0E25), Color(0xFF1A050D)],
      accent: const Color(0xFFFF4D8D), onAccent: const Color(0xFF2A0613),
      text: const Color(0xFFFFF0F5), textSecondary: const Color(0xFFD6A8B9),
      bottomBar: const Color(0xFF2A0814),
      playerControls: const Color(0xFFFF4D8D),
    ),
    AppTheme.make(
      id: 'stadium_night', name: 'Stadium Night', tab: ThemeTab.premium,
      access: ThemeAccess.premium, category: ThemeCategory.cricket, dark: true,
      gradient: const [Color(0xFF14532D), Color(0xFF04140A)],
      accent: const Color(0xFF4ADE80), onAccent: const Color(0xFF052E16),
      text: const Color(0xFFF0FDF4), textSecondary: const Color(0xFFB2D4BD),
      bottomBar: const Color(0xFF062012),
      playerControls: const Color(0xFF4ADE80),
      effect: ThemeEffect.stadium,
      effectColor: const Color(0xFFF0FFF4), effectAlpha: 0.06,
    ),
    AppTheme.make(
      id: 'saffron_aarti', name: 'Saffron Aarti', tab: ThemeTab.premium,
      access: ThemeAccess.premium, category: ThemeCategory.bhakti, dark: true,
      gradient: const [Color(0xFF9A3412), Color(0xFF2A0E04)],
      accent: const Color(0xFFFBBF24), onAccent: const Color(0xFF2A1702),
      text: const Color(0xFFFFF7E6), textSecondary: const Color(0xFFEAD3B5),
      bottomBar: const Color(0xFF2A0E04),
      playerControls: const Color(0xFFFBBF24),
    ),
    AppTheme.make(
      id: 'diwali_diya', name: 'Diwali Diya', tab: ThemeTab.premium,
      access: ThemeAccess.premium, category: ThemeCategory.festival, dark: true,
      gradient: const [Color(0xFF2A0A3D), Color(0xFF120418)],
      accent: const Color(0xFFF59E0B), onAccent: const Color(0xFF2A1702),
      text: const Color(0xFFFFF7ED), textSecondary: const Color(0xFFC9B2D6),
      bottomBar: const Color(0xFF180622),
      playerControls: const Color(0xFFF59E0B),
      effect: ThemeEffect.diwali,
      effectColor: const Color(0xFFFFB347), effectAlpha: 0.14,
    ),
    AppTheme.make(
      id: 'cosmic_galaxy', name: 'Cosmic Galaxy', tab: ThemeTab.premium,
      access: ThemeAccess.premium, category: ThemeCategory.cosmic, dark: true,
      gradient: const [Color(0xFF312E81), Color(0xFF05040F)],
      accent: const Color(0xFFA5B4FC), onAccent: const Color(0xFF111039),
      text: const Color(0xFFEEF2FF), textSecondary: const Color(0xFFB3BAE0),
      bottomBar: const Color(0xFF0E0C2A),
      playerControls: const Color(0xFFA5B4FC),
      effect: ThemeEffect.galaxy,
      effectColor: const Color(0xFFA5B4FC), effectAlpha: 0.08,
    ),
    AppTheme.make(
      id: 'obsidian', name: 'Obsidian', tab: ThemeTab.premium,
      access: ThemeAccess.premium, category: ThemeCategory.minimal, dark: true,
      gradient: const [Color(0xFF1C1C1F), Color(0xFF09090B)],
      accent: const Color(0xFFE4E4E7), onAccent: const Color(0xFF18181B),
      text: const Color(0xFFFAFAFA), textSecondary: const Color(0xFFA1A1AA),
      bottomBar: const Color(0xFF111113),
      playerControls: const Color(0xFFE4E4E7),
    ),
    AppTheme.make(
      id: 'holi_rang', name: 'Holi Rang', tab: ThemeTab.premium,
      access: ThemeAccess.premium, category: ThemeCategory.festival, dark: false,
      // pink → yellow → green → blue
      gradient: const [
        Color(0xFFFBCFE8),
        Color(0xFFFEF08A),
        Color(0xFFBBF7D0),
        Color(0xFFBFDBFE),
      ],
      surface: const Color(0xFFF7F0FF),
      accent: const Color(0xFF6D28D9), onAccent: const Color(0xFFFFFFFF),
      text: const Color(0xFF1F1033), textSecondary: const Color(0xFF4A3D60),
      bottomBar: const Color(0xFF2E1065),
      playerControls: const Color(0xFFC4B5FD),
      homeButton: const Color(0xFFC4B5FD),
      onHomeButton: const Color(0xFF1F1033),
    ),
    AppTheme.make(
      id: 'aurora_sky', name: 'Aurora Sky', tab: ThemeTab.premium,
      access: ThemeAccess.premium, category: ThemeCategory.nature, dark: true,
      gradient: const [Color(0xFF064E3B), Color(0xFF4C1D95)],
      accent: const Color(0xFF34D399), onAccent: const Color(0xFF04261C),
      text: const Color(0xFFECFDF5), textSecondary: const Color(0xFFA7D7C5),
      bottomBar: const Color(0xFF0B2A24),
      playerControls: const Color(0xFF34D399),
    ),

    // ── Live tab: animated background, one ad = 24 hours ──
    AppTheme.make(
      id: 'monsoon_rain', name: 'Monsoon Rain', tab: ThemeTab.live,
      access: ThemeAccess.ad, category: ThemeCategory.nature, dark: true,
      gradient: const [Color(0xFF1E293B), Color(0xFF0B1220)],
      accent: const Color(0xFF7DD3FC), onAccent: const Color(0xFF082F49),
      text: const Color(0xFFF0F9FF), textSecondary: const Color(0xFFB1C3D3),
      bottomBar: const Color(0xFF0A1322),
      playerControls: const Color(0xFF7DD3FC),
      effect: ThemeEffect.rain,
      effectColor: const Color(0xFFBAE6FD), effectAlpha: 0.14,
    ),
    AppTheme.make(
      id: 'floodlights', name: 'Floodlights', tab: ThemeTab.live,
      access: ThemeAccess.ad, category: ThemeCategory.cricket, dark: true,
      gradient: const [Color(0xFF166534), Color(0xFF03110A)],
      accent: const Color(0xFFFACC15), onAccent: const Color(0xFF2A2203),
      text: const Color(0xFFFEFCE8), textSecondary: const Color(0xFFE4E2C0),
      bottomBar: const Color(0xFF04170C),
      playerControls: const Color(0xFFFACC15),
      effect: ThemeEffect.floodlights,
      effectColor: const Color(0xFFFFF7CC), effectAlpha: 0.05,
    ),
    AppTheme.make(
      id: 'mandir_diya', name: 'Mandir Diya', tab: ThemeTab.live,
      access: ThemeAccess.ad, category: ThemeCategory.bhakti, dark: true,
      // Top darkened from #B45309: white text failed 4.5:1 on it.
      gradient: const [Color(0xFF8A3C06), Color(0xFF1C0A03)],
      accent: const Color(0xFFFDBA74), onAccent: const Color(0xFF2A1203),
      text: const Color(0xFFFFF7ED), textSecondary: const Color(0xFFEED8C0),
      bottomBar: const Color(0xFF2A1005),
      playerControls: const Color(0xFFFDBA74),
      effect: ThemeEffect.diya,
      effectColor: const Color(0xFFFFB347), effectAlpha: 0.08,
    ),
    AppTheme.make(
      id: 'neon_vinyl', name: 'Neon Vinyl', tab: ThemeTab.live,
      access: ThemeAccess.ad, category: ThemeCategory.bollywood, dark: true,
      gradient: const [Color(0xFF3B0A57), Color(0xFF07040F)],
      accent: const Color(0xFFFF2DAA), onAccent: const Color(0xFF2A0318),
      text: const Color(0xFFFDF2FF), textSecondary: const Color(0xFFC9A8D6),
      bottomBar: const Color(0xFF12061E),
      playerControls: const Color(0xFFFF2DAA),
      effect: ThemeEffect.vinyl,
      effectColor: const Color(0xFFFF2DAA), effectAlpha: 0.12,
    ),
    AppTheme.make(
      id: 'starfield', name: 'Starfield', tab: ThemeTab.live,
      access: ThemeAccess.ad, category: ThemeCategory.cosmic, dark: true,
      gradient: const [Color(0xFF0B0F2A), Color(0xFF020308)],
      accent: const Color(0xFF93C5FD), onAccent: const Color(0xFF0B1E3A),
      text: const Color(0xFFEFF6FF), textSecondary: const Color(0xFF9FB2D6),
      bottomBar: const Color(0xFF060818),
      playerControls: const Color(0xFF93C5FD),
      // Tiny twinkling dots only: no large lit area.
      effect: ThemeEffect.stars,
    ),
  ];

  /// A new theme by id; null for unknown ids and for the classic ones.
  static AppTheme? byId(String? id) {
    if (id == null) return null;
    for (final t in special) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// All 20, in screen order, classic ones drawn with [accent].
  static List<AppTheme> all(AccentPreset accent) => [
        classic(dark: false, accent: accent),
        classic(dark: true, accent: accent),
        ...special,
      ];

  static List<AppTheme> ofTab(ThemeTab tab, AccentPreset accent) =>
      all(accent).where((t) => t.tab == tab).toList();

  /// The Premium-tab theme that is free for everyone on [day] (local date).
  /// Changes by itself every day; no server.
  static AppTheme dailyFree(DateTime day) {
    final premium = special.where((t) => t.tab == ThemeTab.premium).toList();
    final days =
        DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/
            Duration.millisecondsPerDay;
    return premium[days % premium.length];
  }
}

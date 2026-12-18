import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../Billing/billing_service.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../NotifyListeners/LanguageProvider/music_strings.dart';
import '../../Utils/app_palette.dart';
import '../../ads/rewarded_unlock.dart';
import '../../features/themes/app_theme.dart';
import '../../features/themes/app_theme_controller.dart';
import '../../features/themes/theme_unlock_sheet.dart';
import '../AUDIOCONTROLLER/global_audio_controller.dart';
import '../../features/themes/theme_strings.dart';
import '../../features/themes/themes_entry.dart';
import 'player_heroes.dart';

/// Every colour a music screen paints with. The full player reads it through
/// [MusicPalette.of], so a player theme can restyle it without touching the
/// Library, which keeps the default.
@immutable
class MusicPalette {
  const MusicPalette({
    required this.dark,
    required this.background,
    required this.card,
    required this.ink,
    required this.muted,
    required this.border,
    required this.track,
    required this.softTint,
    required this.glows,
    required this.accent,
    required this.accent2,
    required this.seek,
    required this.label,
    required this.arm,
  });

  final bool dark;
  final Color background;
  final Color card;
  final Color ink;
  final Color muted;
  final Color border;
  final Color track;
  final Color softTint;

  /// Three soft glows behind the content: top-left, right, bottom-left.
  final List<Color> glows;

  /// Thumb, heart, highlighted actions, "UP NEXT".
  final Color accent;

  /// Second stop of the play button / favourite gradient.
  final Color accent2;
  final List<Color> seek;
  final List<Color> label;

  /// Tonearm.
  final Color arm;

  LinearGradient get play => LinearGradient(
    colors: [accent, accent2],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  LinearGradient get seekGradient => LinearGradient(colors: seek);

  LinearGradient get labelGradient => LinearGradient(
    colors: label,
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  List<BoxShadow> get cardShadow => [
    BoxShadow(
      color: dark
          ? Colors.black.withValues(alpha: 0.30)
          : accent2.withValues(alpha: 0.08),
      blurRadius: 18,
      offset: const Offset(0, 6),
    ),
  ];

  SystemUiOverlayStyle get overlay =>
      dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;

  /// The app's own music look, following light / dark mode — and, while one
  /// of the new app themes is on, that theme's colours.
  static MusicPalette get standard {
    final app = AppThemeController.instance.effectiveSpecial;
    if (app != null) return MusicPalette.fromAppTheme(app);
    final d = AppPalette.isDark;
    return MusicPalette(
      dark: d,
      background: AppPalette.surface,
      card: d ? const Color(0xFF1E293B) : Colors.white,
      ink: d ? Colors.white : const Color(0xFF14142B),
      muted: d ? Colors.white60 : const Color(0xFF8A8AA3),
      border: d ? Colors.white12 : const Color(0xFFE6E2F2),
      track: d ? Colors.white12 : const Color(0xFFE4E1EE),
      softTint: d ? const Color(0xFF283548) : const Color(0xFFF3EEFB),
      glows: d
          ? [
              const Color(0xFFB03AE8).withValues(alpha: 0.22),
              const Color(0xFFF0287A).withValues(alpha: 0.16),
              const Color(0xFF4F8BFF).withValues(alpha: 0.14),
            ]
          : [
              const Color(0xFFB03AE8).withValues(alpha: 0.20),
              const Color(0xFFF0287A).withValues(alpha: 0.16),
              const Color(0xFF4F8BFF).withValues(alpha: 0.16),
            ],
      accent: const Color(0xFFF0287A),
      accent2: const Color(0xFFB03AE8),
      seek: const [Color(0xFF4F8BFF), Color(0xFFB03AE8), Color(0xFFF0287A)],
      label: const [Color(0xFFF0287A), Color(0xFFB03AE8), Color(0xFF4F8BFF)],
      arm: const Color(0xFF3A2A6B),
    );
  }

  /// The music look in a new app theme's colours (Library and Candy).
  factory MusicPalette.fromAppTheme(AppTheme t) => MusicPalette(
        dark: t.isDark,
        background: t.surface,
        card: t.card,
        ink: t.text,
        muted: t.textSecondary,
        border: t.cardBorder,
        track: t.divider,
        softTint: t.raised,
        glows: [
          t.accent.withValues(alpha: 0.22),
          t.homeButton.withValues(alpha: 0.14),
          t.accent.withValues(alpha: 0.12),
        ],
        accent: t.accent,
        accent2: Color.lerp(t.accent, t.backgroundEnd, 0.35)!,
        seek: [
          Color.lerp(t.accent, t.text, 0.3)!,
          t.accent,
          Color.lerp(t.accent, t.backgroundEnd, 0.3)!,
        ],
        label: [
          t.accent,
          Color.lerp(t.accent, t.text, 0.4)!,
          Color.lerp(t.accent, t.backgroundEnd, 0.4)!,
        ],
        arm: t.textSecondary,
      );

  /// The nearest [MusicPaletteScope]'s palette, or [standard].
  static MusicPalette of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<MusicPaletteScope>()
          ?.palette ??
      standard;
}

class MusicPaletteScope extends InheritedWidget {
  const MusicPaletteScope({
    super.key,
    required this.palette,
    required super.child,
  });

  final MusicPalette palette;

  @override
  bool updateShouldNotify(MusicPaletteScope old) => old.palette != palette;
}

/// One of the full player's themes.
class PlayerTheme {
  const PlayerTheme({
    required this.id,
    required this.nameKey,
    required this.free,
    required this.build,
    required this.layout,
    this.premiumOnly = false,
    this.isNew = false,
    this.effect = ThemeEffect.none,
  });

  final String id;
  final String nameKey;
  final bool free;

  /// Only with Premium (no ad unlock).
  final bool premiumOnly;

  /// Shows a "NEW" badge (the 8 themes added with the Themes feature).
  final bool isNew;

  /// Background animation in the full player.
  final ThemeEffect effect;
  final MusicPalette Function() build;

  /// The player's look in this theme, beyond its colours.
  final PlayerLayout layout;

  /// RewardedUnlock feature key for a locked theme.
  String get unlockKey => 'music_theme_$id';
}

class PlayerThemes {
  PlayerThemes._();

  /// Owner decision. The design canvas shows Gold as Premium and Rain Window
  /// as "AD · 24 घंटे". Gold can be unlocked with an ad today and no existing
  /// free feature may become Premium, so by default Gold stays ad-unlockable
  /// and the 8 new themes are Premium (2 free + 4 by ad + 8 Premium = 14).
  /// Set to true to follow the canvas instead.
  static const bool canvasGoldPremium = false;

  static final List<PlayerTheme> all = [
    PlayerTheme(
      id: 'candy',
      layout: PlayerLayout.vinyl,
      nameKey: 'music_theme_candy',
      free: true,
      build: () => MusicPalette.standard,
    ),
    PlayerTheme(
      id: 'ocean',
      layout: PlayerLayout.cover,
      nameKey: 'music_theme_ocean',
      free: true,
      build: () => MusicPalette(
        dark: false,
        background: const Color(0xFFEFF6FB),
        card: Colors.white,
        ink: const Color(0xFF0B2540),
        muted: const Color(0xFF7890A6),
        border: const Color(0xFFDCE8F2),
        track: const Color(0xFFDDE7F0),
        softTint: const Color(0xFFE6F2FA),
        glows: [
          const Color(0xFF22D3EE).withValues(alpha: 0.22),
          const Color(0xFF3B82F6).withValues(alpha: 0.18),
          const Color(0xFF14B8A6).withValues(alpha: 0.16),
        ],
        accent: const Color(0xFF0EA5E9),
        accent2: const Color(0xFF2563EB),
        seek: const [Color(0xFF14B8A6), Color(0xFF0EA5E9), Color(0xFF2563EB)],
        label: const [Color(0xFF22D3EE), Color(0xFF3B82F6), Color(0xFF1E40AF)],
        arm: const Color(0xFF0B2540),
      ),
    ),
    PlayerTheme(
      id: 'midnight',
      layout: PlayerLayout.ring,
      nameKey: 'music_theme_midnight',
      free: false,
      build: () => MusicPalette(
        dark: true,
        background: const Color(0xFF0A0A1F),
        card: const Color(0xFF17172F),
        ink: Colors.white,
        muted: const Color(0xFF9A9AC0),
        border: const Color(0xFF2A2A4A),
        track: const Color(0xFF2A2A4A),
        softTint: const Color(0xFF22224A),
        glows: [
          const Color(0xFF7C3AED).withValues(alpha: 0.35),
          const Color(0xFFFF2E93).withValues(alpha: 0.22),
          const Color(0xFF00E5FF).withValues(alpha: 0.18),
        ],
        accent: const Color(0xFFFF2E93),
        accent2: const Color(0xFF7C3AED),
        seek: const [Color(0xFF00E5FF), Color(0xFF7C3AED), Color(0xFFFF2E93)],
        label: const [Color(0xFFFF2E93), Color(0xFF7C3AED), Color(0xFF00E5FF)],
        arm: const Color(0xFFB4B4E0),
      ),
    ),
    PlayerTheme(
      id: 'sunset',
      layout: PlayerLayout.cassette,
      nameKey: 'music_theme_sunset',
      free: false,
      build: () => MusicPalette(
        dark: false,
        background: const Color(0xFFFFF4EC),
        card: Colors.white,
        ink: const Color(0xFF3A1A10),
        muted: const Color(0xFFA9806E),
        border: const Color(0xFFF5DFD2),
        track: const Color(0xFFF3E1D6),
        softTint: const Color(0xFFFFEADB),
        glows: [
          const Color(0xFFFF8A3D).withValues(alpha: 0.26),
          const Color(0xFFEF4444).withValues(alpha: 0.18),
          const Color(0xFFFBBF24).withValues(alpha: 0.22),
        ],
        accent: const Color(0xFFF97316),
        accent2: const Color(0xFFE11D48),
        seek: const [Color(0xFFFBBF24), Color(0xFFF97316), Color(0xFFE11D48)],
        label: const [Color(0xFFFBBF24), Color(0xFFF97316), Color(0xFFE11D48)],
        arm: const Color(0xFF5A2A18),
      ),
    ),
    PlayerTheme(
      id: 'forest',
      layout: PlayerLayout.immersive,
      nameKey: 'music_theme_forest',
      free: false,
      build: () => MusicPalette(
        dark: true,
        background: const Color(0xFF0B1A14),
        card: const Color(0xFF13281F),
        ink: const Color(0xFFEFFFF6),
        muted: const Color(0xFF8DB5A2),
        border: const Color(0xFF1F3D30),
        track: const Color(0xFF1F3D30),
        softTint: const Color(0xFF1A3529),
        glows: [
          const Color(0xFF22C55E).withValues(alpha: 0.28),
          const Color(0xFF84CC16).withValues(alpha: 0.16),
          const Color(0xFF14B8A6).withValues(alpha: 0.20),
        ],
        accent: const Color(0xFF4ADE80),
        accent2: const Color(0xFF0D9488),
        seek: const [Color(0xFFA3E635), Color(0xFF4ADE80), Color(0xFF14B8A6)],
        label: const [Color(0xFFA3E635), Color(0xFF22C55E), Color(0xFF0F766E)],
        arm: const Color(0xFFB7D9C8),
      ),
    ),
    PlayerTheme(
      id: 'gold',
      layout: PlayerLayout.cd,
      nameKey: 'music_theme_gold',
      free: false,
      premiumOnly: canvasGoldPremium,
      build: () => MusicPalette(
        dark: true,
        background: const Color(0xFF0E0C08),
        card: const Color(0xFF1C1810),
        ink: const Color(0xFFFFF7E0),
        muted: const Color(0xFFB8A57A),
        border: const Color(0xFF3A3020),
        track: const Color(0xFF3A3020),
        softTint: const Color(0xFF2A2416),
        glows: [
          const Color(0xFFF5C451).withValues(alpha: 0.22),
          const Color(0xFFB8860B).withValues(alpha: 0.18),
          const Color(0xFFF5C451).withValues(alpha: 0.10),
        ],
        accent: const Color(0xFFF5C451),
        accent2: const Color(0xFFB8860B),
        seek: const [Color(0xFF8C6A1E), Color(0xFFD4A537), Color(0xFFFFE08A)],
        label: const [Color(0xFFFFE08A), Color(0xFFD4A537), Color(0xFF8C6A1E)],
        arm: const Color(0xFFE6D3A3),
      ),
    ),

    // ── 8 new themes (NEW badge) ──
    PlayerTheme(
      id: 'rain_window',
      layout: PlayerLayout.cover,
      nameKey: 'music_theme_rain_window',
      free: false,
      premiumOnly: !canvasGoldPremium,
      isNew: true,
      effect: ThemeEffect.rain,
      build: () => MusicPalette(
        dark: true,
        background: const Color(0xFF0B1220),
        card: const Color(0xFF162033),
        ink: const Color(0xFFF0F9FF),
        muted: const Color(0xFF9FB3C8),
        border: const Color(0xFF23324A),
        track: const Color(0xFF23324A),
        softTint: const Color(0xFF1C2A40),
        glows: [
          const Color(0xFF7DD3FC).withValues(alpha: 0.22),
          const Color(0xFF60A5FA).withValues(alpha: 0.16),
          const Color(0xFF94A3B8).withValues(alpha: 0.14),
        ],
        accent: const Color(0xFF7DD3FC),
        accent2: const Color(0xFF3B82F6),
        seek: const [Color(0xFF93C5FD), Color(0xFF7DD3FC), Color(0xFF38BDF8)],
        label: const [Color(0xFFBAE6FD), Color(0xFF7DD3FC), Color(0xFF3B82F6)],
        arm: const Color(0xFFCBD5E1),
      ),
    ),
    PlayerTheme(
      id: 'bhakti',
      layout: PlayerLayout.ring,
      nameKey: 'music_theme_bhakti',
      free: false,
      premiumOnly: true,
      isNew: true,
      effect: ThemeEffect.diya,
      build: () => MusicPalette(
        dark: true,
        background: const Color(0xFF1C0A03),
        card: const Color(0xFF2A1206),
        ink: const Color(0xFFFFF7ED),
        muted: const Color(0xFFE3C4A4),
        border: const Color(0xFF3D1F0C),
        track: const Color(0xFF3D1F0C),
        softTint: const Color(0xFF33170A),
        glows: [
          const Color(0xFFF97316).withValues(alpha: 0.30),
          const Color(0xFFFBBF24).withValues(alpha: 0.22),
          const Color(0xFFDC2626).withValues(alpha: 0.14),
        ],
        accent: const Color(0xFFF59E0B),
        accent2: const Color(0xFFEA580C),
        seek: const [Color(0xFFFDE68A), Color(0xFFF59E0B), Color(0xFFEA580C)],
        label: const [Color(0xFFFDE68A), Color(0xFFF59E0B), Color(0xFFB45309)],
        arm: const Color(0xFFFDE68A),
      ),
    ),
    PlayerTheme(
      id: 'neon_club',
      layout: PlayerLayout.vinyl,
      nameKey: 'music_theme_neon_club',
      free: false,
      premiumOnly: true,
      isNew: true,
      effect: ThemeEffect.vinyl,
      build: () => MusicPalette(
        dark: true,
        background: const Color(0xFF07040F),
        card: const Color(0xFF140A24),
        ink: const Color(0xFFFDF2FF),
        muted: const Color(0xFFC9A8D6),
        border: const Color(0xFF2A1640),
        track: const Color(0xFF2A1640),
        softTint: const Color(0xFF1E1033),
        glows: [
          const Color(0xFFFF2DAA).withValues(alpha: 0.30),
          const Color(0xFF8B5CF6).withValues(alpha: 0.26),
          const Color(0xFF22D3EE).withValues(alpha: 0.16),
        ],
        accent: const Color(0xFFFF2DAA),
        accent2: const Color(0xFF8B5CF6),
        seek: const [Color(0xFF22D3EE), Color(0xFF8B5CF6), Color(0xFFFF2DAA)],
        label: const [Color(0xFFFF2DAA), Color(0xFFC026D3), Color(0xFF7C3AED)],
        arm: const Color(0xFFE9D5FF),
      ),
    ),
    PlayerTheme(
      id: 'aurora',
      layout: PlayerLayout.cover,
      nameKey: 'music_theme_aurora',
      free: false,
      premiumOnly: true,
      isNew: true,
      effect: ThemeEffect.galaxy,
      build: () => MusicPalette(
        dark: true,
        background: const Color(0xFF061A22),
        card: const Color(0xFF0E2A33),
        ink: const Color(0xFFECFDF5),
        muted: const Color(0xFFA7D7C5),
        border: const Color(0xFF1A3D47),
        track: const Color(0xFF1A3D47),
        softTint: const Color(0xFF133540),
        glows: [
          const Color(0xFF34D399).withValues(alpha: 0.26),
          const Color(0xFF818CF8).withValues(alpha: 0.22),
          const Color(0xFF22D3EE).withValues(alpha: 0.16),
        ],
        accent: const Color(0xFF34D399),
        accent2: const Color(0xFF6366F1),
        seek: const [Color(0xFF6EE7B7), Color(0xFF34D399), Color(0xFF818CF8)],
        label: const [Color(0xFF6EE7B7), Color(0xFF22D3EE), Color(0xFF6366F1)],
        arm: const Color(0xFFC7F9E5),
      ),
    ),
    PlayerTheme(
      id: 'cassette',
      layout: PlayerLayout.cassette,
      nameKey: 'music_theme_cassette',
      free: false,
      premiumOnly: true,
      isNew: true,
      build: () => MusicPalette(
        dark: false,
        background: const Color(0xFFFFF4E6),
        card: Colors.white,
        ink: const Color(0xFF2B1A0E),
        muted: const Color(0xFF8A6A55),
        border: const Color(0xFFF3DCC4),
        track: const Color(0xFFF1DECB),
        softTint: const Color(0xFFFFEAD2),
        glows: [
          const Color(0xFFFB923C).withValues(alpha: 0.26),
          const Color(0xFFF59E0B).withValues(alpha: 0.18),
          const Color(0xFFEF4444).withValues(alpha: 0.14),
        ],
        accent: const Color(0xFFEA580C),
        accent2: const Color(0xFFC2410C),
        seek: const [Color(0xFFFBBF24), Color(0xFFF97316), Color(0xFFEA580C)],
        label: const [Color(0xFF1F2937), Color(0xFF374151), Color(0xFFF97316)],
        arm: const Color(0xFF4A2A14),
      ),
    ),
    PlayerTheme(
      id: 'concert',
      layout: PlayerLayout.cd,
      nameKey: 'music_theme_concert',
      free: false,
      premiumOnly: true,
      isNew: true,
      effect: ThemeEffect.floodlights,
      build: () => MusicPalette(
        dark: true,
        background: const Color(0xFF0A0605),
        card: const Color(0xFF1A100C),
        ink: const Color(0xFFFFF7ED),
        muted: const Color(0xFFD6B8A6),
        border: const Color(0xFF33201A),
        track: const Color(0xFF33201A),
        softTint: const Color(0xFF26170F),
        glows: [
          const Color(0xFFF97316).withValues(alpha: 0.32),
          const Color(0xFFEF4444).withValues(alpha: 0.22),
          const Color(0xFFFACC15).withValues(alpha: 0.16),
        ],
        accent: const Color(0xFFF97316),
        accent2: const Color(0xFFDC2626),
        seek: const [Color(0xFFFACC15), Color(0xFFF97316), Color(0xFFDC2626)],
        label: const [Color(0xFFFDE047), Color(0xFFF97316), Color(0xFFB91C1C)],
        arm: const Color(0xFFFED7AA),
      ),
    ),
    PlayerTheme(
      id: 'lofi',
      layout: PlayerLayout.vinyl,
      nameKey: 'music_theme_lofi',
      free: false,
      premiumOnly: true,
      isNew: true,
      build: () => MusicPalette(
        dark: true,
        background: const Color(0xFF1B1730),
        card: const Color(0xFF26213F),
        ink: const Color(0xFFF5F3FF),
        muted: const Color(0xFFB9B2D9),
        border: const Color(0xFF352F55),
        track: const Color(0xFF352F55),
        softTint: const Color(0xFF2E284A),
        glows: [
          const Color(0xFFC084FC).withValues(alpha: 0.24),
          const Color(0xFFF9A8D4).withValues(alpha: 0.18),
          const Color(0xFF60A5FA).withValues(alpha: 0.14),
        ],
        accent: const Color(0xFFF9A8D4),
        accent2: const Color(0xFFC084FC),
        seek: const [Color(0xFF93C5FD), Color(0xFFC084FC), Color(0xFFF9A8D4)],
        label: const [Color(0xFFF9A8D4), Color(0xFFE879F9), Color(0xFFA78BFA)],
        arm: const Color(0xFFDDD6FE),
      ),
    ),
    PlayerTheme(
      id: 'galaxy',
      layout: PlayerLayout.ring,
      nameKey: 'music_theme_galaxy',
      free: false,
      premiumOnly: true,
      isNew: true,
      effect: ThemeEffect.galaxy,
      build: () => MusicPalette(
        dark: true,
        background: const Color(0xFF05040F),
        card: const Color(0xFF121031),
        ink: const Color(0xFFEEF2FF),
        muted: const Color(0xFFA5ACD6),
        border: const Color(0xFF24215A),
        track: const Color(0xFF24215A),
        softTint: const Color(0xFF1A1844),
        glows: [
          const Color(0xFF6366F1).withValues(alpha: 0.30),
          const Color(0xFFA855F7).withValues(alpha: 0.22),
          const Color(0xFF38BDF8).withValues(alpha: 0.14),
        ],
        accent: const Color(0xFFA5B4FC),
        accent2: const Color(0xFF6366F1),
        seek: const [Color(0xFF38BDF8), Color(0xFF818CF8), Color(0xFFC084FC)],
        label: const [Color(0xFFE0E7FF), Color(0xFFA5B4FC), Color(0xFF6366F1)],
        arm: const Color(0xFFC7D2FE),
      ),
    ),
  ];

  /// Display name: the old themes' names live in MusicStrings, the new ones
  /// in ThemeStrings.
  static String nameOf(String lang, PlayerTheme t) => ThemeStrings.has(t.nameKey)
      ? ThemeStrings.t(lang, t.nameKey)
      : MusicStrings.t(lang, t.nameKey);

  static PlayerTheme byId(String? id) =>
      all.firstWhere((t) => t.id == id, orElse: () => all.first);
}

/// The player theme the user picked, remembered across launches.
class PlayerThemeStore {
  PlayerThemeStore._();
  static final PlayerThemeStore instance = PlayerThemeStore._();

  static const String _key = 'music_player_theme';

  final ValueNotifier<String> selected = ValueNotifier<String>('candy');
  Future<void>? _load;

  Future<void> ensureLoaded() => _load ??= () async {
    try {
      final prefs = await SharedPreferences.getInstance();
      selected.value = PlayerThemes.byId(prefs.getString(_key)).id;
    } catch (_) {}
  }();

  Future<void> select(String id) async {
    selected.value = id;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, id);
    } catch (_) {}
    await enforce();
  }

  Timer? _expiry;

  /// An ad unlocks a theme for [RewardedUnlock.themeWindow] (24 hours). Falls
  /// back to the first free theme once the selected one's window has ended,
  /// and arms a timer so that also happens while the player is open.
  Future<void> enforce() async {
    await ensureLoaded();
    _expiry?.cancel();
    final theme = PlayerThemes.byId(selected.value);
    if (theme.free || BillingService.instance.isPremium) return;

    final until = await RewardedUnlock.instance.unlockedUntil(theme.unlockKey);
    if (until == null) {
      await select(PlayerThemes.all.first.id);
      return;
    }
    _expiry = Timer(until.difference(DateTime.now()), enforce);
  }

  /// Free themes always; locked ones once their ad was watched, or for
  /// premium users.
  Future<bool> isAvailable(PlayerTheme theme) async {
    if (theme.free || BillingService.instance.isPremium) return true;
    if (theme.premiumOnly) return false;
    return RewardedUnlock.instance.isUnlocked(theme.unlockKey);
  }
}

/// The palette button's sheet: six themes, two free, four unlocked for 30
/// minutes by one rewarded ad each (behind the standard opt-in prompt).
///
/// The theme sheet closes before the ad prompt opens: stacked, the two sheets
/// overlapped each other.
Future<void> showPlayerThemeSheet(BuildContext context) async {
  final store = PlayerThemeStore.instance;
  final picked = await showModalBottomSheet<PlayerTheme>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _ThemeSheet(),
  );
  if (picked == null || !context.mounted) return;

  if (!await store.isAvailable(picked)) {
    if (!context.mounted) return;

    // The ad's video takes audio focus, which pauses the music; nothing
    // started it again afterwards, so the song stayed stopped.
    final player = GlobalAudioController().player;
    final wasPlaying = player.playing;

    // Same Free / Ad 24 h / Premium sheet as the app themes.
    final palette = picked.build();
    final result = await showThemeUnlockSheet(
      context,
      name: PlayerThemes.nameOf(
        context.read<LocaleProvider>().locale.languageCode,
        picked,
      ),
      swatch: [palette.background, palette.accent],
      unlockKey: picked.unlockKey,
      adAllowed: !picked.premiumOnly,
      canPreview: false,
    );
    final ok = result == ThemeUnlockResult.unlocked ||
        result == ThemeUnlockResult.premium;

    if (wasPlaying && !player.playing) GlobalAudioController().play();
    if (!ok) return;
  }
  await store.select(picked.id);
}

class _ThemeSheet extends StatefulWidget {
  const _ThemeSheet();

  @override
  State<_ThemeSheet> createState() => _ThemeSheetState();
}

class _ThemeSheetState extends State<_ThemeSheet> {
  final store = PlayerThemeStore.instance;
  Map<String, bool> _available = const {};

  /// Minutes left on each ad-unlocked theme, for its badge.
  Map<String, int> _minutesLeft = const {};

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final map = <String, bool>{};
    final left = <String, int>{};
    final premium = BillingService.instance.isPremium;
    for (final t in PlayerThemes.all) {
      map[t.id] = await store.isAvailable(t);
      if (t.free || premium) continue;
      final until = await RewardedUnlock.instance.unlockedUntil(t.unlockKey);
      if (until != null) {
        // Rounded up: "1m" until the very end rather than "0m".
        left[t.id] = (until.difference(DateTime.now()).inSeconds / 60).ceil();
      }
    }
    if (mounted) {
      setState(() {
        _available = map;
        _minutesLeft = left;
      });
    }
  }

  /// Hands the choice back to [showPlayerThemeSheet], which runs the ad for
  /// a locked theme once this sheet is gone.
  void _pick(PlayerTheme theme) => Navigator.pop(context, theme);

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final base = MusicPalette.standard;

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.all(12),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: BoxDecoration(
          color: base.card,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: base.border,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            Text(
              MusicStrings.t(lang, 'music_player_themes'),
              style: TextStyle(
                fontFamily: 'Poppins',
                color: base.ink,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              ThemeStrings.t(lang, 'tm_music_free_note'),
              style: TextStyle(
                fontFamily: 'Poppins',
                color: base.muted,
                fontSize: 11.5,
              ),
            ),
            const SizedBox(height: 14),
            // 14 themes no longer fit on one screen: the grid scrolls.
            Flexible(
              child: ValueListenableBuilder<String>(
                valueListenable: store.selected,
                builder: (context, selected, _) => GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.72,
                  children: [
                    for (final t in PlayerThemes.all)
                      _ThemeTile(
                        name: PlayerThemes.nameOf(lang, t),
                        palette: t.build(),
                        layout: t.layout,
                        selected: t.id == selected,
                        // Unknown until checked: show as free/locked by type.
                        unlocked: _available[t.id] ?? t.free,
                        minutesLeft: _minutesLeft[t.id],
                        free: t.free,
                        freeLabel: MusicStrings.t(lang, 'music_theme_free'),
                        premiumOnly: t.premiumOnly,
                        isNew: t.isNew,
                        adLabel: ThemeStrings.t(lang, 'tm_badge_ad'),
                        premiumLabel: ThemeStrings.t(lang, 'tm_badge_premium'),
                        newLabel: ThemeStrings.t(lang, 'tm_new'),
                        onTap: () => _pick(t),
                      ),
                  ],
                ),
              ),
            ),
            // The app's own theme is chosen separately, on the Themes screen.
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: () {
                Navigator.pop(context);
                openThemesPage(context);
              },
              icon: Icon(Icons.palette_outlined, size: 18, color: base.accent),
              label: Text(
                ThemeStrings.t(lang, 'tm_music_link'),
                style: TextStyle(
                  fontFamily: 'Poppins',
                  color: base.accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeTile extends StatelessWidget {
  const _ThemeTile({
    required this.name,
    required this.palette,
    required this.layout,
    required this.selected,
    required this.unlocked,
    this.minutesLeft,
    required this.free,
    required this.freeLabel,
    required this.premiumOnly,
    required this.isNew,
    required this.adLabel,
    required this.premiumLabel,
    required this.newLabel,
    required this.onTap,
  });

  final String name;
  final MusicPalette palette;
  final PlayerLayout layout;
  final bool selected;
  final bool unlocked;
  final bool premiumOnly;
  final bool isNew;
  final String adLabel;
  final String premiumLabel;
  final String newLabel;

  /// Time left on an ad unlock; null for free or locked themes.
  final int? minutesLeft;
  final bool free;
  final String freeLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final base = MusicPalette.standard;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: selected ? palette.accent : base.border,
                        width: selected ? 3 : 1,
                      ),
                    ),
                    padding: const EdgeInsets.all(2),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(15),
                      child: _ThemePreview(palette: palette, layout: layout),
                    ),
                  ),
                ),
                Positioned(top: 8, right: 8, child: _badge()),
                if (isNew)
                  Positioned(
                    top: 8,
                    left: 8,
                    child: _pill(newLabel, const Color(0xFFE11D48), Colors.white),
                  ),
                if (minutesLeft != null)
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.timer_outlined,
                            color: Colors.white,
                            size: 11,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            minutesLeft! >= 60
                                ? '${minutesLeft! ~/ 60}h'
                                : '${minutesLeft}m',
                            style: const TextStyle(
                              fontFamily: 'Poppins',
                              color: Colors.white,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Poppins',
              color: base.ink,
              fontSize: 12,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _badge() {
    if (selected) {
      return Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: palette.accent,
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.check_rounded, color: Colors.white, size: 16),
      );
    }
    if (!unlocked) {
      // "PREMIUM" or "AD · 24 घंटे", as on the design canvas.
      return premiumOnly
          ? _pill(premiumLabel, const Color(0xFFF2C46B), const Color(0xFF2A1D04))
          : _pill(adLabel, const Color(0xFF0369A1), Colors.white);
    }
    if (free) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          freeLabel,
          style: const TextStyle(
            fontFamily: 'Poppins',
            color: Color(0xFF14142B),
            fontSize: 9,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

Widget _pill(String text, Color bg, Color fg) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontFamily: 'Poppins',
          color: fg,
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );

/// A miniature of the player in [palette]: glows, record, seek bar, play.
class _ThemePreview extends StatelessWidget {
  const _ThemePreview({required this.palette, required this.layout});

  final MusicPalette palette;
  final PlayerLayout layout;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    // Colour and glow as separate layers: a BoxDecoration with a gradient
    // ignores its color, which left the dark themes previewing as light.
    return ColoredBox(
      color: p.background,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.8, -0.9),
            radius: 1.3,
            colors: [p.glows[0], p.glows[0].withValues(alpha: 0)],
          ),
        ),
        child: LayoutBuilder(
          builder: (context, c) {
            // Sized off the smaller side: the rewarded prompt shows this in a
            // wide, short box, where width-based sizes overflowed.
            final u = math.min(c.maxWidth, c.maxHeight * 0.72);
            final disc = u * 0.62;
            final column = Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  height: disc,
                  child: Center(child: _miniHero(disc)),
                ),
                SizedBox(height: c.maxHeight * 0.08),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: (c.maxWidth - u * 0.72) / 2,
                  ),
                  child: Stack(
                    children: [
                      Container(
                        height: 4,
                        decoration: BoxDecoration(
                          color: p.track,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      FractionallySizedBox(
                        widthFactor: 0.55,
                        child: Container(
                          height: 4,
                          decoration: BoxDecoration(
                            gradient: p.seekGradient,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: c.maxHeight * 0.07),
                Container(
                  width: u * 0.2,
                  height: u * 0.2,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: p.play,
                  ),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: u * 0.13,
                  ),
                ),
              ],
            );
            if (layout != PlayerLayout.immersive) return column;
            // Immersive: the cover's colours washed across the background.
            return DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    p.label.first.withValues(alpha: 0.45),
                    p.background.withValues(alpha: 0),
                  ],
                ),
              ),
              child: column,
            );
          },
        ),
      ),
    );
  }

  /// A tiny version of [layout]'s hero, [s] tall.
  Widget _miniHero(double s) {
    final p = palette;
    final shadow = [
      BoxShadow(color: p.accent.withValues(alpha: 0.35), blurRadius: 12),
    ];
    switch (layout) {
      case PlayerLayout.vinyl:
        return Container(
          width: s,
          height: s,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF141418),
            boxShadow: shadow,
          ),
          alignment: Alignment.center,
          child: Container(
            width: s * 0.4,
            height: s * 0.4,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: p.labelGradient,
            ),
          ),
        );
      case PlayerLayout.cover:
      case PlayerLayout.immersive:
        return Container(
          width: s * 0.92,
          height: s * 0.92,
          decoration: BoxDecoration(
            gradient: p.labelGradient,
            borderRadius: BorderRadius.circular(s * 0.12),
            border: layout == PlayerLayout.immersive
                ? Border.all(
                    color: Colors.white.withValues(alpha: 0.6),
                    width: 1.5,
                  )
                : null,
            boxShadow: shadow,
          ),
          child: Icon(
            Icons.music_note_rounded,
            color: Colors.white,
            size: s * 0.4,
          ),
        );
      case PlayerLayout.ring:
        return Container(
          width: s,
          height: s,
          padding: EdgeInsets.all(s * 0.1),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: p.accent, width: s * 0.05),
            boxShadow: shadow,
          ),
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: p.labelGradient,
            ),
          ),
        );
      case PlayerLayout.cassette:
        return Container(
          width: s * 1.3,
          height: s * 0.82,
          padding: EdgeInsets.all(s * 0.07),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(s * 0.08),
            border: Border.all(color: p.border, width: 1.5),
            boxShadow: shadow,
          ),
          child: Column(
            children: [
              Container(
                height: s * 0.16,
                decoration: BoxDecoration(
                  gradient: p.labelGradient,
                  borderRadius: BorderRadius.circular(s * 0.03),
                ),
              ),
              SizedBox(height: s * 0.06),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF1B1B24),
                    borderRadius: BorderRadius.circular(s * 0.2),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (var i = 0; i < 2; i++)
                        Container(
                          width: s * 0.2,
                          height: s * 0.2,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: p.accent,
                              width: s * 0.04,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      case PlayerLayout.cd:
        return Container(
          width: s,
          height: s,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: shadow,
            gradient: const SweepGradient(
              colors: [
                Color(0xFFFFC2E2),
                Color(0xFFC2ECFF),
                Color(0xFFFFF5C2),
                Color(0xFFD4C2FF),
                Color(0xFFC2FFE2),
                Color(0xFFFFC2E2),
              ],
            ),
          ),
          alignment: Alignment.center,
          child: Container(
            width: s * 0.36,
            height: s * 0.36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: p.labelGradient,
              border: Border.all(color: Colors.white, width: 2),
            ),
          ),
        );
    }
  }
}

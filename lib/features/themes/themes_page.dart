import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../Billing/billing_service.dart';
import '../../Billing/paywall_screen.dart';
import '../../DarkMode/accent_preset.dart';
import '../../DarkMode/dark_mode.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import 'app_theme.dart';
import 'app_theme_controller.dart';
import 'theme_effects.dart';
import 'theme_strings.dart';
import 'theme_unlock_sheet.dart';

/// The Themes screen (design canvas, first screen): Free / Premium / Live
/// tabs, category chips, a swipeable phone preview, colour dots and one big
/// button. The whole screen takes the colours of the theme being looked at,
/// with a 300 ms fade.
class ThemesPage extends StatefulWidget {
  const ThemesPage({super.key});

  @override
  State<ThemesPage> createState() => _ThemesPageState();
}

enum _Cta { applied, apply, ad, premium }

class _ThemesPageState extends State<ThemesPage>
    with SingleTickerProviderStateMixin {
  late ThemeTab _tab;
  ThemeCategory? _cat;
  late final PageController _pager;
  int _index = 0;
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );
  late _Pal _from;
  late _Pal _to;

  /// Time left on ad-unlocked themes.
  final Map<String, Duration> _left = {};

  AppThemeController get _c => AppThemeController.instance;

  @override
  void initState() {
    super.initState();
    final provider = context.read<ThemeProvider>();
    final start = _c.chosenSpecial ?? provider.currentAppTheme;
    _tab = start.tab;
    final list = _list(provider.accent);
    _index = math.max(0, list.indexWhere((t) => t.id == start.id));
    _pager = PageController(viewportFraction: 0.7, initialPage: _index);
    _from = _to = _Pal.of(list[_index]);
    _fade.value = 1;
    _c.addListener(_changed);
    BillingService.instance.addListener(_changed);
    unawaited(_refreshLeft());
  }

  @override
  void dispose() {
    _c.removeListener(_changed);
    BillingService.instance.removeListener(_changed);
    _pager.dispose();
    _fade.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  List<AppTheme> _list(AccentPreset accent) {
    final all = AppThemes.ofTab(_tab, accent);
    final cat = _cat;
    if (cat == null) return all;
    final some = all.where((t) => t.category == cat).toList();
    return some.isEmpty ? all : some;
  }

  /// Only categories that have a theme in this tab, so no chip leads nowhere.
  List<ThemeCategory> _cats(AccentPreset accent) {
    final all = AppThemes.ofTab(_tab, accent);
    return ThemeCategory.values
        .where((c) => all.any((t) => t.category == c))
        .toList();
  }

  Future<void> _refreshLeft() async {
    for (final t in AppThemes.special.where((t) => t.access == ThemeAccess.ad)) {
      final left = await _c.adTimeLeft(t);
      if (left == null) {
        _left.remove(t.id);
      } else {
        _left[t.id] = left;
      }
    }
    if (mounted) setState(() {});
  }

  _Pal get _pal => _Pal.lerp(_from, _to, _fade.value);

  /// Fades the whole screen to [t]'s colours.
  void _showColours(AppTheme t) {
    _from = _pal;
    _to = _Pal.of(t);
    _fade.forward(from: 0);
  }

  void _select({ThemeTab? tab, ThemeCategory? cat, bool clearCat = false, String? themeId}) {
    final accent = context.read<ThemeProvider>().accent;
    setState(() {
      if (tab != null) _tab = tab;
      if (clearCat || tab != null) _cat = null;
      if (cat != null) _cat = cat;
      final list = _list(accent);
      final i = themeId == null ? 0 : list.indexWhere((t) => t.id == themeId);
      _index = math.max(0, i);
    });
    final list = _list(accent);
    _showColours(list[_index]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pager.hasClients) _pager.jumpToPage(_index);
    });
  }

  bool _isApplied(AppTheme t, ThemeProvider p) {
    if (!t.isClassic) return _c.chosenId == t.id;
    final mode = p.chosenMode;
    if (mode == null) return false;
    final dark = mode == ThemeMode.dark ||
        (mode == ThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.dark);
    return dark == (t.id == AppThemes.classicDarkId);
  }

  _Cta _ctaFor(AppTheme t, ThemeProvider p) {
    if (_isApplied(t, p)) return _Cta.applied;
    if (t.isClassic || t.access == ThemeAccess.free) return _Cta.apply;
    if (BillingService.instance.isPremium) return _Cta.apply;
    if (t.access == ThemeAccess.premium) {
      return _c.isDailyFree(t) ? _Cta.apply : _Cta.premium;
    }
    return _left.containsKey(t.id) ? _Cta.apply : _Cta.ad;
  }

  Future<void> _onCta(AppTheme t) async {
    final p = context.read<ThemeProvider>();
    switch (_ctaFor(t, p)) {
      case _Cta.applied:
        return;
      case _Cta.apply:
        HapticFeedback.lightImpact();
        if (t.isClassic) {
          await p.setMode(
            t.id == AppThemes.classicDarkId ? ThemeMode.dark : ThemeMode.light,
          );
        } else if (await _c.canUse(t)) {
          await _c.apply(t);
        }
      case _Cta.ad:
      case _Cta.premium:
        final result = await showThemeUnlockSheet(
          context,
          name: t.name,
          swatch: t.gradient.length > 1 ? t.gradient : [t.surface, t.accent],
          unlockKey: _c.unlockKey(t),
          adAllowed: t.access == ThemeAccess.ad,
        );
        if (!mounted) return;
        switch (result) {
          case ThemeUnlockResult.unlocked:
            await _c.apply(t);
            _c.say('tm_unlocked', name: t.name);
            await _refreshLeft();
          case ThemeUnlockResult.premium:
            await _c.apply(t);
          case ThemeUnlockResult.preview:
            // Show it on the real app for 30 seconds.
            _c.startPreview(t);
            if (mounted) Navigator.of(context).maybePop();
          case ThemeUnlockResult.none:
            break;
        }
    }
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ThemeProvider>();
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String tr(String k) => ThemeStrings.t(lang, k);
    final premium = context.watch<BillingService>().isPremium;
    final list = _list(provider.accent);
    final i = _index.clamp(0, list.length - 1);
    final shown = list[i];

    return AnimatedBuilder(
      animation: _fade,
      builder: (context, _) {
        final p = _pal;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: p.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
          child: Scaffold(
            backgroundColor: p.bottom,
            body: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [p.top, p.mid, p.bottom],
                  stops: const [0, 0.35, 1],
                ),
              ),
              child: SafeArea(
                child: Column(
                  children: [
                    _topBar(p, tr, premium),
                    if (!premium) _dailyCard(p, tr),
                    _tabs(p, tr),
                    _chips(p, tr, provider.accent),
                    Expanded(child: _pages(list, i, lang)),
                    _nameRow(p, tr, shown, i, list.length, provider),
                    _dots(p, list, i),
                    _ctaButton(p, tr, shown, provider),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _topBar(_Pal p, String Function(String) tr, bool premium) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
      child: Row(
        children: [
          Material(
            color: p.card,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => Navigator.of(context).maybePop(),
              child: Padding(
                padding: const EdgeInsets.all(9),
                child: Icon(Icons.arrow_back_rounded, color: p.text, size: 20),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              tr('tm_title'),
              style: TextStyle(
                fontFamily: 'Poppins',
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: p.text,
              ),
            ),
          ),
          if (!premium)
            GestureDetector(
              onTap: () => PaywallScreen.show(context),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: p.accent.withValues(alpha: 0.7)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.workspace_premium_rounded, size: 14, color: p.accent),
                    const SizedBox(width: 4),
                    Text(
                      tr('tm_premium_pill'),
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.accent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert_rounded, color: p.text),
            onSelected: (v) {
              if (v == 'effects') _c.setEffectsOn(!_c.effectsOn);
              if (v == 'night') _nightSheet(tr);
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'effects',
                child: Text(tr(_c.effectsOn ? 'tm_menu_effects_off' : 'tm_menu_effects_on')),
              ),
              PopupMenuItem(
                value: 'night',
                child: Text(tr('tm_menu_auto_night')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// "आज की free theme" — today's Premium theme that is free for everyone.
  Widget _dailyCard(_Pal p, String Function(String) tr) {
    final daily = AppThemes.dailyFree(DateTime.now());
    return GestureDetector(
      onTap: () => _select(tab: daily.tab, themeId: daily.id),
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: p.border),
        ),
        child: Row(
          children: [
            _Dot(theme: daily, size: 32),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('tm_today_free'),
                    style: TextStyle(fontFamily: 'Poppins', fontSize: 11, color: p.sub),
                  ),
                  Text(
                    daily.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: p.text,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: p.accent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                tr('tm_today_only'),
                style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: p.onAccent,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, color: p.text, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _tabs(_Pal p, String Function(String) tr) {
    const tabs = [
      (ThemeTab.free, 'tm_tab_free'),
      (ThemeTab.premium, 'tm_tab_premium'),
      (ThemeTab.live, 'tm_tab_live'),
    ];
    return Container(
      height: 44,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          for (final (tab, key) in tabs)
            Expanded(
              child: GestureDetector(
                onTap: () {
                  if (tab != _tab) _select(tab: tab);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tab == _tab ? p.accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text(
                    tr(key),
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: tab == _tab ? p.onAccent : p.sub,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _chips(_Pal p, String Function(String) tr, AccentPreset accent) {
    Widget chip(String label, bool on, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: GestureDetector(
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? p.accent : p.card,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: on ? p.accent : p.border),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: on ? p.onAccent : p.text,
                ),
              ),
            ),
          ),
        );
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 6),
        children: [
          chip(tr('tm_cat_all'), _cat == null, () => _select(clearCat: true)),
          for (final c in _cats(accent))
            chip(tr('tm_cat_${c.name}'), _cat == c, () => _select(cat: c)),
        ],
      ),
    );
  }

  Widget _pages(List<AppTheme> list, int i, String lang) {
    return PageView.builder(
      controller: _pager,
      itemCount: list.length,
      onPageChanged: (n) {
        setState(() => _index = n);
        _showColours(list[n]);
        HapticFeedback.selectionClick();
      },
      itemBuilder: (context, n) {
        final t = list[n];
        final active = n == i;
        return AnimatedScale(
          scale: active ? 1 : 0.9,
          duration: const Duration(milliseconds: 250),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Center(
              child: _PhonePreview(
                theme: t,
                lang: lang,
                live: active && _c.effectVisible(t),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _nameRow(_Pal p, String Function(String) tr, AppTheme t, int i, int n,
      ThemeProvider provider) {
    final tabName = tr('tm_tab_${t.tab.name}').replaceAll(' ✦', '');
    final left = _left[t.id];
    String? status;
    if (_isApplied(t, provider)) {
      status = tr('tm_applied');
    } else if (t.access == ThemeAccess.premium && _c.isDailyFree(t)) {
      status = tr('tm_free_today');
    } else if (left != null && !t.isClassic) {
      status = left.inHours >= 1
          ? tr('tm_left_hours').replaceAll('{h}', '${left.inHours}')
          : tr('tm_left_minutes').replaceAll('{m}', '${math.max(1, left.inMinutes)}');
    }
    final paused = t.effect != ThemeEffect.none && _c.powerSave.value;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  t.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: p.sub.withValues(alpha: 0.6)),
                ),
                child: Text(
                  tr('tm_cat_${t.category.name}'),
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: p.sub,
                  ),
                ),
              ),
            ],
          ),
          Text(
            '$tabName · ${i + 1} / $n${status == null ? '' : '  ·  $status'}',
            style: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: p.sub,
            ),
          ),
          if (paused)
            Text(
              tr('tm_power_saver'),
              style: TextStyle(fontFamily: 'Poppins', fontSize: 11, color: p.sub),
            ),
        ],
      ),
    );
  }

  Widget _dots(_Pal p, List<AppTheme> list, int i) {
    return SizedBox(
      height: 52,
      child: Center(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              for (var n = 0; n < list.length; n++)
                GestureDetector(
                  onTap: () => _pager.animateToPage(
                    n,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                  ),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: n == i ? p.accent : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: _Dot(theme: list[n], size: 32),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ctaButton(_Pal p, String Function(String) tr, AppTheme t, ThemeProvider provider) {
    final cta = _ctaFor(t, provider);
    final (String label, IconData? icon) = switch (cta) {
      _Cta.applied => (tr('tm_applied'), null),
      _Cta.apply => (tr('tm_apply'), Icons.check_rounded),
      _Cta.ad => (tr('tm_ad_apply'), Icons.play_arrow_rounded),
      _Cta.premium => (tr('tm_premium_open'), Icons.workspace_premium_rounded),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
      child: Material(
        color: cta == _Cta.applied ? p.accent.withValues(alpha: 0.55) : p.accent,
        borderRadius: BorderRadius.circular(28),
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: () => _onCta(t),
          child: SizedBox(
            height: 54,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20, color: p.onAccent),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.onAccent,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// ⋮ → "रात में अपने आप dark": on/off and the hours.
  Future<void> _nightSheet(String Function(String) tr) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (ctx, setLocal) {
          String fmt(int m) => MaterialLocalizations.of(ctx)
              .formatTimeOfDay(TimeOfDay(hour: m ~/ 60, minute: m % 60));
          Future<void> pick(bool from) async {
            final cur = from ? _c.nightFrom : _c.nightTo;
            final picked = await showTimePicker(
              context: ctx,
              initialTime: TimeOfDay(hour: cur ~/ 60, minute: cur % 60),
            );
            if (picked == null) return;
            final m = picked.hour * 60 + picked.minute;
            await _c.setAutoNight(
              _c.autoNight,
              from: from ? m : null,
              to: from ? null : m,
            );
            setLocal(() {});
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr('tm_night_title'),
                          style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Switch(
                        value: _c.autoNight,
                        onChanged: (v) async {
                          await _c.setAutoNight(v);
                          setLocal(() {});
                        },
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      tr('tm_night_sub'),
                      style: const TextStyle(fontFamily: 'Poppins', fontSize: 12.5),
                    ),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    enabled: _c.autoNight,
                    title: Text(tr('tm_night_from')),
                    trailing: Text(fmt(_c.nightFrom)),
                    onTap: () => pick(true),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    enabled: _c.autoNight,
                    title: Text(tr('tm_night_to')),
                    trailing: Text(fmt(_c.nightTo)),
                    onTap: () => pick(false),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The colours the Themes screen itself is drawn in (lerped for the fade).
class _Pal {
  const _Pal({
    required this.top,
    required this.mid,
    required this.bottom,
    required this.card,
    required this.border,
    required this.text,
    required this.sub,
    required this.accent,
    required this.onAccent,
    required this.dark,
  });

  factory _Pal.of(AppTheme t) => _Pal(
        top: t.gradient.first,
        mid: t.gradient.length > 2 ? t.gradient[1] : t.surface,
        bottom: t.gradient.last,
        card: t.card,
        border: t.cardBorder,
        text: t.text,
        sub: t.textSecondary,
        accent: t.accent,
        onAccent: t.onAccent,
        dark: t.isDark,
      );

  static _Pal lerp(_Pal a, _Pal b, double x) {
    Color l(Color c1, Color c2) => Color.lerp(c1, c2, x)!;
    return _Pal(
      top: l(a.top, b.top),
      mid: l(a.mid, b.mid),
      bottom: l(a.bottom, b.bottom),
      card: l(a.card, b.card),
      border: l(a.border, b.border),
      text: l(a.text, b.text),
      sub: l(a.sub, b.sub),
      accent: l(a.accent, b.accent),
      onAccent: l(a.onAccent, b.onAccent),
      dark: x < 0.5 ? a.dark : b.dark,
    );
  }

  final Color top;
  final Color mid;
  final Color bottom;
  final Color card;
  final Color border;
  final Color text;
  final Color sub;
  final Color accent;
  final Color onAccent;
  final bool dark;
}

/// A round swatch of a theme: its background with a touch of its accent.
class _Dot extends StatelessWidget {
  const _Dot({required this.theme, required this.size});

  final AppTheme theme;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: t.cardBorder),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: t.gradient.length > 2
              ? t.gradient
              : [Color.lerp(t.background, t.accent, 0.35)!, t.backgroundEnd],
        ),
      ),
    );
  }
}

/// A small phone showing Vidnexa's Home and "Now Playing" in [theme].
class _PhonePreview extends StatelessWidget {
  const _PhonePreview({required this.theme, required this.lang, required this.live});

  final AppTheme theme;
  final String lang;

  /// Runs the theme's background animation inside the phone.
  final bool live;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    return AspectRatio(
      aspectRatio: 0.52,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: Color.lerp(t.text, t.surface, 0.82)!, width: 5),
          gradient: t.pageGradient,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(23),
          child: Stack(
            children: [
              Positioned.fill(
                child: live
                    ? ThemeEffectLayer(
                        effect: t.effect,
                        color: t.effectAlpha > 0 ? t.effectColor : t.accent,
                        strength: 1.5,
                      )
                    : const SizedBox.shrink(),
              ),
              Positioned.fill(
                child: MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.noScaling),
                  child: FittedBox(
                    fit: BoxFit.contain,
                    alignment: Alignment.topCenter,
                    child: SizedBox(width: 200, height: 385, child: _mock(t)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mock(AppTheme t) {
    String tr(String k) => ThemeStrings.t(lang, k);
    TextStyle st(double size, Color c, [FontWeight w = FontWeight.w600]) =>
        TextStyle(fontFamily: 'Poppins', fontSize: size, fontWeight: w, color: c, height: 1.2);

    Widget square(IconData icon, String label) => Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 2.5),
            padding: const EdgeInsets.symmetric(vertical: 7),
            decoration: BoxDecoration(
              color: t.card,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: t.cardBorder),
            ),
            child: Column(
              children: [
                Icon(icon, size: 13, color: t.accent),
                const SizedBox(height: 3),
                Text(label, maxLines: 1, style: st(5.5, t.text)),
              ],
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('09:41', style: st(7, t.text)),
              const Spacer(),
              Text('•••', style: st(7, t.text)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: t.accent,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              const SizedBox(width: 6),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('VIDNEXA', style: st(10, t.text, FontWeight.w800)),
                  Text('PLAYER', style: st(4.5, t.textSecondary)),
                ],
              ),
              const Spacer(),
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: t.card,
                  shape: BoxShape.circle,
                  border: Border.all(color: t.cardBorder),
                ),
                child: Icon(Icons.workspace_premium_rounded, size: 11, color: t.accent),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            height: 62,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: t.accent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('Vidnexa', style: st(6.5, t.onAccent, FontWeight.w500)),
                Text(tr('tm_mock_ultra'), style: st(11, t.onAccent, FontWeight.w700)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              square(Icons.play_arrow_rounded, tr('tm_mock_videos')),
              square(Icons.video_library_rounded, tr('tm_mock_series')),
              square(Icons.lock_rounded, tr('tm_mock_vault')),
              square(Icons.cleaning_services_rounded, tr('tm_mock_clean')),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: t.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: t.cardBorder),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: Color.alphaBlend(t.accent.withValues(alpha: 0.25), t.card),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Icon(Icons.music_note_rounded, size: 13, color: t.accent),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('tm_mock_now'), style: st(8, t.text, FontWeight.w700)),
                          Text(tr('tm_mock_sub'), style: st(6, t.textSecondary, FontWeight.w400)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: Stack(
                    children: [
                      Container(height: 3, color: t.divider),
                      FractionallySizedBox(
                        widthFactor: 0.45,
                        alignment: Alignment.centerLeft,
                        child: Container(height: 3, color: t.accent),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.skip_previous_rounded, size: 15, color: t.icon),
                    const SizedBox(width: 12),
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
                      child: Icon(Icons.play_arrow_rounded, size: 16, color: t.onAccent),
                    ),
                    const SizedBox(width: 12),
                    Icon(Icons.skip_next_rounded, size: 15, color: t.icon),
                  ],
                ),
              ],
            ),
          ),
          const Spacer(),
          Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: t.bottomBar,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(color: t.homeButton, shape: BoxShape.circle),
                  child: Icon(Icons.home_rounded, size: 12, color: t.onHomeButton),
                ),
                for (var k = 0; k < 3; k++)
                  Container(
                    width: 13,
                    height: 13,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: t.onBottomBarMuted, width: 1.4),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

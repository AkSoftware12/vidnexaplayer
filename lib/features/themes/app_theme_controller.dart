import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../Billing/billing_service.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../ads/rewarded_unlock.dart';
import '../../app_globals.dart';
import 'app_theme.dart';
import 'theme_strings.dart';
import 'theme_system_channel.dart';

/// Which app theme is chosen and which one is on screen right now.
///
/// [ThemeProvider] listens to this and builds MaterialApp's ThemeData from
/// [effectiveSpecial]; null there means "classic" — the existing
/// Light / Dark / System + accent colour, unchanged.
///
/// On screen = 30-second preview > night override (Midnight Ink) > choice.
class AppThemeController extends ChangeNotifier with WidgetsBindingObserver {
  AppThemeController._();
  static final AppThemeController instance = AppThemeController._();

  static const String _kTheme = 'app_theme_id';
  static const String _kEffects = 'app_theme_effects_on';
  static const String _kNight = 'app_theme_auto_night';
  static const String _kNightFrom = 'app_theme_night_from';
  static const String _kNightTo = 'app_theme_night_to';
  static const String _kWarned = 'app_theme_warned';

  static const Duration previewLength = Duration(seconds: 30);

  String _chosen = AppThemes.classicId;
  bool _effectsOn = true;
  bool _autoNight = false;
  int _nightFrom = 21 * 60;
  int _nightTo = 6 * 60;

  bool _night = false;
  Timer? _nightTimer;
  Timer? _warnTimer;
  Timer? _expiryTimer;
  Timer? _previewTimer;
  String? _previewId;
  OverlayEntry? _pill;
  bool _observing = false;
  bool _wasPremium = false;

  /// Battery saver on: theme effects pause.
  final ValueNotifier<bool> powerSave = ValueNotifier<bool>(false);

  /// Seconds left on the running preview (0 = none).
  final ValueNotifier<int> previewSeconds = ValueNotifier<int>(0);

  String get chosenId => _chosen;

  /// True when one of the 18 new themes is chosen (not Light/Dark/System).
  bool get hasSpecialChoice => AppThemes.byId(_chosen) != null;
  AppTheme? get chosenSpecial => AppThemes.byId(_chosen);
  AppTheme? get previewTheme => AppThemes.byId(_previewId);

  bool get effectsOn => _effectsOn;
  bool get autoNight => _autoNight;
  int get nightFrom => _nightFrom;
  int get nightTo => _nightTo;

  /// Night window active: Midnight Ink (classic dark) is shown.
  bool get nightActive => _autoNight && _night && _previewId == null;

  /// The new theme on screen, or null for classic.
  AppTheme? get effectiveSpecial {
    final p = previewTheme;
    if (p != null) return p;
    if (nightActive) return null;
    return chosenSpecial;
  }

  /// Effects on and battery saver off (music player themes use this too).
  bool get effectsAllowed => _effectsOn && !powerSave.value;

  /// Whether [t]'s background animation should run now.
  bool effectVisible(AppTheme? t) =>
      t != null &&
      t.effect != ThemeEffect.none &&
      _effectsOn &&
      !powerSave.value;

  // ---------------------------------------------------------------------------
  // Start-up
  // ---------------------------------------------------------------------------

  /// Reads the stored choice. Called from ThemeProvider.load().
  Future<void> load() async {
    // ThemeProvider loads before main() reads the cached entitlement; a
    // premium user's premium theme must not be dropped for that reason.
    await BillingService.instance.loadCachedEntitlement();
    try {
      final prefs = await SharedPreferences.getInstance();
      _chosen = prefs.getString(_kTheme) ?? AppThemes.classicId;
      if (AppThemes.byId(_chosen) == null) _chosen = AppThemes.classicId;
      _effectsOn = prefs.getBool(_kEffects) ?? true;
      _autoNight = prefs.getBool(_kNight) ?? false;
      _nightFrom = prefs.getInt(_kNightFrom) ?? _nightFrom;
      _nightTo = prefs.getInt(_kNightTo) ?? _nightTo;
    } catch (_) {
      // Keep classic.
    }
    _evalNight(notify: false);
    if (!_observing) {
      _observing = true;
      WidgetsBinding.instance.addObserver(this);
      _wasPremium = BillingService.instance.isPremium;
      BillingService.instance.addListener(_onBilling);
    }
    // An expired unlock must not flash on the first frame; the precise
    // (clock-proof) check is short, but never block start-up on it.
    await enforce(quiet: true).timeout(
      const Duration(milliseconds: 800),
      onTimeout: () {},
    );
    unawaited(_refreshPowerSave());
  }

  void _onBilling() {
    final premium = BillingService.instance.isPremium;
    if (premium == _wasPremium) return;
    _wasPremium = premium;
    unawaited(enforce());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(_refreshPowerSave());
    _evalNight();
    unawaited(enforce());
  }

  @override
  void didChangePlatformBrightness() {
    // Under "System" the classic theme follows the phone: let ThemeProvider
    // re-publish the colours (ThemeBridge) for the new brightness.
    notifyListeners();
  }

  Future<void> _refreshPowerSave() async {
    final on = await ThemeSystemChannel.powerSave();
    if (on != powerSave.value) {
      powerSave.value = on;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // Choosing
  // ---------------------------------------------------------------------------

  /// Puts [t] on. The caller has already checked [canUse].
  Future<void> apply(AppTheme t) async {
    stopPreview(quiet: true);
    _chosen = t.id;
    notifyListeners();
    await _save(_kTheme, _chosen);
    unawaited(enforce());
  }

  /// Back to Light / Dark / System + accent (ThemeProvider.setMode/setAccent).
  Future<void> useClassic() async {
    stopPreview(quiet: true);
    _warnTimer?.cancel();
    _expiryTimer?.cancel();
    if (_chosen == AppThemes.classicId) return;
    _chosen = AppThemes.classicId;
    notifyListeners();
    await _save(_kTheme, _chosen);
  }

  Future<void> setEffectsOn(bool on) async {
    if (_effectsOn == on) return;
    _effectsOn = on;
    notifyListeners();
    await _save(_kEffects, on);
  }

  Future<void> setAutoNight(bool on, {int? from, int? to}) async {
    _autoNight = on;
    if (from != null) _nightFrom = from;
    if (to != null) _nightTo = to;
    _evalNight(notify: false);
    notifyListeners();
    await _save(_kNight, on);
    await _save(_kNightFrom, _nightFrom);
    await _save(_kNightTo, _nightTo);
  }

  // ---------------------------------------------------------------------------
  // Access: free / ad 24 h / premium (+ today's free theme)
  // ---------------------------------------------------------------------------

  String unlockKey(AppTheme t) => 'app_theme_${t.id}';

  bool isDailyFree(AppTheme t) =>
      t.access == ThemeAccess.premium &&
      AppThemes.dailyFree(DateTime.now()).id == t.id;

  /// Can a theme be applied right now without an ad or a purchase?
  Future<bool> canUse(AppTheme t) async {
    if (t.access == ThemeAccess.free || t.isClassic) return true;
    if (BillingService.instance.isPremium) return true;
    if (t.access == ThemeAccess.premium) return isDailyFree(t);
    return RewardedUnlock.instance.isUnlocked(unlockKey(t));
  }

  /// Time left on an ad unlock; null if not unlocked.
  Future<Duration?> adTimeLeft(AppTheme t) =>
      RewardedUnlock.instance.remaining(unlockKey(t));

  /// Drops a theme whose ad window ran out (or whose day / Premium ended),
  /// back to the classic theme, and arms the "1 hour left" note and expiry.
  Future<void> enforce({bool quiet = false}) async {
    _warnTimer?.cancel();
    _expiryTimer?.cancel();
    final t = chosenSpecial;
    if (t == null || BillingService.instance.isPremium) return;

    if (t.access == ThemeAccess.premium) {
      if (!isDailyFree(t)) {
        await _revert(t, quiet: quiet);
        return;
      }
      final now = DateTime.now();
      final midnight = DateTime(now.year, now.month, now.day + 1);
      _arm(t, midnight.difference(now), 'day${midnight.millisecondsSinceEpoch}');
      return;
    }

    final left = await adTimeLeft(t);
    // The choice may have changed while the clock was read.
    if (chosenSpecial?.id != t.id) return;
    if (left == null) {
      await _revert(t, quiet: quiet);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final marker = prefs.getInt('rewarded_unlock_${unlockKey(t)}') ?? 0;
    _arm(t, left, 'ad$marker');
  }

  void _arm(AppTheme t, Duration left, String marker) {
    _expiryTimer = Timer(left + const Duration(seconds: 1), () => enforce());
    final warnIn = left - const Duration(hours: 1);
    if (warnIn > Duration.zero) {
      _warnTimer = Timer(warnIn, () => _warnOnce(t, marker));
    } else {
      unawaited(_warnOnce(t, marker));
    }
  }

  Future<void> _warnOnce(AppTheme t, String marker) async {
    final key = '${t.id}:$marker';
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_kWarned) == key) return;
      await prefs.setString(_kWarned, key);
    } catch (_) {}
    say('tm_warn_hour', name: t.name);
  }

  Future<void> _revert(AppTheme t, {required bool quiet}) async {
    _chosen = AppThemes.classicId;
    notifyListeners();
    await _save(_kTheme, _chosen);
    // Shown even at start-up (after the first frame): the user should know
    // why the colours changed.
    say('tm_expired', name: t.name);
  }

  // ---------------------------------------------------------------------------
  // 30-second preview
  // ---------------------------------------------------------------------------

  /// Shows [t] app-wide for 30 seconds, then goes back by itself.
  void startPreview(AppTheme t) {
    _previewTimer?.cancel();
    _previewId = t.id;
    previewSeconds.value = previewLength.inSeconds;
    _previewTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final left = previewSeconds.value - 1;
      if (left <= 0) {
        stopPreview();
      } else {
        previewSeconds.value = left;
      }
    });
    _showPill();
    notifyListeners();
  }

  void stopPreview({bool quiet = false}) {
    if (_previewId == null) return;
    _previewTimer?.cancel();
    _previewTimer = null;
    _previewId = null;
    previewSeconds.value = 0;
    _pill?.remove();
    _pill = null;
    notifyListeners();
    if (!quiet) say('tm_preview_over');
  }

  void _showPill() {
    if (_pill != null) return;
    final overlay = navigatorKey.currentState?.overlay;
    if (overlay == null) return;
    _pill = OverlayEntry(builder: (_) => const _PreviewPill());
    overlay.insert(_pill!);
  }

  // ---------------------------------------------------------------------------
  // Night override
  // ---------------------------------------------------------------------------

  static bool inWindow(int minute, int from, int to) {
    if (from == to) return false;
    return from < to
        ? minute >= from && minute < to
        : minute >= from || minute < to;
  }

  void _evalNight({bool notify = true}) {
    _nightTimer?.cancel();
    final now = DateTime.now();
    final was = _night;
    _night = _autoNight &&
        inWindow(now.hour * 60 + now.minute, _nightFrom, _nightTo);
    if (_autoNight) {
      // Next minute at which the window opens or closes.
      final next = <DateTime>[];
      for (final m in [_nightFrom, _nightTo]) {
        var at = DateTime(now.year, now.month, now.day, m ~/ 60, m % 60);
        if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
        next.add(at);
      }
      next.sort();
      _nightTimer = Timer(
        next.first.difference(now) + const Duration(seconds: 1),
        _evalNight,
      );
    }
    if (notify && was != _night) notifyListeners();
  }

  // ---------------------------------------------------------------------------

  /// A short message at the bottom of whatever screen is open.
  void say(String key, {String? name}) {
    void show() {
      final ctx = navigatorKey.currentContext;
      if (ctx == null) return;
      final messenger = ScaffoldMessenger.maybeOf(ctx);
      if (messenger == null) return;
      var lang = 'en';
      try {
        lang = Provider.of<LocaleProvider>(ctx, listen: false)
            .locale
            .languageCode;
      } catch (_) {}
      var text = ThemeStrings.t(lang, key);
      if (name != null) text = text.replaceAll('{name}', name);
      messenger.showSnackBar(
        SnackBar(content: Text(text), duration: const Duration(seconds: 4)),
      );
    }

    if (navigatorKey.currentContext != null) {
      show();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => show());
    }
  }

  Future<void> _save(String key, Object value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (value is String) await prefs.setString(key, value);
      if (value is bool) await prefs.setBool(key, value);
      if (value is int) await prefs.setInt(key, value);
    } catch (_) {
      // Non-fatal: the change still applies for this session.
    }
  }
}

/// "Preview · 24 s" pill over every screen while a preview runs; ✕ ends it.
class _PreviewPill extends StatelessWidget {
  const _PreviewPill();

  @override
  Widget build(BuildContext context) {
    final c = AppThemeController.instance;
    final t = c.previewTheme;
    if (t == null) return const SizedBox.shrink();
    var lang = 'en';
    try {
      lang = Provider.of<LocaleProvider>(context, listen: false)
          .locale
          .languageCode;
    } catch (_) {}
    return Positioned(
      top: MediaQuery.of(context).padding.top + 8,
      right: 12,
      child: Material(
        color: Colors.transparent,
        child: ValueListenableBuilder<int>(
          valueListenable: c.previewSeconds,
          builder: (context, s, _) => InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => c.stopPreview(),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
              decoration: BoxDecoration(
                color: t.accent,
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.visibility_rounded, size: 15, color: t.onAccent),
                  const SizedBox(width: 6),
                  Text(
                    ThemeStrings.t(lang, 'tm_preview_pill')
                        .replaceAll('{s}', '$s'),
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: t.onAccent,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.close_rounded, size: 16, color: t.onAccent),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

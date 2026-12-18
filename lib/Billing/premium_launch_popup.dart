import 'dart:async';

import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../LocalMusic/AUDIOCONTROLLER/global_audio_controller.dart';
import '../NotifyListeners/LanguageProvider/feature_strings.dart';
import '../NotifyListeners/LanguageProvider/language_provider.dart';
import '../NotifyListeners/LanguageProvider/paywall_strings.dart';
import '../ads/ads_manager.dart';
import '../features/common/nf_ui.dart';
import '../features/playback/playback_coordinator.dart';
import '../video_intent_service.dart';
import 'billing_service.dart';

/// The Premium sheet that may come up once when Home opens from the
/// launcher.
///
/// Never on: the very first launch, a launch that opened a video from
/// another app, while a video or song plays, for Premium users, or on a
/// launch that just showed an App Open ad. At most once a day; three ✕ in a
/// row and it stays away for three days. Prices come from Play — no price,
/// no sheet — and the auto-renew line under the button is required by
/// Google Play's subscription policy.
class PremiumLaunchPopup {
  PremiumLaunchPopup._();

  static const String _launchesKey = 'pp_launches';
  static const String _lastDayKey = 'pp_last_day';
  static const String _closesKey = 'pp_closes';
  static const String _snoozeKey = 'pp_snooze_until';

  static const String _privacyUrl = 'https://vidnexaplayer.com/privacy-policy.html';
  static const String _termsUrl = 'https://vidnexaplayer.com/terms-of-use.html';

  static bool _checkedThisRun = false;

  /// QA only: `--dart-define=VX_FORCE_PREMIUM_POPUP=true` skips the launch
  /// count, App Open, once-a-day and snooze rules so the sheet can be seen on
  /// a test build. A compile-time constant: false (and dead code) otherwise.
  static const bool _forceForQa = bool.fromEnvironment('VX_FORCE_PREMIUM_POPUP');

  static String _day(DateTime d) => '${d.year}-${d.month}-${d.day}';

  /// Call once from Home, after its first frame. Returns true if the sheet
  /// was shown (so other launch prompts can stand down).
  static Future<bool> maybeShow(BuildContext context) async {
    if (_checkedThisRun) return false;
    _checkedThisRun = true;

    final prefs = await SharedPreferences.getInstance();
    final launches = (prefs.getInt(_launchesKey) ?? 0) + 1;
    await prefs.setInt(_launchesKey, launches);
    if (launches <= 1 && !_forceForQa) return false; // first launch

    // The caller waits ~1 s after Home appears (the design's delay).
    if (!context.mounted) return false;

    final billing = BillingService.instance;
    if (billing.isPremium) return false;
    if (VideoIntentService.openedExternalMedia) return false;

    final appOpen = AppOpenManager.instance.lastShownAt;
    if (!_forceForQa &&
        appOpen != null &&
        DateTime.now().difference(appOpen) < const Duration(minutes: 2)) {
      return false;
    }

    if (_somethingPlaying()) return false;

    final now = DateTime.now();
    if (!_forceForQa) {
      if (prefs.getString(_lastDayKey) == _day(now)) return false;
      final snooze = prefs.getInt(_snoozeKey);
      if (snooze != null && now.millisecondsSinceEpoch < snooze) return false;
    }

    // Prices must be real Play prices.
    if (billing.yearly == null && billing.monthly == null) {
      try {
        await billing.loadProducts().timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
    if (billing.yearly == null && billing.monthly == null) return false;

    if (!context.mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false; // something is over Home
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return false;
    if (_somethingPlaying() || billing.isPremium) return false;

    await prefs.setString(_lastDayKey, _day(now));
    if (!context.mounted) return false;
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      isDismissible: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x9905030C),
      builder: (_) => const _PremiumSheet(),
    );

    if (result == 'close') {
      final closes = (prefs.getInt(_closesKey) ?? 0) + 1;
      if (closes >= 3) {
        await prefs.setInt(
            _snoozeKey, now.add(const Duration(days: 3)).millisecondsSinceEpoch);
        await prefs.setInt(_closesKey, 0);
      } else {
        await prefs.setInt(_closesKey, closes);
      }
    } else if (result == 'bought') {
      await prefs.setInt(_closesKey, 0);
    }
    return true;
  }

  static bool _somethingPlaying() {
    try {
      if (GlobalAudioController().player.playing) return true;
    } catch (_) {}
    try {
      if (PlaybackCoordinator.instance.isVideoPlayingNow) return true;
    } catch (_) {}
    return false;
  }

  static Future<void> openUrl(String url) async {
    AdsManager.skipNextAppOpen();
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
}

enum _Plan { yearly, monthly }

class _PremiumSheet extends StatefulWidget {
  const _PremiumSheet();

  @override
  State<_PremiumSheet> createState() => _PremiumSheetState();
}

class _PremiumSheetState extends State<_PremiumSheet> {
  final BillingService _billing = BillingService.instance;
  _Plan _plan = _Plan.yearly;

  @override
  void initState() {
    super.initState();
    _billing.addListener(_onBilling);
    if (_billing.yearly == null) _plan = _Plan.monthly;
  }

  @override
  void dispose() {
    _billing.removeListener(_onBilling);
    super.dispose();
  }

  void _onBilling() {
    if (!mounted) return;
    if (_billing.isPremium) {
      Navigator.of(context).pop('bought');
      return;
    }
    setState(() {});
  }

  /// [amount] in the currency format of [p] ("₹199.00" → "₹16.58").
  String? _formatLike(ProductDetails p, String amount) {
    final f = p.price.trim();
    final m = RegExp(r'[\d.,\s]*\d').firstMatch(f);
    if (m == null) return null;
    final prefix = f.substring(0, m.start).trim();
    final suffix = f.substring(m.end).trim();
    if (prefix.isNotEmpty) return '$prefix$amount';
    if (suffix.isNotEmpty) return '$amount$suffix';
    return null;
  }

  /// Google Play subscription terms for the selected plan.
  String _termsFor(String lang, ProductDetails? yearly, ProductDetails? monthly, String? yearlyWas) {
    String p(String k) => PaywallStrings.t(lang, k);
    if (_plan == _Plan.yearly && yearly != null) {
      if (yearlyWas != null) {
        return p('paywall_terms_yearly_offer')
            .replaceAll('{price}', yearly.price)
            .replaceAll('{full}', yearlyWas);
      }
      return p('paywall_terms_yearly').replaceAll('{price}', yearly.price);
    }
    if (monthly != null) return p('paywall_terms_monthly').replaceAll('{price}', monthly.price);
    return FeatureStrings.t(lang, 'pp_renew_note');
  }

  Future<void> _buy(String lang) async {
    final ok = _plan == _Plan.yearly ? await _billing.purchaseYearly() : await _billing.purchaseMonthly();
    final err = _billing.lastError;
    if (!ok && err != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => FeatureStrings.t(lang, k);
    final yearly = _billing.yearly;
    final monthly = _billing.monthly;
    final perMonth = yearly != null && yearly.rawPrice > 0
        ? _formatLike(yearly, (yearly.rawPrice / 12).toStringAsFixed(2))
        : null;
    final yearlyWas = _billing.yearlyOriginalPrice;
    final busy = _billing.isPurchaseInFlight;

    final cta = _plan == _Plan.yearly && yearly != null
        ? t('pp_cta_year').replaceAll('{price}', yearly.price)
        : monthly != null
            ? t('pp_cta_month').replaceAll('{price}', monthly.price)
            : t('pp_cta');

    Widget benefit(String key) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: NfColors.accentSoft, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(t(key), style: nfText(14))),
            ],
          ),
        );

    Widget planCard({
      required _Plan plan,
      required String title,
      String? sub,
      required String price,
      String? was,
      String? badge,
    }) {
      final sel = _plan == plan;
      return GestureDetector(
        onTap: () => setState(() => _plan = plan),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: sel ? const Color(0xFF251E40) : NfColors.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: sel ? NfColors.accentSoft : NfColors.border, width: sel ? 2 : 1),
              ),
              child: Row(
                children: [
                  Icon(sel ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                      color: sel ? NfColors.accentSoft : NfColors.muted, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: nfText(15, weight: FontWeight.w600)),
                        if (sub != null) Text(sub, style: nfText(12, color: NfColors.muted)),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (was != null)
                        Text(was,
                            style: nfText(11.5, color: NfColors.muted)
                                .copyWith(decoration: TextDecoration.lineThrough)),
                      Text(price, style: nfText(16, weight: FontWeight.w700)),
                    ],
                  ),
                ],
              ),
            ),
            if (badge != null)
              Positioned(
                top: -11,
                left: 14,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  decoration: BoxDecoration(color: const Color(0xFFF2B544), borderRadius: BorderRadius.circular(10)),
                  child: Text(badge, style: nfText(11, weight: FontWeight.w700, color: const Color(0xFF1A1206))),
                ),
              ),
          ],
        ),
      );
    }

    return SafeArea(
      top: false,
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF17112B),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: NfColors.border)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: Semantics(
                  button: true,
                  label: t('pp_close'),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.of(context).pop('close'),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFF251E40),
                        shape: BoxShape.circle,
                        border: Border.all(color: NfColors.border),
                      ),
                      child: const Icon(Icons.close_rounded, color: NfColors.text),
                    ),
                  ),
                ),
              ),
              Transform.translate(
                offset: const Offset(0, -24),
                child: Column(
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(color: NfColors.accent, borderRadius: BorderRadius.circular(20)),
                      child: const Icon(Icons.workspace_premium_rounded, color: Colors.white, size: 34),
                    ),
                    const SizedBox(height: 8),
                    Text('Vidnexa Premium', style: nfText(24, weight: FontWeight.w700)),
                    Text(t('pp_tagline'), style: nfText(14, color: NfColors.muted)),
                  ],
                ),
              ),
              benefit('pp_b_no_ads'),
              benefit('pp_b_hdr'),
              benefit('pp_b_filters'),
              const SizedBox(height: 14),
              if (yearly != null)
                planCard(
                  plan: _Plan.yearly,
                  title: t('pp_yearly'),
                  sub: perMonth == null ? null : t('pp_per_month_equal').replaceAll('{price}', perMonth),
                  price: t('pp_per_year').replaceAll('{price}', yearly.price),
                  was: yearlyWas == null ? null : t('pp_per_year').replaceAll('{price}', yearlyWas),
                  badge: t('pp_best'),
                ),
              if (yearly != null && monthly != null) const SizedBox(height: 10),
              if (monthly != null)
                planCard(
                  plan: _Plan.monthly,
                  title: t('pp_monthly'),
                  price: t('pp_per_month').replaceAll('{price}', monthly.price),
                ),
              const SizedBox(height: 14),
              NfPrimaryButton(
                label: busy ? t('pp_wait') : cta,
                height: 54,
                onTap: busy ? null : () => _buy(lang),
              ),
              const SizedBox(height: 10),
              // The selected plan's own terms, worded as on the paywall: price,
              // renewal (and the price after an introductory offer), how to cancel.
              Text(_termsFor(lang, yearly, monthly, yearlyWas),
                  textAlign: TextAlign.center, style: nfText(11, color: NfColors.muted).copyWith(height: 1.5)),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 18,
                children: [
                  _Link(t('pp_restore'), () async {
                    await _billing.restore();
                    if (!context.mounted) return;
                    if (!_billing.isPremium) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(t('pp_restore_none'))),
                      );
                    }
                  }),
                  _Link(t('pp_privacy'), () => PremiumLaunchPopup.openUrl(PremiumLaunchPopup._privacyUrl)),
                  _Link(t('pp_terms'), () => PremiumLaunchPopup.openUrl(PremiumLaunchPopup._termsUrl)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Link extends StatelessWidget {
  const _Link(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(label, style: nfText(12, color: NfColors.violetFg)),
      ),
    );
  }
}

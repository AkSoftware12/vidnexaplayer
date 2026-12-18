import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../Billing/billing_service.dart';
import '../../Billing/paywall_screen.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../Utils/app_palette.dart';
import '../../ads/ads_manager.dart';
import '../../ads/rewarded_unlock.dart';
import 'theme_strings.dart';

enum ThemeUnlockResult {
  /// The rewarded ad was watched to the end; the 24-hour window is open.
  unlocked,

  /// The user wants the 30-second preview.
  preview,

  /// The user bought Premium from the paywall.
  premium,
  none,
}

/// The sheet in front of a locked app or music theme ("Ad theme खोलना").
///
/// AdMob rules: the ad is shown only when the user taps the button, the
/// reward ("24 hours of this theme") is written on it first, the theme opens
/// only after the ad was watched to the end, and when no ad loads the user
/// is told so plainly and nothing is unlocked. Uses the app's existing
/// rewarded stack ([RewardedManager] + [RewardedUnlock]).
Future<ThemeUnlockResult> showThemeUnlockSheet(
  BuildContext context, {
  required String name,
  required List<Color> swatch,
  required String unlockKey,
  required bool adAllowed,
  bool canPreview = true,
}) async {
  if (BillingService.instance.isPremium) return ThemeUnlockResult.premium;
  final lang = context.read<LocaleProvider>().locale.languageCode;
  final messenger = ScaffoldMessenger.of(context);
  final manager = RewardedManager.instance;
  // The ad is requested only now that the user asked for the unlock.
  if (adAllowed) manager.prepare();

  final choice = await showModalBottomSheet<ThemeUnlockResult>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _UnlockSheet(
      lang: lang,
      name: name,
      swatch: swatch,
      adAllowed: adAllowed,
      canPreview: canPreview,
      availability: manager.availability,
    ),
  );

  if (choice == ThemeUnlockResult.preview) return ThemeUnlockResult.preview;
  if (choice == ThemeUnlockResult.premium) {
    if (!context.mounted) return ThemeUnlockResult.none;
    await PaywallScreen.show(context);
    return BillingService.instance.isPremium
        ? ThemeUnlockResult.premium
        : ThemeUnlockResult.none;
  }
  if (choice != ThemeUnlockResult.unlocked) return ThemeUnlockResult.none;

  // "Watch ad" was tapped (the button is enabled only with an ad loaded).
  final adShown = await manager.isReady();
  final earned = await manager.show();
  if (!earned) {
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 3),
        content: Text(ThemeStrings.t(
          lang,
          adShown ? 'tm_ad_incomplete' : 'tm_ad_unavailable',
        )),
      ),
    );
    return ThemeUnlockResult.none;
  }
  await RewardedUnlock.instance.unlock(unlockKey);
  return ThemeUnlockResult.unlocked;
}

class _UnlockSheet extends StatelessWidget {
  const _UnlockSheet({
    required this.lang,
    required this.name,
    required this.swatch,
    required this.adAllowed,
    required this.canPreview,
    required this.availability,
  });

  final String lang;
  final String name;
  final List<Color> swatch;
  final bool adAllowed;
  final bool canPreview;
  final ValueNotifier<bool?> availability;

  static const Color _adBlue = Color(0xFF0369A1);
  static const List<Color> _gold = [Color(0xFFF5C451), Color(0xFFE0A526)];
  static const Color _onGold = Color(0xFF2A1D04);

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    String tr(String k) => ThemeStrings.t(lang, k);

    Widget button({
      required String label,
      required VoidCallback? onTap,
      Color? color,
      List<Color>? gradient,
      required Color textColor,
      Widget? leading,
      bool outlined = false,
    }) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Ink(
              height: 50,
              decoration: BoxDecoration(
                color: outlined ? AppPalette.card : color,
                gradient: gradient == null ? null : LinearGradient(colors: gradient),
                borderRadius: BorderRadius.circular(14),
                border: outlined ? Border.all(color: AppPalette.border) : null,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (leading != null) ...[leading, const SizedBox(width: 8)],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: textColor,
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

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
        decoration: BoxDecoration(
          color: AppPalette.card,
          borderRadius: BorderRadius.circular(24),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: AppPalette.border,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: swatch.length > 1 ? swatch : [swatch.first, swatch.first],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppPalette.textH,
                          ),
                        ),
                        Text(
                          tr('tm_sheet_sub'),
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 12,
                            color: AppPalette.textB,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (adAllowed)
                ValueListenableBuilder<bool?>(
                  valueListenable: availability,
                  builder: (context, ready, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      button(
                        label: ready == null ? tr('tm_ad_loading') : tr('tm_sheet_ad'),
                        color: ready == true ? _adBlue : _adBlue.withValues(alpha: 0.45),
                        textColor: Colors.white,
                        leading: ready == null
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.play_arrow_rounded,
                                color: Colors.white, size: 20),
                        onTap: ready == true
                            ? () => Navigator.pop(context, ThemeUnlockResult.unlocked)
                            : null,
                      ),
                      if (ready == false)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            tr('tm_ad_unavailable'),
                            style: TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: AppPalette.textB,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              button(
                label: tr('tm_sheet_premium'),
                gradient: _gold,
                textColor: _onGold,
                leading: const Icon(Icons.workspace_premium_rounded,
                    color: _onGold, size: 18),
                onTap: () => Navigator.pop(context, ThemeUnlockResult.premium),
              ),
              if (canPreview)
                button(
                  label: tr('tm_sheet_preview'),
                  outlined: true,
                  textColor: AppPalette.textH,
                  leading: Icon(Icons.visibility_outlined,
                      color: AppPalette.icon, size: 18),
                  onTap: () => Navigator.pop(context, ThemeUnlockResult.preview),
                ),
              button(
                label: tr('tm_sheet_not_now'),
                outlined: true,
                textColor: AppPalette.textH,
                onTap: () => Navigator.pop(context, ThemeUnlockResult.none),
              ),
              const SizedBox(height: 10),
              Text(
                tr(adAllowed ? 'tm_sheet_note' : 'tm_sheet_premium_note'),
                style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 11,
                  height: 1.4,
                  color: AppPalette.textB,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

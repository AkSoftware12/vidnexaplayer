import 'package:in_app_review/in_app_review.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../NotifyListeners/LanguageProvider/language_provider.dart';
import '../NotifyListeners/LanguageProvider/misc_strings.dart';
import 'package:videoplayer/ads/ads_manager.dart';

/// Asks for a Play rating through Google's In-App Review API.
///
/// This replaced a custom star sheet that sent only 4–5 star ratings to the
/// Play Store and diverted 1–3 stars into a private box. That is review
/// gating, which Google's rating guidelines forbid. The system sheet shown
/// here asks nothing first and treats every rating the same.
///
/// Asked for every time the app opens to Home (once per session). Whether
/// it actually appears is Play's decision, not ours: the API never tells the
/// app whether the user has rated, but Play does not show the sheet again to
/// someone who already reviewed the app, and it rate-limits it for everyone
/// else. So a call here is a request, not a guarantee — there is
/// deliberately no UI of our own around it.
class RatingPopup {
  RatingPopup._();

  static const String playStoreUrl =
      'https://play.google.com/store/apps/details?id=com.vidnexa.videoplayer';

  /// Counters from the old 5-launches / 30-day gate; no longer read.
  static const List<String> _legacyKeys = [
    'rating_launch_count',
    'rating_last_shown_ms',
  ];

  static bool _requestedThisSession = false;

  /// Call when Home opens. Requests the review sheet once per app session.
  static Future<void> onAppOpen(BuildContext context) async {
    if (_requestedThisSession) return;
    _requestedThisSession = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in _legacyKeys) {
        if (prefs.containsKey(key)) await prefs.remove(key);
      }
    } catch (_) {}

    try {
      final review = InAppReview.instance;
      if (!await review.isAvailable()) return;
      // The sheet is an overlay Activity; returning from it is not a real
      // trip to the background.
      AdsManager.skipNextAppOpen();
      await review.requestReview();
    } catch (e) {
      debugPrint('In-app review request failed: $e');
    }
  }

  /// Opens the Play listing, for an explicit "Rate us" tap in settings.
  static Future<void> openStore(BuildContext context) async {
    bool opened = false;
    try {
      AdsManager.skipNextAppOpen();
      opened = await launchUrl(
        Uri.parse(playStoreUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      opened = false;
    }

    if (!opened && context.mounted) {
      final lang = context.read<LocaleProvider>().locale.languageCode;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(MiscStrings.t(lang, 'rating_playstore_open_failed')),
        ),
      );
    }
  }
}

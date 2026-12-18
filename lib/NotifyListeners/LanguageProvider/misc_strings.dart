import 'translations/vi.dart';
import 'translations/tr.dart';
import 'translations/ru.dart';
import 'translations/bn.dart';
import 'translations/ar.dart';
import 'translations/id.dart';
import 'translations/pt.dart';
import 'translations/es.dart';
/// Tiny in-code translation table for miscellaneous, scattered UI surfaces
/// (notifications screen, toolbar color picker, internet banner, rating /
/// by [AppStrings]. Kept as a fully separate namespace/class on purpose so
/// parallel work on other screens doesn't collide with the same file.
///
/// Only `en` and `hi` are actually translated; any other locale code falls
/// back to English until real translations are added for it.
class MiscStrings {
  static const Map<String, Map<String, String>> _values = {
    'en': {
      // ---- Notification screen ----
      'notification_title': 'Notifications',
      'notification_empty_title': 'No Notifications Yet',
      'notification_empty_subtitle':
          "You're all caught up! We'll notify you when there's something new",
      'go_back': 'Go Back',
      'notification_new': 'NEW',
      'notification_clear_all': 'Clear all',
      'notification_just_now': 'Just now',
      'notification_minutes_ago': '{n}m ago',
      'notification_hours_ago': '{n}h ago',

      // ---- Toolbar color picker ----
      'colorpicker_title': 'Select ToolBar Color',
      'reset': 'Reset',

      // ---- Internet status banner ----
      'internet_banner_offline': 'No internet connection',

      // ---- Rating popup ----
      'rating_playstore_open_failed': 'Could not open the Play Store',

      // ---- Ads ----
      'ads_sponsored': 'Sponsored',
      'rewarded_watch': 'Watch ad',
      'rewarded_not_now': 'Not now',
      'rewarded_unlocked': 'Unlocked for the next {minutes} minutes',
      'rewarded_theme_title': 'Unlock this player theme',
      'rewarded_theme_body': 'Watch one short video ad to use this theme for {minutes} minutes. After that the player goes back to a free theme; the free themes are always free.',
      'rewarded_incomplete': 'The ad was not finished, so nothing was unlocked.',
      'rewarded_unavailable': 'No ad available right now. Please try again in a moment.',
      'rewarded_enhance_title': 'Unlock Enhance to 4K',
      'rewarded_enhance_body':
          'Watch a short video ad and 4K enhance is unlocked for the next '
          '{minutes} minutes — enhance as many photos as you like in that '
          'time. You can close this and keep using everything else.',
      'rewarded_hdr_title': 'Unlock HDR for your videos',
      'rewarded_hdr_body': 'Richer colours, brighter dark scenes and punchier contrast — see the difference above. It enhances the picture on this screen; it does not turn the file into true HDR. Watch one short video ad to use HDR for {minutes} minutes. You can turn it off any time.',
      'rewarded_filters_title': 'Unlock saving filtered photos',
      'rewarded_filters_body':
          'Watch a short video ad and saving filtered photos is unlocked for '
          'the next {minutes} minutes — save as many as you like in that '
          'time. Trying filters stays free, and you can close this and keep '
          'using everything else.',

    },
    'es': esMisc,
    'pt': ptMisc,
    'id': idMisc,
    'ar': arMisc,
    'bn': bnMisc,
    'ru': ruMisc,
    'tr': trMisc,
    'vi': viMisc,
    'hi': {
      // ---- Notification screen ----
      'notification_title': 'सूचनाएं',
      'notification_empty_title': 'अभी कोई सूचना नहीं',
      'notification_empty_subtitle':
          'आप पूरी तरह अपडेट हैं! कुछ नया होने पर हम आपको सूचित करेंगे',
      'go_back': 'वापस जाएं',
      'notification_new': 'नया',
      'notification_clear_all': 'सभी हटाएँ',
      'notification_just_now': 'अभी',
      'notification_minutes_ago': '{n} मिनट पहले',
      'notification_hours_ago': '{n} घंटे पहले',

      // ---- Toolbar color picker ----
      'colorpicker_title': 'टूलबार का रंग चुनें',
      'reset': 'रीसेट करें',

      // ---- Internet status banner ----
      'internet_banner_offline': 'इंटरनेट कनेक्शन नहीं है',

      // ---- Rating popup ----
      'rating_playstore_open_failed': 'Play Store नहीं खोला जा सका',

      // ---- Ads ----
      'ads_sponsored': 'प्रायोजित',
      'rewarded_watch': 'विज्ञापन देखें',
      'rewarded_not_now': 'अभी नहीं',
      'rewarded_unlocked': 'अगले {minutes} मिनट के लिए अनलॉक हो गया',
      'rewarded_theme_title': 'यह प्लेयर थीम अनलॉक करें',
      'rewarded_theme_body': 'एक छोटा वीडियो विज्ञापन देखें और यह थीम {minutes} मिनट तक इस्तेमाल करें। उसके बाद प्लेयर फ़्री थीम पर लौट आएगा; फ़्री थीम हमेशा फ़्री रहेंगी।',
      'rewarded_incomplete': 'विज्ञापन पूरा नहीं हुआ, इसलिए कुछ अनलॉक नहीं हुआ।',
      'rewarded_unavailable': 'अभी कोई विज्ञापन उपलब्ध नहीं है। थोड़ी देर बाद फिर कोशिश करें।',
      'rewarded_enhance_title': '4K एन्हांस अनलॉक करें',
      'rewarded_enhance_body':
          'एक छोटा वीडियो विज्ञापन देखें और अगले {minutes} मिनट के लिए 4K '
          'एन्हांस अनलॉक हो जाएगा — उतनी देर में जितनी चाहें उतनी फ़ोटो '
          'एन्हांस करें। इसे बंद करके बाकी सब कुछ वैसे ही इस्तेमाल कर सकते हैं।',
      'rewarded_hdr_title': 'अपने वीडियो के लिए HDR अनलॉक करें',
      'rewarded_hdr_body': 'ज़्यादा गहरे रंग, अंधेरे सीन में ज़्यादा रोशनी और बेहतर कंट्रास्ट — ऊपर फ़र्क देखें। यह स्क्रीन पर तस्वीर को बेहतर बनाता है; फ़ाइल को असली HDR में नहीं बदलता। एक छोटा वीडियो विज्ञापन देखें और {minutes} मिनट तक HDR इस्तेमाल करें। इसे कभी भी बंद कर सकते हैं।',
      'rewarded_filters_title': 'फ़िल्टर वाली फ़ोटो सेव करना अनलॉक करें',
      'rewarded_filters_body':
          'एक छोटा वीडियो विज्ञापन देखें और अगले {minutes} मिनट के लिए '
          'फ़िल्टर वाली फ़ोटो सेव करना अनलॉक हो जाएगा — उतनी देर में जितनी '
          'चाहें उतनी सेव करें। फ़िल्टर आज़माना हमेशा फ़्री है, और इसे बंद '
          'करके बाकी सब कुछ वैसे ही इस्तेमाल कर सकते हैं।',

    },
  };

  static String t(String languageCode, String key) {
    return _values[languageCode]?[key] ?? _values['en']![key] ?? key;
  }
}

/// Strings for the paywall's Free vs Premium table, the yearly plan's
/// "cheapest" badge and billing periods read from Play. `en` and `hi` are
/// translated; other languages fall back to English.
///
/// The table states what the app really does today. Rows the owner has not
/// decided yet (Private Vault and Video Compressor limits, Recap designs,
/// Live Wallpaper) show the same value in both columns on purpose: nothing
/// free was made premium.
class PremiumTableStrings {
  static const Map<String, Map<String, String>> _values = {
    'en': {
      'pt_title': 'Free vs Premium',
      'pt_col_feature': 'Feature',
      'pt_col_free': 'Free',
      'pt_col_premium': 'Premium',
      'pt_ads': 'Ads',
      'pt_ads_free': 'Yes',
      'pt_ads_premium': 'No ads',
      'pt_app_themes': 'App themes',
      'pt_app_themes_free': '2 + 4 and Live (24 h with an ad)',
      'pt_app_themes_premium': 'All 15 + 5 Live, always',
      'pt_music_themes': 'Music themes',
      'pt_music_free': '{free} + {ad} (with an ad)',
      'pt_music_premium': 'All {all}',
      'pt_enhance': '4K Enhance / HDR',
      'pt_with_ad': 'Watch an ad',
      'pt_always': 'Always',
      'pt_vault': 'Private Vault',
      'pt_compressor': 'Video Compressor',
      'pt_unlimited': 'Unlimited',
      'pt_recap': 'Recap card designs',
      'pt_recap_count': '1 design',
      'pt_wallpaper': 'Live Wallpaper',
      'pt_one_video': '1 video',
      'pt_tv_themes': 'Premium themes on TV',
      'pt_no': 'No',
      'pt_yes': 'Yes',

      'pt_badge_cheapest': 'LOWEST PRICE',

      'pt_per_week': '/week',
      'pt_per_n': '/{n} {unit}',
      'pt_unit_Y': 'years',
      'pt_unit_M': 'months',
      'pt_unit_W': 'weeks',
      'pt_unit_D': 'days',
      'pt_every_week': 'every week',
      'pt_every_n': 'every {n} {unit}',
      'pt_terms_sub':
          'Your subscription renews automatically for {price} {every} until '
              'cancelled. Cancel any time in Google Play, at least 24 hours before '
              'the renewal date.',
      'pt_terms_sub_offer':
          'Introductory price {price}, then renews automatically at {full} {every} '
              'until cancelled. Cancel any time in Google Play, at least 24 hours '
              'before the renewal date.',
    },
    'hi': {
      'pt_title': 'Free और Premium का फ़र्क़',
      'pt_col_feature': 'फ़ायदा',
      'pt_col_free': 'Free',
      'pt_col_premium': 'Premium',
      'pt_ads': 'Ads',
      'pt_ads_free': 'हाँ',
      'pt_ads_premium': 'कोई ad नहीं',
      'pt_app_themes': 'App themes',
      'pt_app_themes_free': '2 + 4 और Live (ad से 24 घंटे)',
      'pt_app_themes_premium': 'सारी 15 + 5 Live, हमेशा',
      'pt_music_themes': 'Music themes',
      'pt_music_free': '{free} + {ad} (ad से)',
      'pt_music_premium': 'सारी {all}',
      'pt_enhance': '4K Enhance / HDR',
      'pt_with_ad': 'Ad देखकर',
      'pt_always': 'हमेशा',
      'pt_vault': 'Private Vault',
      'pt_compressor': 'Video Compressor',
      'pt_unlimited': 'Unlimited',
      'pt_recap': 'Recap card designs',
      'pt_recap_count': '1 design',
      'pt_wallpaper': 'Live Wallpaper',
      'pt_one_video': '1 video',
      'pt_tv_themes': 'TV पर premium themes',
      'pt_no': 'नहीं',
      'pt_yes': 'हाँ',

      'pt_badge_cheapest': 'सबसे सस्ता',

      'pt_per_week': '/हफ़्ता',
      'pt_per_n': '/{n} {unit}',
      'pt_unit_Y': 'साल',
      'pt_unit_M': 'महीने',
      'pt_unit_W': 'हफ़्ते',
      'pt_unit_D': 'दिन',
      'pt_every_week': 'हर हफ़्ते',
      'pt_every_n': 'हर {n} {unit}',
      'pt_terms_sub':
          'आपकी सदस्यता रद्द किए जाने तक {every} {price} पर स्वतः नवीनीकृत होती है। '
              'नवीनीकरण तिथि से कम से कम 24 घंटे पहले Google Play में कभी भी रद्द करें।',
      'pt_terms_sub_offer':
          'शुरुआती कीमत {price}, फिर रद्द किए जाने तक {every} {full} पर स्वतः '
              'नवीनीकृत होती है। नवीनीकरण तिथि से कम से कम 24 घंटे पहले Google Play '
              'में कभी भी रद्द करें।',
    },
  };

  static String t(String languageCode, String key) {
    return _values[languageCode]?[key] ?? _values['en']![key] ?? key;
  }

  static Iterable<String> get keys => _values['en']!.keys;
  static bool hasHindi(String key) => _values['hi']!.containsKey(key);
}

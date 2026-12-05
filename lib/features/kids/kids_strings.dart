/// Kids Mode strings. `en` and `hi` are translated; others fall back to English.
class KidsStrings {
  static const Map<String, Map<String, String>> _values = {
    'en': {
      'kd_title': 'Kids Mode',
      'kd_settings_sub': 'Safe, limited and ad-free for your child',
      'kd_folders': 'Folders your child can watch',
      'kd_folders_need': 'Pick at least one folder',
      'kd_videos_n': '{n} videos',
      'kd_daily': 'Daily time',
      'kd_min_n': '{n} min',
      'kd_hours_n': '{n} hours',
      'kd_hour_1': '1 hour',
      'kd_no_limit': 'No limit',
      'kd_pin': 'Exit PIN (4 digits)',
      'kd_pin_set': 'PIN is set · Change',
      'kd_pin_new': 'Set a PIN',
      'kd_pin_enter': 'Enter PIN',
      'kd_pin_again': 'Enter the same PIN again',
      'kd_pin_mismatch': 'PINs did not match. Try again.',
      'kd_pin_wrong': 'Wrong PIN',
      'kd_pin_need': 'Set a PIN first',
      'kd_pin_parent': 'Parents only',
      'kd_bio': 'Parents can exit with fingerprint',
      'kd_bio_reason': 'Exit Kids Mode',
      'kd_volume': 'Volume limit',
      'kd_volume_sub': 'Max {n}%',
      'kd_pinning': 'Screen pinning',
      'kd_pinning_sub':
          'Locks the phone to Vidnexa: the child cannot go to Home or other apps. To unpin, hold Back and Overview together (Android asks for your screen lock).',
      'kd_start': 'Start Kids Mode',
      'kd_left': 'Time left today: {t}',
      'kd_unlimited': 'No time limit today',
      'kd_exit': 'Exit',
      'kd_empty': 'No videos here',
      'kd_timeup_title': 'Time\'s up for today!',
      'kd_timeup_sub': 'See you tomorrow 👋',
      'kd_timeup_more': 'Parents: +{n} min',
      'kd_timeup_exit': 'Exit Kids Mode',
      'kd_icon_tip': 'Kids Mode',
      'kd_setup_first': 'Set up Kids Mode first',
      'kd_save': 'Save',
      'kd_hm': '{h} h {m} min',
    },
    'hi': {
      'kd_title': 'Kids Mode',
      'kd_settings_sub': 'बच्चे के लिए सुरक्षित, सीमित और बिना ads',
      'kd_folders': 'बच्चा कौन-से folders देख सकता है',
      'kd_folders_need': 'कम से कम 1 folder चुनें',
      'kd_videos_n': '{n} videos',
      'kd_daily': 'रोज़ का समय',
      'kd_min_n': '{n} मिनट',
      'kd_hours_n': '{n} घंटे',
      'kd_hour_1': '1 घंटा',
      'kd_no_limit': 'कोई सीमा नहीं',
      'kd_pin': 'बाहर निकलने का PIN (4 अंक)',
      'kd_pin_set': 'PIN लगा है · बदलें',
      'kd_pin_new': 'PIN बनाएँ',
      'kd_pin_enter': 'PIN डालें',
      'kd_pin_again': 'वही PIN दोबारा डालें',
      'kd_pin_mismatch': 'PIN नहीं मिला, फिर से डालें।',
      'kd_pin_wrong': 'गलत PIN',
      'kd_pin_need': 'पहले PIN बनाएँ',
      'kd_pin_parent': 'सिर्फ़ माँ-बाप के लिए',
      'kd_bio': 'माँ-बाप fingerprint से भी बाहर निकल सकें',
      'kd_bio_reason': 'Kids Mode से बाहर निकलें',
      'kd_volume': 'Volume की सीमा',
      'kd_volume_sub': 'ज़्यादा से ज़्यादा {n}%',
      'kd_pinning': 'Screen Pinning',
      'kd_pinning_sub':
          'Phone सिर्फ़ Vidnexa पर अटका रहेगा: बच्चा Home या दूसरी app पर नहीं जा सकेगा। हटाने के लिए Back और Overview साथ में दबाकर रखें (Android आपका screen lock माँगेगा)।',
      'kd_start': 'Kids Mode शुरू करें',
      'kd_left': 'आज का बचा समय: {t}',
      'kd_unlimited': 'आज कोई समय सीमा नहीं',
      'kd_exit': 'बाहर',
      'kd_empty': 'यहाँ कोई video नहीं',
      'kd_timeup_title': 'आज का समय ख़त्म!',
      'kd_timeup_sub': 'कल फिर मिलते हैं 👋',
      'kd_timeup_more': 'माँ-बाप: +{n} मिनट',
      'kd_timeup_exit': 'Kids Mode बंद करें',
      'kd_icon_tip': 'Kids Mode',
      'kd_setup_first': 'पहले Kids Mode सेट करें',
      'kd_save': 'Save करें',
      'kd_hm': '{h} घंटे {m} मिनट',
    },
  };

  static String t(String lang, String key) => _values[lang]?[key] ?? _values['en']![key] ?? key;

  static Iterable<String> get keys => _values['en']!.keys;
  static bool hasHindi(String key) => _values['hi']!.containsKey(key);

  /// "38 मिनट" / "1:05 घंटे"-style left time.
  static String left(String lang, int seconds) {
    final m = (seconds / 60).ceil();
    if (m < 60) return t(lang, 'kd_min_n').replaceAll('{n}', '$m');
    final h = m ~/ 60, r = m % 60;
    return r == 0
        ? t(lang, h == 1 ? 'kd_hour_1' : 'kd_hours_n').replaceAll('{n}', '$h')
        : t(lang, 'kd_hm').replaceAll('{h}', '$h').replaceAll('{m}', '$r');
  }
}

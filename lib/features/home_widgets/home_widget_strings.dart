/// Texts drawn inside the home-screen widgets, in the app's language.
/// `en` and `hi` are translated; other languages fall back to English.
/// (The widget names in the phone's widget list come from Android's own
/// res/values[-hi]/vxw_strings.xml, which follow the phone's language.)
class HomeWidgetStrings {
  HomeWidgetStrings._();

  static const Map<String, Map<String, String>> _values = {
    'en': {
      'music_label': 'Vidnexa Music',
      'music_idle': 'Nothing playing',
      'music_idle_sub': 'Tap to open Music',
      'play': 'Play',
      'pause': 'Pause',
      'previous': 'Previous',
      'next': 'Next',
      'continue': 'Continue',
      'open_videos': 'Open Videos',
      'no_unfinished': 'No unfinished video',
      'videos': 'Videos',
      'music': 'Music',
      'vault': 'Vault',
      'cleanup': 'Clean Up',
      'left': '{t} left',
      'hours_min': '{h} h {m} min',
      'min': '{m} min',
      'under_min': 'under 1 min',
    },
    'hi': {
      'music_label': 'Vidnexa म्यूज़िक',
      'music_idle': 'कुछ नहीं चल रहा',
      'music_idle_sub': 'Music खोलने के लिए टैप करें',
      'play': 'चलाएँ',
      'pause': 'रोकें',
      'previous': 'पिछला',
      'next': 'अगला',
      'continue': 'जारी रखें',
      'open_videos': 'Videos खोलें',
      'no_unfinished': 'कोई अधूरी video नहीं',
      'videos': 'Videos',
      'music': 'Music',
      'vault': 'Vault',
      'cleanup': 'Clean Up',
      'left': '{t} बाक़ी',
      'hours_min': '{h} घंटे {m} मिनट',
      'min': '{m} मिनट',
      'under_min': '1 मिनट से कम',
    },
  };

  /// Keys the Android side reads (see WidgetStore.texts in HomeWidgets.kt).
  static const List<String> _nativeKeys = [
    'music_label',
    'music_idle',
    'music_idle_sub',
    'play',
    'pause',
    'previous',
    'next',
    'continue',
    'open_videos',
    'no_unfinished',
    'videos',
    'music',
    'vault',
    'cleanup',
  ];

  static String t(String lang, String key) =>
      _values[lang]?[key] ?? _values['en']![key] ?? key;

  static Map<String, String> forNative(String lang) => {
        for (final k in _nativeKeys) k: t(lang, k),
      };

  /// "48 min left" / "1 h 12 min left".
  static String timeLeft(String lang, Duration left) {
    final String span;
    if (left.inMinutes < 1) {
      span = t(lang, 'under_min');
    } else if (left.inHours > 0) {
      span = t(lang, 'hours_min')
          .replaceAll('{h}', '${left.inHours}')
          .replaceAll('{m}', '${left.inMinutes.remainder(60)}');
    } else {
      span = t(lang, 'min').replaceAll('{m}', '${left.inMinutes}');
    }
    return t(lang, 'left').replaceAll('{t}', span);
  }

  /// Keys present in English, for a test that every key has a Hindi value.
  static Iterable<String> get keys => _values['en']!.keys;
  static bool hasHindi(String key) => _values['hi']!.containsKey(key);
}

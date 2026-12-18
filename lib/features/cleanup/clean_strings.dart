/// Strings for the Home "Clean Up" / "Themes" squares and the Duplicate
/// finder's select-and-remove screen. `en` and `hi` are translated; other
/// languages fall back to English (same shape as `ToolStrings`).
class CleanStrings {
  static const Map<String, Map<String, String>> _values = {
    'en': {
      // Home → Media line
      'home_tile_cleanup': 'Clean Up',
      'home_tile_themes': 'Themes',
      'home_tile_new': 'NEW',

      // Duplicate finder
      'dup_summary_sub': 'One original is kept in each set; the other copies are removed',
      'dup_rule_title': 'Which one is the original?',
      'dup_rule_oldest': 'Oldest',
      'dup_rule_quality': 'Best quality',
      'dup_rule_folder': 'A folder…',
      'dup_rule_folder_named': 'Folder: {name}',
      'dup_pick_folder': 'Keep the copy from this folder',
      'dup_root_folder': 'Main storage',
      'dup_copies_each': '{n} copies · {size} each',
      'dup_keep': 'Keep',
      'dup_original': 'Original',
      'dup_will_remove': 'Remove',
      'dup_will_stay': 'Stays',
      'dup_cant_remove': "Can't remove",
      'dup_select_all': 'Select all',
      'dup_select_none': 'Select none',
      'dup_remove_btn': 'Remove {n} copies · {size}',
      'dup_remove_btn_one': 'Remove 1 copy · {size}',
      'dup_perm_title': 'Delete for good?',
      'dup_perm_body':
          'This phone has no Recycle Bin, so {n} copies will be deleted for good. '
              'The original of every set stays.',
      'dup_cancel': 'Cancel',
      'dup_delete': 'Delete',
      'dup_done_bin':
          '{n} copies moved to Trash · {size} freed. You can restore them for 30 days.',
      'dup_done_deleted': '{n} copies deleted · {size} freed',
      'dup_none_removed': 'Nothing was removed',
      'dup_skipped': '{n} files could not be removed',
    },
    'hi': {
      'home_tile_cleanup': 'क्लीन अप',
      'home_tile_themes': 'थीम्स',
      'home_tile_new': 'नया',

      'dup_summary_sub': 'हर set में एक Original रखेंगे, बाक़ी copies हटेंगी',
      'dup_rule_title': 'Original कौन सी हो?',
      'dup_rule_oldest': 'सबसे पुरानी',
      'dup_rule_quality': 'सबसे अच्छी quality',
      'dup_rule_folder': 'ख़ास folder वाली…',
      'dup_rule_folder_named': 'Folder: {name}',
      'dup_pick_folder': 'इस folder वाली copy रखें',
      'dup_root_folder': 'मुख्य storage',
      'dup_copies_each': '{n} copies · {size} हर एक',
      'dup_keep': 'रखेंगे',
      'dup_original': 'Original',
      'dup_will_remove': 'हटेगी',
      'dup_will_stay': 'रहेगी',
      'dup_cant_remove': 'हट नहीं सकती',
      'dup_select_all': 'सब चुनें',
      'dup_select_none': 'कोई नहीं',
      'dup_remove_btn': '{n} copies हटाएँ · {size}',
      'dup_remove_btn_one': '1 copy हटाएँ · {size}',
      'dup_perm_title': 'हमेशा के लिए हटाएँ?',
      'dup_perm_body':
          'इस phone में Recycle Bin नहीं है, इसलिए {n} copies हमेशा के लिए हट जाएँगी। '
              'हर set की Original रहेगी।',
      'dup_cancel': 'रद्द करें',
      'dup_delete': 'हटाएँ',
      'dup_done_bin': '{n} copies Trash में गईं · {size} खाली। 30 दिन तक वापस ला सकते हैं।',
      'dup_done_deleted': '{n} copies हटाई गईं · {size} खाली',
      'dup_none_removed': 'कुछ नहीं हटा',
      'dup_skipped': '{n} files नहीं हट सकीं',
    },
  };

  static String t(String languageCode, String key) {
    return _values[languageCode]?[key] ?? _values['en']![key] ?? key;
  }

  /// Keys present in English, for a test that every key has a Hindi value.
  static Iterable<String> get keys => _values['en']!.keys;
  static bool hasHindi(String key) => _values['hi']!.containsKey(key);
}

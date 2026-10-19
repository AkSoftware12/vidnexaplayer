import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Video folders the user hid from the folder lists (Home and All folders),
/// by album id. Hiding is a display choice only: the files are untouched and
/// still show in All Videos, the gallery and other apps. Hidden folders are
/// listed under "Hidden folders" on the All folders screen, where they can be
/// shown again.
class HiddenFolders {
  HiddenFolders._();

  static const String _key = 'hidden_video_folders';

  /// Current hidden album ids. Lists listen to this to update at once.
  static final ValueNotifier<Set<String>> ids = ValueNotifier<Set<String>>({});

  static Future<void>? _loading;

  /// Reads the saved set. Safe to call repeatedly.
  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      ids.value = (prefs.getStringList(_key) ?? const []).toSet();
    } catch (_) {}
  }

  static bool isHidden(String id) => ids.value.contains(id);

  static Future<void> hide(String id) => _save({...ids.value, id});

  static Future<void> unhide(String id) =>
      _save({...ids.value}..remove(id));

  static Future<void> _save(Set<String> next) async {
    ids.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, next.toList());
    } catch (_) {}
  }
}

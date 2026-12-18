import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../NotifyListeners/LanguageProvider/home_strings.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../Utils/app_palette.dart';
import 'folder_style.dart';

/// Colours the user picked for video folders, by album id. A folder without
/// one keeps the colour [FolderStyle] gives it from its name.
class FolderColors {
  FolderColors._();

  static const String _key = 'video_folder_colors';

  /// Album id → ARGB. Lists listen to this to recolour at once.
  static final ValueNotifier<Map<String, int>> colors =
      ValueNotifier<Map<String, int>>({});

  static Future<void>? _loading;

  /// Reads the saved colours. Safe to call repeatedly.
  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final next = <String, int>{};
      for (final entry in prefs.getStringList(_key) ?? const <String>[]) {
        final i = entry.lastIndexOf('=');
        final argb = i < 0 ? null : int.tryParse(entry.substring(i + 1));
        if (argb != null) next[entry.substring(0, i)] = argb;
      }
      colors.value = next;
    } catch (_) {}
  }

  /// The folder's icon and colour, with the user's colour if they set one.
  static FolderStyle styleOf(AssetPathEntity album) {
    final base =
        FolderStyle.of(album.name.trim().isEmpty ? 'sd card' : album.name);
    final picked = colors.value[album.id];
    return picked == null ? base : FolderStyle(base.icon, Color(picked));
  }

  /// Sets [id]'s colour; null goes back to the default.
  static Future<void> set(String id, Color? color) async {
    final next = {...colors.value};
    if (color == null) {
      next.remove(id);
    } else {
      next[id] = color.toARGB32();
    }
    colors.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _key,
        [for (final e in next.entries) '${e.key}=${e.value}'],
      );
    } catch (_) {}
  }

  /// Bottom sheet of colour swatches for one folder, plus "Default".
  static void pick(BuildContext context, AssetPathEntity album, String name) {
    final lang = context.read<LocaleProvider>().locale.languageCode;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final current = styleOf(album);
        final filled = HomeFolderView.colorful.value;
        final custom = colors.value.containsKey(album.id);
        final base =
            FolderStyle.of(album.name.trim().isEmpty ? 'sd card' : album.name);

        Widget swatch(Color color, {bool isDefault = false}) {
          final selected = isDefault
              ? !custom
              : custom && current.color.toARGB32() == color.toARGB32();
          return GestureDetector(
            onTap: () {
              Navigator.pop(sheetContext);
              set(album.id, isDefault ? null : color);
            },
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                gradient: FolderStyle.gradient(color),
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? AppPalette.textH : Colors.transparent,
                  width: 2.5,
                ),
              ),
              child: selected
                  ? const Icon(Icons.check_rounded, color: Colors.white)
                  : isDefault
                      ? Icon(base.icon, color: Colors.white, size: 20)
                      : null,
            ),
          );
        }

        return Container(
          decoration: BoxDecoration(
            color: AppPalette.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppPalette.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      FolderIconTile(
                        style: current,
                        size: 40,
                        radius: 12,
                        filled: filled,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              HomeStrings.t(lang, 'home_menu_color'),
                              style: TextStyle(
                                fontFamily: 'Poppins',
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppPalette.textH,
                              ),
                            ),
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Poppins',
                                fontSize: 12.5,
                                color: AppPalette.textS,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: [
                      swatch(base.color, isDefault: true),
                      for (final c in FolderStyle.palette) swatch(c),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    HomeStrings.t(lang, 'home_color_hint'),
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 11.5,
                      color: AppPalette.textS,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// How folders are laid out on Home (a list, or a grid of 3 or 4 a row), and
/// whether folder lists are colourful (filled, tinted cards with coloured
/// shadows) or normal (plain cards). Both remembered.
class HomeFolderView {
  HomeFolderView._();

  static const String _columnsKey = 'home_folders_columns';
  static const String _colorfulKey = 'folders_colorful';

  /// 1 is the list; 3 and 4 are grids.
  static final ValueNotifier<int> columns = ValueNotifier<int>(1);
  static final ValueNotifier<bool> colorful = ValueNotifier<bool>(true);

  static Future<void>? _loading;

  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_columnsKey) ?? 1;
      columns.value = const [1, 3, 4].contains(saved) ? saved : 1;
      colorful.value = prefs.getBool(_colorfulKey) ?? true;
    } catch (_) {}
  }

  static Future<void> setColumns(int value) async {
    columns.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_columnsKey, value);
    } catch (_) {}
  }

  static Future<void> setColorful(bool value) async {
    colorful.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_colorfulKey, value);
    } catch (_) {}
  }
}

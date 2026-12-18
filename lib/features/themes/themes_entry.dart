import 'package:material_ui/material_ui.dart';

import 'themes_new_badge.dart';
import 'themes_page.dart';

/// Opens the Themes screen. Every entry point (Home "Themes" square, side menu,
/// Profile → Look & feel, music player link) calls this one function.
Future<void> openThemesPage(BuildContext context) {
  ThemesNew.markVisited();
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'ThemesScreen'),
      builder: (_) => const ThemesPage(),
    ),
  );
}

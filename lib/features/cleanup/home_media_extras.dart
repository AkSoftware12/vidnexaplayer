import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../Utils/app_palette.dart';
import '../common/nf_ui.dart' show nfBytes;
import 'clean_strings.dart';
import 'smart_cleanup_page.dart';
import 'smart_cleanup_service.dart';

// Pieces for the two squares in Home's Media line: "Clean Up" (the old Smart
// Cleanup card's new home) and "Themes". The squares themselves are the
// Media line's own tiles; only their corner badges and the Clean Up tap live
// here.

/// Opens the existing Smart Cleanup screen, unchanged.
void openSmartCleanup(BuildContext context) {
  Navigator.push(
    context,
    MaterialPageRoute(
      settings: const RouteSettings(name: 'SmartCleanupScreen'),
      builder: (_) => const SmartCleanupPage(),
    ),
  );
}

/// Small pill in a square's top-right corner.
class HomeTileBadge extends StatelessWidget {
  const HomeTileBadge({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        maxLines: 1,
        // A corner badge must never grow over the icon at large text sizes.
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontFamily: 'Poppins',
          fontSize: 8.5,
          height: 1.2,
          fontWeight: FontWeight.w700,
          color: foreground,
        ),
      ),
    );
  }
}

/// "7.7 GB": what Smart Cleanup says can be freed. Nothing below
/// [minBytes] (the square itself always stays).
class CleanUpSizeBadge extends StatefulWidget {
  const CleanUpSizeBadge({super.key});

  static const int minBytes = 500 * 1024 * 1024;

  @override
  State<CleanUpSizeBadge> createState() => _CleanUpSizeBadgeState();
}

class _CleanUpSizeBadgeState extends State<CleanUpSizeBadge> {
  @override
  void initState() {
    super.initState();
    // The scan the Home card used to start: after Home's first frames, and
    // cached for an hour by the service, so re-showing the tile costs nothing.
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) SmartCleanupService.instance.scan();
    });
  }

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    return ValueListenableBuilder<CleanupResult?>(
      valueListenable: SmartCleanupService.instance.result,
      builder: (context, r, _) {
        if (r == null || r.totalBytes < CleanUpSizeBadge.minBytes) {
          return const SizedBox.shrink();
        }
        return HomeTileBadge(
          label: nfBytes(r.totalBytes),
          background: AppPalette.accent,
          foreground: AppPalette.onAccent,
        );
      },
    );
  }
}

/// The Themes square's "NEW" marker: 14 days from the first time the square
/// was shown.
class ThemesTileNew {
  ThemesTileNew._();

  static const String _key = 'home_themes_tile_new_since';
  static const int _days = 14;

  /// Starts hidden, so a user past the 14 days never sees it flash on.
  static final ValueNotifier<bool> _show = ValueNotifier<bool>(false);
  static bool _loaded = false;

  static ValueNotifier<bool> get show {
    ensureLoaded();
    return _show;
  }

  /// Reads (and on first use stores) the first-seen date once per app run.
  static void ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    SharedPreferences.getInstance().then((p) {
      var since = p.getInt(_key);
      if (since == null) {
        since = DateTime.now().millisecondsSinceEpoch;
        p.setInt(_key, since);
      }
      _show.value =
          isNewAt(DateTime.fromMillisecondsSinceEpoch(since), DateTime.now());
    }).catchError((_) {});
  }

  @visibleForTesting
  static bool isNewAt(DateTime since, DateTime now) =>
      now.difference(since) < const Duration(days: _days);
}

class ThemesNewBadge extends StatelessWidget {
  const ThemesNewBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    return ValueListenableBuilder<bool>(
      valueListenable: ThemesTileNew.show,
      builder: (context, show, _) {
        if (!show) return const SizedBox.shrink();
        // Red "new" marker, as on the app's other NEW pills.
        return HomeTileBadge(
          label: CleanStrings.t(lang, 'home_tile_new'),
          background: const Color(0xFFDC2626),
          foreground: const Color(0xFFFFFFFF),
        );
      },
    );
  }
}

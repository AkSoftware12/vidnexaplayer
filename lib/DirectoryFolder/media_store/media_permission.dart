import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../../NotifyListeners/LanguageProvider/home_strings.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../Utils/app_palette.dart';
import 'package:videoplayer/ads/ads_manager.dart';

/// Media read access for the File Manager screens.
///
/// MediaStore returns nothing for other apps' media without it, so every
/// screen that reads the index asks up front instead of showing a convincing
/// empty state. Granted if any of photos / videos / audio is (a user may
/// allow only some, and partial access still shows those files).
Future<bool> ensureMediaPermission() async {
  final wanted = <Permission>[
    Permission.photos,
    Permission.videos,
    Permission.audio,
  ];

  for (final p in wanted) {
    if (await p.isGranted) return true;
  }

  final results = await wanted.request();
  return results.values.any((s) => s.isGranted || s.isLimited);
}

/// "Allow access" message with a button to the app's system settings.
/// [onRetry] runs when the user comes back from there.
class MediaPermissionNotice extends StatelessWidget {
  const MediaPermissionNotice({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final lang = context.read<LocaleProvider>().locale.languageCode;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline_rounded, size: 44, color: AppPalette.textS),
            const SizedBox(height: 14),
            Text(
              HomeStrings.t(lang, 'fb_media_permission'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppPalette.textS),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () async {
                AdsManager.skipNextAppOpen();
                await openAppSettings();
                onRetry();
              },
              child: Text(HomeStrings.t(lang, 'fb_grant')),
            ),
          ],
        ),
      ),
    );
  }
}

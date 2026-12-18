import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';

import '../../../NotifyListeners/LanguageProvider/home_strings.dart';
import '../../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../../Utils/app_palette.dart';
import '../../../VideoPLayer/VideoList/video_list.dart';
import '../../../ads/ads_manager.dart';
import '../DialogHomeScreen/FolderInfoDialog/folder_info_dialog.dart';
import '../folder_colors.dart';
import '../folder_style.dart';
import '../hidden_folders.dart';

/// The ⋮ menu of a video folder: open, info, copy path, hide / show, delete.
class FolderBottomSheet {
  FolderBottomSheet._();

  /// [location] and [date] may be '—' when unknown. [onChanged] runs after
  /// the folder's videos were deleted, so the caller can reload its list.
  static void show(
    BuildContext context, {
    required String folderName,
    required AssetPathEntity videos,
    required String formattedSize,
    required String location,
    required String date,
    VoidCallback? onChanged,
  }) {
    final lang = context.read<LocaleProvider>().locale.languageCode;
    String t(String key) => HomeStrings.t(lang, key);
    final style = FolderColors.styleOf(videos);
    final hidden = HiddenFolders.isHidden(videos.id);
    final hasPath = location.trim().isNotEmpty && location != '—';

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        void close() => Navigator.pop(sheetContext);

        return Container(
          decoration: BoxDecoration(
            color: AppPalette.card,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Drag handle.
                Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 14),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppPalette.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),

                // Folder header.
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                  child: Row(
                    children: [
                      FolderIconTile(
                        style: style,
                        size: 52,
                        radius: 15,
                        filled: HomeFolderView.colorful.value,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              folderName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Poppins',
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: AppPalette.textH,
                              ),
                            ),
                            const SizedBox(height: 2),
                            FutureBuilder<int>(
                              future: videos.assetCountAsync,
                              builder: (_, snap) {
                                final parts = <String>[
                                  if (snap.hasData)
                                    HomeStrings.t(
                                            lang,
                                            snap.data == 1
                                                ? 'home_videos_count_one'
                                                : 'home_videos_count')
                                        .replaceAll('{n}', '${snap.data}'),
                                  if (formattedSize != '—') formattedSize,
                                ];
                                return Text(
                                  parts.join(' · '),
                                  style: TextStyle(
                                    fontFamily: 'Poppins',
                                    fontSize: 12.5,
                                    color: AppPalette.textS,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: close,
                        icon: Icon(Icons.close_rounded,
                            color: AppPalette.textS),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: AppPalette.border),
                const SizedBox(height: 6),

                _Action(
                  icon: Icons.play_circle_outline_rounded,
                  color: const Color(0xFF2563EB),
                  label: t('home_menu_open'),
                  onTap: () {
                    close();
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        settings:
                            const RouteSettings(name: 'VideoFolderScreen'),
                        builder: (_) => VideoFolderScreen(
                          folderName: folderName,
                          videos: videos,
                        ),
                      ),
                    );
                  },
                ),
                _Action(
                  icon: Icons.info_outline_rounded,
                  color: const Color(0xFF0891B2),
                  label: t('home_menu_info'),
                  onTap: () {
                    close();
                    FolderInfoDialog.show(
                      context,
                      folderName: folderName,
                      size: formattedSize,
                      location: location,
                      modifiedDate: date,
                      videos: videos,
                    );
                  },
                ),
                _Action(
                  icon: Icons.palette_outlined,
                  color: style.color,
                  label: t('home_menu_color'),
                  onTap: () {
                    close();
                    FolderColors.pick(context, videos, folderName);
                  },
                ),
                if (hasPath)
                  _Action(
                    icon: Icons.copy_rounded,
                    color: const Color(0xFF7C3AED),
                    label: t('home_menu_copy'),
                    onTap: () async {
                      close();
                      await Clipboard.setData(ClipboardData(text: location));
                      if (!context.mounted) return;
                      _toast(context, t('home_menu_path_copied'));
                    },
                  ),
                _Action(
                  icon: hidden
                      ? Icons.visibility_rounded
                      : Icons.visibility_off_rounded,
                  color: const Color(0xFFD97706),
                  label: t(hidden ? 'home_menu_unhide' : 'home_menu_hide'),
                  onTap: () async {
                    close();
                    if (hidden) {
                      await HiddenFolders.unhide(videos.id);
                    } else {
                      await HiddenFolders.hide(videos.id);
                    }
                    if (!context.mounted) return;
                    _toast(
                      context,
                      t(hidden
                          ? 'home_menu_unhidden_done'
                          : 'home_menu_hidden_done'),
                    );
                  },
                ),
                _Action(
                  icon: Icons.delete_outline_rounded,
                  color: const Color(0xFFDC2626),
                  label: t('home_menu_delete'),
                  destructive: true,
                  onTap: () {
                    close();
                    _confirmDelete(context, lang, folderName, videos,
                        onChanged);
                  },
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
        );
      },
    );
  }

  static void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Asks first, then deletes every video in the folder in one batch — on
  /// Android 11+ the system adds its own consent dialog to that call, which
  /// the app cannot skip.
  static Future<void> _confirmDelete(
    BuildContext context,
    String lang,
    String folderName,
    AssetPathEntity album,
    VoidCallback? onChanged,
  ) async {
    String t(String key) => HomeStrings.t(lang, key);
    final count = await album.assetCountAsync;
    if (!context.mounted || count == 0) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppPalette.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        icon: const Icon(Icons.delete_outline_rounded,
            color: Color(0xFFDC2626), size: 32),
        title: Text(
          t('home_menu_delete_title'),
          style: TextStyle(
            fontFamily: 'Poppins',
            fontWeight: FontWeight.w700,
            color: AppPalette.textH,
          ),
        ),
        content: Text(
          t('home_menu_delete_body')
              .replaceAll('{n}', '$count')
              .replaceAll('{name}', folderName),
          style: TextStyle(fontFamily: 'Poppins', color: AppPalette.textB),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(t('home_menu_cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(t('home_menu_delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      final assets = await album.getAssetListRange(start: 0, end: count);
      AdsManager.skipNextAppOpen();
      final deleted = await PhotoManager.editor
          .deleteWithIds(assets.map((a) => a.id).toList());
      // Declining the system dialog returns nothing deleted — not an error.
      if (deleted.isEmpty) return;
      messenger.showSnackBar(SnackBar(
        content: Text(
            t('home_menu_deleted').replaceAll('{n}', '${deleted.length}')),
      ));
      onChanged?.call();
    } catch (e) {
      debugPrint('Folder delete failed: $e');
      messenger.showSnackBar(
          SnackBar(content: Text(t('home_menu_delete_failed'))));
    }
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: destructive ? color : AppPalette.textH,
                ),
              ),
            ),
            Icon(Icons.chevron_right_rounded,
                color: AppPalette.textS, size: 20),
          ],
        ),
      ),
    );
  }
}

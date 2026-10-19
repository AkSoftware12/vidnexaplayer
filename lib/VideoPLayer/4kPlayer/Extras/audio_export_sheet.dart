import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'media_tools.dart';
import 'video_extras.dart' show VideoT;
import 'vx_ui.dart';

/// "To audio": the video's sound as an .m4a in Music/Vidnexa.
///
/// AAC, not MP3 — Android ships no MP3 encoder, and bundling one (LAME /
/// FFmpeg) would add megabytes to the app. The file name says .m4a so the
/// user gets what the button promises.
Future<void> showAudioExportSheet(
  BuildContext context, {
  required String path,
  required VideoT t,
  required ValueChanged<String> toast,
  Duration? partStart,
  Duration? partEnd,
}) {
  final base = path.split('/').last;
  final dot = base.lastIndexOf('.');
  final nameCtrl = TextEditingController(text: dot > 0 ? base.substring(0, dot) : base);
  final hasPart = partStart != null && partEnd != null && partEnd > partStart;
  var useParts = false;

  return showVxSheet<void>(
    context,
    title: t('ax_title'),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        Future<void> convert() async {
          final name = nameCtrl.text.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
          if (name.isEmpty) return;
          final out = '${(await getTemporaryDirectory()).path}/audio_export/$name.m4a';
          if (!ctx.mounted) return;
          Navigator.pop(ctx);
          if (!context.mounted) return;

          var cancelled = false;
          final dialog = showVxProgress(
            context,
            title: t('ax_working'),
            progress: MediaTools.instance.progress,
            cancelLabel: t('common_cancel'),
            onCancel: () {
              cancelled = true;
              MediaTools.instance.cancel();
              Navigator.of(context, rootNavigator: true).pop();
            },
          );
          try {
            await MediaTools.instance.export(
              path: path,
              out: out,
              start: useParts ? partStart! : Duration.zero,
              end: useParts ? partEnd : null,
              removeVideo: true,
            );
            final where = await MediaTools.instance.saveAudio(out, '$name.m4a');
            try {
              await File(out).delete();
            } catch (_) {}
            if (!cancelled && context.mounted) {
              Navigator.of(context, rootNavigator: true).pop();
              toast(t('ax_saved').replaceAll('{where}', where.isEmpty ? 'Music/Vidnexa' : where));
            }
          } catch (_) {
            if (!cancelled && context.mounted) {
              Navigator.of(context, rootNavigator: true).pop();
              toast(t('ax_failed'));
            }
          }
          await dialog;
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            VxLabel(t('ax_file_name')),
            VxCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: nameCtrl,
                      style: const TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 15),
                      cursorColor: VxColors.accent,
                      decoration: const InputDecoration(border: InputBorder.none),
                    ),
                  ),
                  const Text('.m4a', style: TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 15)),
                ],
              ),
            ),
            const SizedBox(height: 18),
            VxLabel(t('ax_which_part')),
            VxSegmented<bool>(
              values: const [false, true],
              selected: useParts,
              label: (v) => v ? t('ax_selected_part') : t('ax_full_video'),
              enabled: (v) => !v || hasPart,
              onChanged: (v) => setLocal(() => useParts = v),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                hasPart
                    ? t('ax_part_range')
                        .replaceAll('{a}', vxTime(partStart))
                        .replaceAll('{b}', vxTime(partEnd))
                    : t('ax_part_hint'),
                style: const TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 11.5),
              ),
            ),
            const SizedBox(height: 18),
            VxCard(
              child: Row(
                children: [
                  const Icon(Icons.folder_outlined, color: VxColors.accent),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t('ax_save_to'),
                          style: const TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 12)),
                      const Text('Music / Vidnexa',
                          style: TextStyle(
                              fontFamily: 'Poppins', color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              t('ax_format_note'),
              style: const TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 11.5),
            ),
            const SizedBox(height: 18),
            VxPrimaryButton(icon: Icons.music_note_rounded, label: t('ax_convert'), onPressed: convert),
          ],
        );
      },
    ),
  );
}

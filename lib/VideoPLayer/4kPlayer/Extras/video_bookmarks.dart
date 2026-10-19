import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'video_extras.dart' show VideoT;
import 'vx_ui.dart';



class VideoBookmark {
  VideoBookmark({required this.ms, required this.name, this.thumb});

  final int ms;
  String name;

  /// JPEG of the frame, in the app's support directory.
  final String? thumb;

  Map<String, dynamic> toJson() => {'ms': ms, 'name': name, 'thumb': thumb};

  static VideoBookmark fromJson(Map<String, dynamic> j) => VideoBookmark(
        ms: (j['ms'] as num).toInt(),
        name: j['name'] as String? ?? '',
        thumb: j['thumb'] as String?,
      );
}

/// Bookmarks per video, keyed by the same id the resume position uses
/// (`AssetEntity.id`, or the link for a stream).
class VideoBookmarkStore {
  VideoBookmarkStore._();
  static final VideoBookmarkStore instance = VideoBookmarkStore._();

  static String _key(String videoKey) => 'video_bookmarks_$videoKey';

  Future<List<VideoBookmark>> load(String videoKey) async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key(videoKey));
      if (raw == null) return [];
      final list = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
      return list.map(VideoBookmark.fromJson).toList()..sort((a, b) => a.ms.compareTo(b.ms));
    } catch (_) {
      return [];
    }
  }

  Future<void> save(String videoKey, List<VideoBookmark> list) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (list.isEmpty) {
        await p.remove(_key(videoKey));
      } else {
        await p.setString(_key(videoKey), jsonEncode(list.map((b) => b.toJson()).toList()));
      }
    } catch (_) {}
  }

  Future<String?> saveThumb(String videoKey, int ms, Uint8List bytes) async {
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/bookmarks');
      await dir.create(recursive: true);
      final safe = videoKey.hashCode.toUnsigned(32).toRadixString(16);
      final f = File('${dir.path}/${safe}_$ms.jpg');
      await f.writeAsBytes(bytes, flush: true);
      return f.path;
    } catch (_) {
      return null;
    }
  }
}

Future<void> showBookmarksSheet(
  BuildContext context, {
  required Player player,
  required String videoKey,
  required VideoT t,
}) async {
  final store = VideoBookmarkStore.instance;
  var list = await store.load(videoKey);
  if (!context.mounted) return;

  await showVxSheet<void>(
    context,
    title: t('bm_title'),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        Future<void> persist() async {
          await store.save(videoKey, list);
          setLocal(() {});
        }

        Future<void> add() async {
          final pos = player.state.position;
          Uint8List? shot;
          try {
            shot = await player.screenshot(format: 'image/jpeg');
          } catch (_) {}
          final thumb = shot == null ? null : await store.saveThumb(videoKey, pos.inMilliseconds, shot);
          list.add(VideoBookmark(
            ms: pos.inMilliseconds,
            name: t('bm_default').replaceAll('{n}', '${list.length + 1}'),
            thumb: thumb,
          ));
          list.sort((a, b) => a.ms.compareTo(b.ms));
          await persist();
        }

        Future<void> rename(VideoBookmark b) async {
          final ctrl = TextEditingController(text: b.name);
          final name = await showDialog<String>(
            context: ctx,
            builder: (d) => AlertDialog(
              backgroundColor: VxColors.card,
              title: Text(t('bm_rename'),
                  style: const TextStyle(fontFamily: 'Poppins', color: Colors.white, fontWeight: FontWeight.w800)),
              content: TextField(
                controller: ctrl,
                autofocus: true,
                maxLength: 40,
                style: const TextStyle(color: Colors.white),
                cursorColor: VxColors.accent,
                decoration: const InputDecoration(
                  counterStyle: TextStyle(color: Colors.white38),
                  enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                  focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: VxColors.accent)),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(d),
                  child: Text(t('common_cancel'), style: const TextStyle(color: Colors.white70)),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(d, ctrl.text.trim()),
                  child: Text(t('common_done'), style: const TextStyle(color: VxColors.accent)),
                ),
              ],
            ),
          );
          if (name != null && name.isNotEmpty) {
            b.name = name;
            await persist();
          }
        }

        Future<void> remove(VideoBookmark b) async {
          list.remove(b);
          final thumb = b.thumb;
          if (thumb != null) {
            try {
              await File(thumb).delete();
            } catch (_) {}
          }
          await persist();
        }

        return Column(
          children: [
            if (list.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    t('bm_saved').replaceAll('{n}', '${list.length}'),
                    style: const TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 12.5),
                  ),
                ),
              ),
            VxPrimaryButton(
              icon: Icons.bookmark_add_outlined,
              label: t('bm_add').replaceAll('{t}', vxTime(player.state.position)),
              onPressed: add,
            ),
            const SizedBox(height: 14),
            for (final b in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: VxColors.card,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () {
                      player.seek(Duration(milliseconds: b.ms));
                      Navigator.pop(ctx);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(
                              width: 76,
                              height: 44,
                              child: b.thumb != null && File(b.thumb!).existsSync()
                                  ? Image.file(File(b.thumb!), fit: BoxFit.cover)
                                  : Container(
                                      color: VxColors.cardHi,
                                      child: const Icon(Icons.movie_outlined, color: Colors.white38),
                                    ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  vxTime(Duration(milliseconds: b.ms)),
                                  style: const TextStyle(
                                    fontFamily: 'Poppins',
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  b.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: t('bm_rename'),
                            icon: const Icon(Icons.edit_outlined, color: Colors.white70),
                            onPressed: () => rename(b),
                          ),
                          IconButton(
                            tooltip: t('bm_delete'),
                            icon: const Icon(Icons.delete_outline_rounded, color: Colors.white70),
                            onPressed: () => remove(b),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                list.isEmpty ? t('bm_empty') : t('bm_hint'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 12),
              ),
            ),
          ],
        );
      },
    ),
  );
}

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../ads/ads_manager.dart';
import 'status_splitter_page.dart';
import 'video_compressor_page.dart';

enum VideoTool { statusSplitter, compressor }

/// The "NEW" badge on the two tools' menu entries, for 14 days from the
/// first time it was shown.
class ToolsNewBadge {
  ToolsNewBadge._();

  static const _key = 'tools_split_compress_new_since';
  static const _days = 14;

  static final ValueNotifier<bool> _show = ValueNotifier<bool>(true);
  static bool _loaded = false;

  /// True for the first 14 days; loads the start date on first read.
  static ValueNotifier<bool> get show {
    ensureLoaded();
    return _show;
  }

  /// Call where the badge is drawn; reads (and on first use stores) the
  /// start date once per app run.
  static void ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    SharedPreferences.getInstance().then((p) {
      var since = p.getInt(_key);
      if (since == null) {
        since = DateTime.now().millisecondsSinceEpoch;
        p.setInt(_key, since);
      }
      _show.value = isNewAt(DateTime.fromMillisecondsSinceEpoch(since), DateTime.now());
    }).catchError((_) {});
  }

  @visibleForTesting
  static bool isNewAt(DateTime since, DateTime now) =>
      now.difference(since) < const Duration(days: _days);
}

/// Opens [tool] for a video file. [asset] lets the compressor move the
/// original to the Recycle Bin; without it the original is always kept.
Future<void> openVideoTool(
  BuildContext context,
  VideoTool tool, {
  required String path,
  required String title,
  AssetEntity? asset,
}) {
  final page = switch (tool) {
    VideoTool.statusSplitter => StatusSplitterPage(path: path, title: title),
    VideoTool.compressor => VideoCompressorPage(path: path, title: title, asset: asset),
  };
  return Navigator.push(
    context,
    MaterialPageRoute(
      settings: RouteSettings(
        name: tool == VideoTool.statusSplitter ? 'StatusSplitterScreen' : 'VideoCompressorScreen',
      ),
      builder: (_) => page,
    ),
  );
}

/// Opens [tool] for a gallery video (the video list's ⋮ menu).
Future<void> openVideoToolForAsset(BuildContext context, VideoTool tool, AssetEntity asset) async {
  final file = await asset.file;
  if (file == null || !context.mounted) return;
  await openVideoTool(context, tool, path: file.path, title: _stripExt(asset.title ?? file.path), asset: asset);
}

/// Home → Smart tools: pick a video first.
Future<void> pickVideoForTool(BuildContext context, VideoTool tool) async {
  AdsManager.skipNextAppOpen();
  final result = await FilePicker.pickFiles(type: FileType.video);
  final path = result?.files.single.path;
  if (path == null || !context.mounted) return;
  await openVideoTool(context, tool, path: path, title: _stripExt(path));
}

String _stripExt(String pathOrName) {
  final name = pathOrName.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

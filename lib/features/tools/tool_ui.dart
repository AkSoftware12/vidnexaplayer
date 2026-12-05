import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../VideoPLayer/4kPlayer/Extras/media_tools.dart';
import '../../VideoPLayer/4kPlayer/Extras/vx_ui.dart';
import 'tool_math.dart';

/// What the two tools need to know about the source video.
class ToolVideoInfo {
  const ToolVideoInfo({
    required this.duration,
    this.width,
    this.height,
    this.sizeBytes,
    this.videoBps,
  });

  final Duration duration;

  /// Display size (rotation applied).
  final int? width;
  final int? height;
  final int? sizeBytes;
  final int? videoBps;

  int? get shortSide => (width == null || height == null) ? null : (width! < height! ? width : height);

  static Future<ToolVideoInfo> load(String path) async {
    try {
      final m = await MediaTools.instance.mediaInfo(path);
      int? i(String k) => (m[k] as num?)?.toInt();
      final rot = i('rotation') ?? 0;
      var w = i('width'), h = i('height');
      if (rot == 90 || rot == 270) (w, h) = (h, w);
      return ToolVideoInfo(
        duration: Duration(milliseconds: i('durationMs') ?? 0),
        width: w,
        height: h,
        sizeBytes: i('size'),
        videoBps: i('videoBitrate') ?? i('bitrate'),
      );
    } catch (_) {
      return const ToolVideoInfo(duration: Duration.zero);
    }
  }
}

class ToolHeader extends StatelessWidget {
  const ToolHeader({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Row(
        children: [
          Material(
            color: VxColors.cardHi,
            shape: const CircleBorder(),
            child: IconButton(
              icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
              onPressed: () => Navigator.maybePop(context),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Poppins',
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A frame of the video with its name and length (and, for the
/// compressor, resolution and size).
class ToolPreview extends StatefulWidget {
  const ToolPreview({super.key, required this.path, required this.title, required this.info, this.details = false});

  final String path;
  final String title;
  final ToolVideoInfo? info;
  final bool details;

  @override
  State<ToolPreview> createState() => _ToolPreviewState();
}

class _ToolPreviewState extends State<ToolPreview> {
  Uint8List? _frame;

  @override
  void initState() {
    super.initState();
    MediaTools.instance
        .frames(widget.path, start: const Duration(seconds: 1), count: 1, width: 360)
        .then((f) {
      if (mounted && f.isNotEmpty) setState(() => _frame = f.first);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final bits = <String>[
      if (info != null && info.duration > Duration.zero) vxTime(info.duration),
      if (widget.details && info?.width != null) '${info!.width}×${info.height}',
      if (widget.details && info?.sizeBytes != null) formatBytes(info!.sizeBytes!),
    ];
    return VxCard(
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 112,
              height: 70,
              color: VxColors.cardHi,
              child: _frame == null
                  ? const Icon(Icons.movie_outlined, color: Colors.white38)
                  : Image.memory(_frame!, fit: BoxFit.cover, gaplessPlayback: true),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  bits.join(' · '),
                  style: const TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A selectable card with a title and a small subtitle.
class ToolChoiceCard extends StatelessWidget {
  const ToolChoiceCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.enabled = true,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: Material(
        color: selected ? VxColors.accent.withValues(alpha: 0.18) : VxColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: selected ? VxColors.accent : VxColors.border, width: selected ? 1.6 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontFamily: 'Poppins',
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Progress dialog whose title can change ("Part 3/9…"); [progress] is
/// 0..100. Back does not close it — only Cancel does, so a running export
/// is never left without its dialog.
Future<void> showToolProgress(
  BuildContext context, {
  required ValueListenable<String> title,
  required Stream<double> progress,
  required VoidCallback onCancel,
  required String cancelLabel,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: VxColors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: ValueListenableBuilder<String>(
          valueListenable: title,
          builder: (_, v, _) => Text(
            v,
            style: const TextStyle(
              fontFamily: 'Poppins',
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        content: StreamBuilder<double>(
          stream: progress,
          builder: (ctx, s) {
            final v = (s.data ?? 0).clamp(0, 100);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: s.hasData ? v / 100 : null,
                    minHeight: 8,
                    color: VxColors.accent,
                    backgroundColor: Colors.white12,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  s.hasData ? '${v.round()}%' : '…',
                  style: const TextStyle(fontFamily: 'Poppins', color: Colors.white70),
                ),
              ],
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: onCancel,
            child: Text(cancelLabel, style: const TextStyle(color: Colors.white70)),
          ),
        ],
      ),
    ),
  );
}

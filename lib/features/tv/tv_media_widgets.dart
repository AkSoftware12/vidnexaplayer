import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../VideoPLayer/Resume/playback_position_store.dart';
import 'tv_library.dart';
import 'tv_ui.dart';

/// The video's real picture (the phone Videos screen's thumbnail), cached;
/// a soft gradient with an icon until it arrives or when there is none.
class TvThumb extends StatelessWidget {
  const TvThumb({super.key, required this.media, this.width = 480, this.height = 270});
  final TvMedia media;
  final int width;
  final int height;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      // Cached in TvLibrary: focus moves rebuild this.
      future: TvLibrary.thumb(media, width: width, height: height),
      builder: (_, s) => s.data == null
          ? const DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF4A2BB8), Color(0xFF2A1278)])),
              child: Center(child: Icon(Icons.movie_rounded, color: Colors.white38, size: 64)),
            )
          : Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true, width: double.infinity, height: double.infinity),
    );
  }
}

/// Watched part as a yellow line along the bottom of a card.
class TvProgressLine extends StatelessWidget {
  const TvProgressLine({super.key, required this.fraction, this.height = 8});
  final double fraction;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: Colors.white24),
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: fraction.clamp(0.0, 1.0),
            child: const ColoredBox(color: kTvYellow),
          ),
        ]),
      );
}

/// A 16:9 video card. [titleBelow]: name under the picture with the
/// watched line ("Continue"); else the name sits on the picture.
class TvVideoCard extends StatelessWidget {
  const TvVideoCard({
    super.key,
    required this.media,
    required this.onTap,
    this.width = 346,
    this.titleBelow = false,
    this.focusNode,
  });

  final TvMedia media;
  final VoidCallback onTap;
  final double width;
  final bool titleBelow;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final h = width * 0.47; // the design's card shape
    final progress = PlaybackPositionStore.progressOf(media.id, fallbackDuration: media.duration);
    final picture = TvFocusable(
      focusNode: focusNode,
      radius: 22,
      onTap: onTap,
      child: SizedBox(
        width: width,
        height: h,
        child: Stack(fit: StackFit.expand, children: [
          TvThumb(media: media),
          if (!titleBelow)
            Align(
              alignment: Alignment.bottomLeft,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 30, 16, 12),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.transparent, Color(0xCC12063F)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
                child: Text(media.display, maxLines: 1, overflow: TextOverflow.ellipsis, style: tvStyle(26)),
              ),
            ),
          if (progress != null)
            Align(alignment: Alignment.bottomCenter, child: TvProgressLine(fraction: progress)),
        ]),
      ),
    );
    if (!titleBelow) return picture;
    return SizedBox(
      width: width,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        picture,
        const SizedBox(height: 14),
        Text(media.display, maxLines: 1, overflow: TextOverflow.ellipsis, style: tvStyle(26)),
      ]),
    );
  }
}

/// A titled row of video cards: ◀ ▶ along it, ▲ ▼ to the rows around it.
class TvVideoRow extends StatelessWidget {
  const TvVideoRow({
    super.key,
    required this.title,
    required this.items,
    required this.onTap,
    this.titleBelow = false,
  });

  final String title;
  final List<TvMedia> items;
  final ValueChanged<int> onTap;
  final bool titleBelow;

  @override
  Widget build(BuildContext context) {
    final cardH = 346 * 0.47 + (titleBelow ? 54 : 0);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: kTvTitle),
      const SizedBox(height: 18),
      SizedBox(
        height: cardH + 24,
        child: TvRow(
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: const EdgeInsets.symmetric(vertical: 12),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 24),
            itemBuilder: (_, i) => TvVideoCard(media: items[i], titleBelow: titleBelow, onTap: () => onTap(i)),
          ),
        ),
      ),
    ]);
  }
}

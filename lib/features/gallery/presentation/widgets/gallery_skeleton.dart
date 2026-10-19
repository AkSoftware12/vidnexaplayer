import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../Utils/app_palette.dart';

/// What the gallery shows while its first page reads: the shape of the grid
/// (a chip row, a day header, tiles) in soft pulsing blocks, instead of a
/// spinner. The real grid then fades in over the same layout, so opening the
/// tab reads as the photos arriving rather than as a wait.
class GallerySkeleton extends StatelessWidget {
  const GallerySkeleton({super.key, this.showChips = true});

  final bool showChips;

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    return CustomScrollView(
      physics: const NeverScrollableScrollPhysics(),
      slivers: [
        if (showChips)
          SliverToBoxAdapter(
            child: _Pulse(
              child: Padding(
                padding: EdgeInsets.fromLTRB(12.sp, 10.sp, 12.sp, 6.sp),
                child: Row(
                  children: [
                    for (final w in [44.0, 76.0, 96.0, 104.0])
                      Padding(
                        padding: EdgeInsets.only(right: 8.sp),
                        child: _Block(width: w.sp, height: 34.sp, radius: 999),
                      ),
                  ],
                ),
              ),
            ),
          ),
        const SliverGallerySkeletonGrid(),
      ],
    );
  }
}

/// The header-and-tiles part on its own, for the grid to show inside its own
/// scroll view while a filter's first page loads.
class SliverGallerySkeletonGrid extends StatelessWidget {
  const SliverGallerySkeletonGrid({super.key, this.columns = 4});

  final int columns;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: _Pulse(
        child: Column(
          children: [
        for (final rows in [2, 3]) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(16.sp, 16.sp, 16.sp, 12.sp),
            child: Row(
              children: [
                _Block(width: 92.sp, height: 18.sp, radius: 6.sp),
                SizedBox(width: 8.sp),
                _Block(width: 54.sp, height: 12.sp, radius: 6.sp),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 12.sp),
            child: GridView.count(
              crossAxisCount: columns,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              mainAxisSpacing: 3.sp,
              crossAxisSpacing: 3.sp,
              children: [
                for (var i = 0; i < rows * columns; i++)
                  _Block(radius: 4.sp),
              ],
            ),
          ),
        ],
          ],
        ),
      ),
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({this.width, this.height, required this.radius});

  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppPalette.isDark
            ? Colors.white.withValues(alpha: 0.07)
            : Colors.black.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// A slow breathing opacity — enough to say "coming", not enough to flicker.
class _Pulse extends StatefulWidget {
  const _Pulse({required this.child});

  final Widget child;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.55, end: 1).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
      ),
      child: widget.child,
    );
  }
}

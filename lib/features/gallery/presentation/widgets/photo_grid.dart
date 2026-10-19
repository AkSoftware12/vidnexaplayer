import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:intl/intl.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';

import '../../../../NotifyListeners/LanguageProvider/device_strings.dart';
import '../../../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../../../Utils/app_palette.dart';
import '../../../../Utils/color.dart';
import '../../../../VideoPLayer/4kPlayer/4k_player.dart';
import 'package:videoplayer/ads/ads_manager.dart';
import '../../domain/entities/grid_density.dart';
import '../../domain/entities/photo_entity.dart';
import '../../domain/entities/photo_section.dart';
import '../../domain/repositories/gallery_repository.dart';
import '../controllers/gallery_controller.dart';
import '../pages/photo_viewer_page.dart';
import '../services/gallery_favourites.dart';
import 'gallery_skeleton.dart';
import 'photo_thumbnail.dart';
import 'pinch_density_detector.dart';

/// The date-sectioned grid: filter chips (on the Photos tab), one pinned
/// "Today · 12 items · Select" header per day, pinch to change density, and
/// paging as it nears the bottom.
///
/// Sections come pre-grouped from [GalleryController] — building them here
/// would recompute the whole grouping on every scroll frame.
class PhotoGrid extends StatefulWidget {
  const PhotoGrid({super.key, this.showFilters = false});

  /// The All / Videos / Favourites / Screenshots chips. Only the Photos tab;
  /// album pages and quick-access pages already are one of those.
  final bool showFilters;

  @override
  State<PhotoGrid> createState() => _PhotoGridState();
}

class _PhotoGridState extends State<PhotoGrid> {
  /// How close to the bottom to get before asking for the next page. Roughly
  /// two rows of headroom, so the spinner rarely becomes visible.
  static const _loadMoreThreshold = 800.0;

  final ScrollController _scrollController = ScrollController();

  /// Keeps each ad band's ad while it scrolls out of view. Without it the
  /// sliver disposed the ad and scrolling back requested a new one: on device
  /// that was about one ad request a second while scrolling the grid.
  final FeedAdController _feedAds = FeedAdController();

  /// Day sections to clear before the first in-feed ad, and the gap between
  /// ads after that.
  ///
  /// The first screenful stays pure content on purpose. An ad above the fold
  /// in a photo grid sits exactly where a thumb is already moving fast, and
  /// AdMob counts the clicks that come out of that against the account, not
  /// the layout.
  static const int _sectionsBeforeFirstAd = 2;
  static const int _sectionsBetweenAds = 4;

  /// Whether an ad band follows the section at [index].
  ///
  /// Between sections, never inside the grid: an ad rendered as a grid cell
  /// occupies a slot the eye has already read as "a photo", and every tap on
  /// it is an accident. A full-width band under a day's photos, with its own
  /// padding and a Sponsored label, is a thing you have to choose to touch.
  bool _showAdAfterSection(int index) {
    if (index < _sectionsBeforeFirstAd) return false;
    return (index - _sectionsBeforeFirstAd) % _sectionsBetweenAds == 0;
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _feedAds.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - _loadMoreThreshold) {
      context.read<GalleryController>().loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    final controller = context.watch<GalleryController>();
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final density = controller.density;

    final grid = PinchDensityDetector(
      onZoomIn: controller.zoomIn,
      onZoomOut: controller.zoomOut,
      child: RefreshIndicator(
        color: ColorSelect.maineColor,
        onRefresh: controller.refresh,
        child: ValueListenableBuilder<Set<String>>(
          // Hearts on tiles follow favourites without reloading the page.
          valueListenable: GalleryFavourites.instance.ids,
          builder: (context, favourites, _) => CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (controller.sections.isEmpty && !controller.loadingPhotos)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.all(24.sp),
                      child: Text(
                        DeviceStrings.t(
                          lang,
                          switch (controller.filter) {
                            GalleryFilter.favourites => 'gallery_no_favourites',
                            GalleryFilter.videos => 'gallery_no_videos',
                            _ => 'gallery_no_photos',
                          },
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 12.sp,
                          color: AppPalette.textS,
                        ),
                      ),
                    ),
                  ),
                ),
              for (var i = 0; i < controller.sections.length; i++) ...[
                SliverMainAxisGroup(
                  slivers: [
                    SliverPersistentHeader(
                      pinned: true,
                      delegate: _DayHeaderDelegate(
                        label: _dayLabel(controller.sections[i].day, lang),
                        countLabel: DeviceStrings.t(lang, 'gallery_items_count')
                            .replaceAll('{count}', '${controller.sections[i].photos.length}'),
                        selectLabel: DeviceStrings.t(lang, 'gallery_select'),
                        onSelect: () => controller.toggleSection(controller.sections[i]),
                        background: AppPalette.surface,
                        height: 50.sp,
                      ),
                    ),
                    SliverPadding(
                      // Bottom gap as padding, not a trailing box sliver: a
                      // box after the grid inside the group makes the pinned
                      // header's geometry invalid and the grid stops painting.
                      padding: EdgeInsets.fromLTRB(12.sp, 0, 12.sp, 10.sp),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: density.columns,
                          crossAxisSpacing: 3.sp,
                          mainAxisSpacing: 3.sp,
                        ),
                        itemCount: controller.sections[i].photos.length,
                        itemBuilder: (context, index) {
                          final photo = controller.sections[i].photos[index];
                          return _PhotoTile(
                            photo: photo,
                            pixelSize: density.thumbnailPx,
                            favourite: favourites.contains(photo.id),
                            section: controller.sections[i],
                          );
                        },
                      ),
                    ),
                  ],
                ),
                if (_showAdAfterSection(i))
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(12.sp, 8.sp, 12.sp, 8.sp),
                      child: HybridAdSlot(
                        controller: _feedAds,
                        slotKey: i,
                        templateType: TemplateType.small,
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ),
              ],
              // Empty and reading (a filter just switched): the grid's shape.
              // Paging further down shows nothing — the next page lands well
              // before the user reaches it.
              if (controller.loadingPhotos && controller.sections.isEmpty)
                SliverGallerySkeletonGrid(columns: density.columns),
              SliverToBoxAdapter(child: SizedBox(height: 28.sp)),
            ],
          ),
        ),
      ),
    );

    // The chips sit above the scroll view rather than as its first sliver: a
    // sliver ahead of the day groups makes their pinned headers report an
    // invalid geometry, and the whole grid stops painting.
    if (!widget.showFilters) return grid;
    return Column(
      children: [
        _FilterChips(lang: lang),
        Expanded(child: grid),
      ],
    );
  }

  /// "Today" / "Yesterday" for the two days people scan for, a full date
  /// otherwise. Falls back to the locale's own date format rather than forcing
  /// an English one on Hindi.
  String _dayLabel(DateTime day, String lang) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final difference = today.difference(day).inDays;

    if (difference == 0) return DeviceStrings.t(lang, 'gallery_today');
    if (difference == 1) return DeviceStrings.t(lang, 'gallery_yesterday');

    final pattern = day.year == today.year ? 'd MMMM' : 'd MMMM yyyy';
    return DateFormat(pattern, lang).format(day);
  }
}

/// All / Videos / Favourites / Screenshots, and the grid-size button.
class _FilterChips extends StatelessWidget {
  const _FilterChips({required this.lang});

  final String lang;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<GalleryController>();
    final accent = ColorSelect.maineColor;
    final labels = {
      GalleryFilter.all: DeviceStrings.t(lang, 'gallery_filter_all'),
      GalleryFilter.videos: DeviceStrings.t(lang, 'gallery_filter_videos'),
      GalleryFilter.favourites: DeviceStrings.t(lang, 'gallery_filter_favourites'),
      GalleryFilter.screenshots: DeviceStrings.t(lang, 'gallery_filter_screenshots'),
    };

    return Padding(
      padding: EdgeInsets.fromLTRB(0, 6.sp, 8.sp, 2.sp),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 40.sp,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: 12.sp),
                children: [
                  for (final f in GalleryFilter.values)
                    Padding(
                      padding: EdgeInsets.only(right: 8.sp),
                      child: _Chip(
                        label: labels[f]!,
                        selected: controller.filter == f,
                        accent: accent,
                        onTap: () => controller.setFilter(f),
                      ),
                    ),
                ],
              ),
            ),
          ),
          // Cycles grid density (pinch does the same).
          IconButton(
            tooltip: DeviceStrings.t(lang, 'gallery_grid_size'),
            onPressed: () {
              final d = controller.density;
              controller.setDensity(d == d.zoomOut ? GridDensity.values.first : d.zoomOut);
            },
            icon: Icon(Icons.grid_view_rounded, color: AppPalette.textH, size: 22.sp),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? accent.withValues(alpha: 0.10) : AppPalette.card,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? accent.withValues(alpha: 0.45) : AppPalette.border,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 16.sp),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Poppins',
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w600,
                color: selected ? accent : AppPalette.textH,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    required this.photo,
    required this.pixelSize,
    required this.favourite,
    required this.section,
  });

  final PhotoEntity photo;
  final int pixelSize;
  final bool favourite;
  final PhotoSection section;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<GalleryController>();
    final selected = controller.isSelected(photo.id);
    final selecting = controller.selectionMode;

    return GestureDetector(
      onTap: () {
        if (selecting) {
          controller.toggleSelection(photo.id);
        } else if (photo.isVideo) {
          _openVideo(context, controller);
        } else {
          _openViewer(context, controller);
        }
      },
      onLongPress: () => controller.startSelection(photo.id),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Insetting the selected tile is what makes selection readable at
          // 5 columns, where a border alone is only a couple of pixels.
          AnimatedPadding(
            duration: const Duration(milliseconds: 120),
            padding: EdgeInsets.all(selected ? 6.sp : 0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(selected ? 8.sp : 4.sp),
              child: Hero(
                tag: photo.id,
                child: PhotoThumbnail(
                  // Read here, outside the Hero's child, and passed in: during
                  // a flight the child is re-mounted in the Navigator overlay,
                  // where this provider is not an ancestor.
                  repository: context.read<GalleryRepository>(),
                  photoId: photo.id,
                  pixelSize: pixelSize,
                ),
              ),
            ),
          ),
          if (photo.isVideo)
            Positioned(
              left: 5.sp,
              bottom: 5.sp,
              child: _Badge(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.play_arrow_rounded, color: Colors.white, size: 13.sp),
                    SizedBox(width: 2.sp),
                    Text(
                      _duration(photo.duration),
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        color: Colors.white,
                        fontSize: 9.5.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (favourite)
            Positioned(
              right: photo.isVideo ? 5.sp : null,
              left: photo.isVideo ? null : 5.sp,
              bottom: 5.sp,
              child: Icon(
                Icons.favorite_rounded,
                size: 15.sp,
                color: Colors.white,
                shadows: const [Shadow(color: Colors.black54, blurRadius: 4)],
              ),
            ),
          if (selecting)
            Positioned(
              top: 4.sp,
              right: 4.sp,
              child: Icon(
                selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                size: 18.sp,
                color: selected ? ColorSelect.maineColor : Colors.white,
                shadows: const [Shadow(color: Colors.black45, blurRadius: 4)],
              ),
            ),
        ],
      ),
    );
  }

  static String _duration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes % 60;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
  }

  void _openViewer(BuildContext context, GalleryController controller) {
    final index = controller.viewable.indexWhere((item) => item.id == photo.id);
    if (index < 0) return;

    Navigator.push(
      context,
      // A short fade rather than the platform transition. Android's default
      // puts a dark backdrop up for most of its length, so the photo only
      // appeared at the end and the tap read as "loading". With a fade the
      // grid stays visible and the tile's hero grows into the photo at once.
      PageRouteBuilder(
        settings: const RouteSettings(name: 'GalleryPhotoViewerScreen'),
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, __, ___) => ChangeNotifierProvider<GalleryController>.value(
          value: controller,
          child: PhotoViewerPage(initialIndex: index),
        ),
        transitionsBuilder: (_, animation, __, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  /// Videos play in the 4K player, with the day's other videos as its
  /// playlist so next / previous stay in this section.
  Future<void> _openVideo(BuildContext context, GalleryController controller) async {
    final ids = [for (final p in section.photos) if (p.isVideo) p.id];
    final assets = <AssetEntity>[];
    var start = 0;
    for (final id in ids) {
      final a = await AssetEntity.fromId(id);
      if (a == null) continue;
      if (id == photo.id) start = assets.length;
      assets.add(a);
    }
    if (assets.isEmpty || !context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: 'VideoPlayerScreen'),
        builder: (_) => FullScreenVideoPlayerFixed(videos: assets, initialIndex: start),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 6.sp, vertical: 2.sp),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(999),
      ),
      child: child,
    );
  }
}

class _DayHeaderDelegate extends SliverPersistentHeaderDelegate {
  _DayHeaderDelegate({
    required this.label,
    required this.countLabel,
    required this.selectLabel,
    required this.onSelect,
    required this.background,
    required this.height,
  });

  final String label;
  final String countLabel;
  final String selectLabel;
  final VoidCallback onSelect;
  final Color background;
  final double height;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    // Exactly [height] tall: a pinned header whose child comes out shorter than
    // its extent reports an invalid geometry, and the grid stops painting.
    return Container(
      height: height,
      color: background,
      padding: EdgeInsets.fromLTRB(16.sp, 0, 6.sp, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 17.sp,
              fontWeight: FontWeight.w800,
              color: AppPalette.textH,
            ),
          ),
          SizedBox(width: 8.sp),
          Text(
            countLabel,
            style: TextStyle(fontFamily: 'Poppins', fontSize: 12.sp, color: AppPalette.textS),
          ),
          const Spacer(),
          TextButton(
            onPressed: onSelect,
            child: Text(
              selectLabel,
              style: TextStyle(
                fontFamily: 'Poppins',
                fontSize: 13.sp,
                fontWeight: FontWeight.w700,
                color: ColorSelect.maineColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _DayHeaderDelegate oldDelegate) =>
      oldDelegate.label != label ||
      oldDelegate.countLabel != countLabel ||
      oldDelegate.selectLabel != selectLabel ||
      // A new callback means the sections were rebuilt; keep the header
      // pointing at the current one.
      oldDelegate.onSelect != onSelect ||
      oldDelegate.background != background ||
      oldDelegate.height != height;
}

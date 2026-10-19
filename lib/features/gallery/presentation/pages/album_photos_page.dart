import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';

import '../../../../NotifyListeners/LanguageProvider/device_strings.dart';
import '../../../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../../../Utils/app_palette.dart';
import 'package:videoplayer/ads/ads_manager.dart';
import '../../domain/entities/photo_album.dart';
import '../../domain/repositories/gallery_repository.dart';
import '../controllers/gallery_controller.dart';
import '../widgets/gallery_segmented_tabs.dart';
import '../widgets/gallery_skeleton.dart';
import '../widgets/photo_grid.dart';
import 'gallery_home_page.dart';

/// One album, or one of the Albums tab's quick lists (Favourites, Videos,
/// Recent): the date grid with its own controller, sharing the home's
/// repository so thumbnails stay cached.
class AlbumPhotosPage extends StatefulWidget {
  const AlbumPhotosPage({
    super.key,
    this.album,
    this.title,
    this.filter = GalleryFilter.all,
    required this.repository,
  }) : assert(album != null || title != null);

  /// Null for a quick list, which reads the whole library through [filter].
  final PhotoAlbum? album;
  final String? title;
  final GalleryFilter filter;
  final GalleryRepository repository;

  @override
  State<AlbumPhotosPage> createState() => _AlbumPhotosPageState();
}

class _AlbumPhotosPageState extends State<AlbumPhotosPage> {
  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<GalleryRepository>.value(value: widget.repository),
        ChangeNotifierProvider<GalleryController>(
          create: (_) => GalleryController(
            repository: widget.repository,
            albumId: widget.album?.id,
            filter: widget.filter,
          )..init(),
        ),
      ],
      child: Builder(
        builder: (innerContext) {
          AppPalette.sync(innerContext);
          final controller = innerContext.watch<GalleryController>();
          final lang = innerContext.watch<LocaleProvider>().locale.languageCode;
          final title = widget.title ?? widget.album!.name;

          return Scaffold(
            backgroundColor: AppPalette.surface,
            appBar: controller.selectionMode
                ? GallerySelectionAppBar(lang: lang)
                : AppBar(
                    backgroundColor: AppPalette.surface,
                    surfaceTintColor: Colors.transparent,
                    scrolledUnderElevation: 0,
                    elevation: 0,
                    automaticallyImplyLeading: false,
                    leadingWidth: 60.sp,
                    leading: Center(
                      child: GalleryCircleButton(
                        icon: Icons.arrow_back_rounded,
                        onTap: () => Navigator.maybePop(innerContext),
                      ),
                    ),
                    titleSpacing: 4.sp,
                    title: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 17.sp,
                            fontWeight: FontWeight.w800,
                            color: AppPalette.textH,
                          ),
                        ),
                        if (controller.ready)
                          Text(
                            DeviceStrings.t(lang, 'gallery_items_count').replaceAll(
                              '{count}',
                              controller.hasMore
                                  ? '${controller.photos.length}+'
                                  : '${controller.photos.length}',
                            ),
                            style: TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: 11.sp,
                              color: AppPalette.textS,
                            ),
                          ),
                      ],
                    ),
                  ),
            body: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: Curves.easeOut,
              child: !controller.ready
                  ? const GallerySkeleton(key: ValueKey('skeleton'), showChips: false)
                  : const PhotoGrid(key: ValueKey('grid')),
            ),
            bottomNavigationBar: const BottomBannerBar(),
          );
        },
      ),
    );
  }
}

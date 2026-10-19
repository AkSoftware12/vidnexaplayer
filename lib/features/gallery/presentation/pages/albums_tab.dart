import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';

import '../../../../NotifyListeners/LanguageProvider/device_strings.dart';
import '../../../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../../../Utils/app_palette.dart';
import '../../../../Utils/color.dart';
import 'package:videoplayer/ads/ads_manager.dart';
import '../../domain/entities/photo_album.dart';
import '../../domain/entities/photo_entity.dart';
import '../../domain/repositories/gallery_repository.dart';
import '../controllers/gallery_controller.dart';
import '../widgets/gallery_segmented_tabs.dart';
import '../widgets/photo_thumbnail.dart';
import 'album_photos_page.dart';

// ---------------------------------------------------------------------------
// Shared helpers
// ---------------------------------------------------------------------------

/// Covers per album, read once per page instead of on every rebuild.
class _CoverCache {
  final Map<String, Future<List<String>>> _covers = {};

  Future<List<String>> covers(GalleryController c, String? albumId, int count) =>
      _covers.putIfAbsent('${albumId ?? '*'}|$count', () => c.coverPhotosFor(albumId, count));

  void clear() => _covers.clear();
}

/// A rounded cover image (first item of the album), or a soft placeholder.
class _Cover extends StatelessWidget {
  const _Cover({
    required this.future,
    required this.index,
    required this.radius,
    this.pixelSize = 384,
  });

  final Future<List<String>> future;
  final int index;
  final double radius;
  final int pixelSize;

  @override
  Widget build(BuildContext context) {
    final repository = context.read<GalleryRepository>();
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: FutureBuilder<List<String>>(
        future: future,
        builder: (context, snap) {
          final ids = snap.data ?? const [];
          if (index >= ids.length) {
            return Container(
              color: AppPalette.raised,
              alignment: Alignment.center,
              child: Icon(Icons.photo_outlined, color: AppPalette.textS),
            );
          }
          return PhotoThumbnail(repository: repository, photoId: ids[index], pixelSize: pixelSize);
        },
      ),
    );
  }
}

String _count(String lang, int n, {bool photos = false}) =>
    DeviceStrings.t(lang, photos ? 'gallery_photos_count' : 'gallery_items_count')
        .replaceAll('{count}', '$n');

/// Albums at the storage root come back with an empty name.
String _albumName(String lang, PhotoAlbum album) =>
    album.name.trim().isEmpty ? DeviceStrings.t(lang, 'gallery_album_unnamed') : album.name;

void openAlbum(BuildContext context, PhotoAlbum album) {
  Navigator.push(
    context,
    MaterialPageRoute(
      settings: const RouteSettings(name: 'GalleryAlbumPhotosScreen'),
      builder: (_) => AlbumPhotosPage(
        album: album,
        // Handed over explicitly — the pushed route sits under the Navigator,
        // not under this subtree's providers, and reusing the instance keeps
        // the thumbnail cache shared.
        repository: context.read<GalleryRepository>(),
      ),
    ),
  );
}

void openQuickList(BuildContext context, String title, GalleryFilter filter) {
  Navigator.push(
    context,
    MaterialPageRoute(
      settings: RouteSettings(name: 'GalleryQuickList_${filter.name}'),
      builder: (_) => AlbumPhotosPage(
        title: title,
        filter: filter,
        repository: context.read<GalleryRepository>(),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Albums tab
// ---------------------------------------------------------------------------

class AlbumsTab extends StatefulWidget {
  const AlbumsTab({super.key});

  @override
  State<AlbumsTab> createState() => _AlbumsTabState();
}

class _AlbumsTabState extends State<AlbumsTab> {
  final _CoverCache _covers = _CoverCache();
  List<PhotoAlbum> _lastAlbums = const [];

  /// The album the Featured card shows: the app's own "Vidnexa" album when
  /// there is one, else the largest.
  PhotoAlbum _featured(GalleryController c, List<PhotoAlbum> albums) =>
      c.albumNamed('vidnexa') ?? albums.first;

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    final controller = context.watch<GalleryController>();
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final albums = controller.albums;

    // New library contents: re-read the covers.
    if (!identical(albums, _lastAlbums)) {
      _lastAlbums = albums;
      _covers.clear();
    }

    if (albums.isEmpty) {
      return Center(
        child: Text(
          DeviceStrings.t(lang, 'gallery_no_albums'),
          style: TextStyle(fontFamily: 'Poppins', fontSize: 12.sp, color: AppPalette.textS),
        ),
      );
    }

    final featured = _featured(controller, albums);
    final others = albums.where((a) => a.id != featured.id).toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(16.sp, 6.sp, 16.sp, 24.sp),
      children: [
        _sectionLabel(DeviceStrings.t(lang, 'gallery_featured')),
        SizedBox(height: 10.sp),
        _FeaturedCard(
          album: featured,
          side: others.take(2).toList(),
          covers: _covers,
          lang: lang,
        ),
        SizedBox(height: 18.sp),
        _QuickRow(lang: lang),
        SizedBox(height: 18.sp),
        // Between the quick tiles and the album row: a band of its own, away
        // from anything tapped in a hurry.
        Container(
          decoration: BoxDecoration(
            color: AppPalette.card,
            borderRadius: BorderRadius.circular(22.sp),
            border: Border.all(color: AppPalette.border),
          ),
          padding: EdgeInsets.all(8.sp),
          child: const HybridAdSlot(templateType: TemplateType.medium, padding: EdgeInsets.zero),
        ),
        SizedBox(height: 18.sp),
        Row(
          children: [
            Text(
              DeviceStrings.t(lang, 'gallery_all_albums'),
              style: TextStyle(
                fontFamily: 'Poppins',
                fontSize: 17.sp,
                fontWeight: FontWeight.w800,
                color: AppPalette.textH,
              ),
            ),
            SizedBox(width: 8.sp),
            Text(
              '${albums.length}',
              style: TextStyle(fontFamily: 'Poppins', fontSize: 13.sp, color: AppPalette.textS),
            ),
            const Spacer(),
            Material(
              color: ColorSelect.maineColor.withValues(alpha: 0.08),
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    settings: const RouteSettings(name: 'GalleryAllAlbumsScreen'),
                    builder: (_) => MultiProvider(
                      providers: [
                        Provider<GalleryRepository>.value(value: context.read<GalleryRepository>()),
                        ChangeNotifierProvider<GalleryController>.value(value: controller),
                      ],
                      child: const AllAlbumsPage(),
                    ),
                  ),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12.sp, vertical: 6.sp),
                  child: Row(
                    children: [
                      Text(
                        DeviceStrings.t(lang, 'gallery_see_all'),
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                          color: ColorSelect.maineColor,
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 18.sp, color: ColorSelect.maineColor),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 12.sp),
        SizedBox(
          height: 168.sp,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: albums.length,
            separatorBuilder: (_, __) => SizedBox(width: 12.sp),
            itemBuilder: (context, i) {
              final a = albums[i];
              return SizedBox(
                width: 104.sp,
                child: _AlbumTile(album: a, covers: _covers, lang: lang, size: 104.sp),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _sectionLabel(String text) => Text(
        text,
        style: TextStyle(
          fontFamily: 'Poppins',
          fontSize: 11.sp,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.6,
          color: AppPalette.textS,
        ),
      );
}

/// Big cover of the featured album, two other albums beside it, then its
/// name, count and a Slideshow button.
class _FeaturedCard extends StatelessWidget {
  const _FeaturedCard({
    required this.album,
    required this.side,
    required this.covers,
    required this.lang,
  });

  final PhotoAlbum album;
  final List<PhotoAlbum> side;
  final _CoverCache covers;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final controller = context.read<GalleryController>();
    return Container(
      padding: EdgeInsets.all(10.sp),
      decoration: BoxDecoration(
        color: AppPalette.card,
        borderRadius: BorderRadius.circular(26.sp),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: AppPalette.isDark ? 0.3 : 0.06),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          SizedBox(
            height: 200.sp,
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: GestureDetector(
                    onTap: () => openAlbum(context, album),
                    child: _Cover(
                      future: covers.covers(controller, album.id, 1),
                      index: 0,
                      radius: 18.sp,
                      pixelSize: 512,
                    ),
                  ),
                ),
                if (side.isNotEmpty) ...[
                  SizedBox(width: 6.sp),
                  Expanded(
                    child: Column(
                      children: [
                        for (var i = 0; i < 2; i++) ...[
                          if (i > 0) SizedBox(height: 6.sp),
                          Expanded(
                            child: i < side.length
                                ? GestureDetector(
                                    onTap: () => openAlbum(context, side[i]),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        _Cover(
                                          future: covers.covers(controller, side[i].id, 1),
                                          index: 0,
                                          radius: 14.sp,
                                        ),
                                        _NameOverlay(album: side[i], lang: lang),
                                      ],
                                    ),
                                  )
                                : const SizedBox(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(8.sp, 12.sp, 2.sp, 4.sp),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _albumName(lang, album),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 18.sp,
                          fontWeight: FontWeight.w800,
                          color: AppPalette.textH,
                        ),
                      ),
                      Text(
                        _count(lang, album.assetCount),
                        style: TextStyle(fontFamily: 'Poppins', fontSize: 12.sp, color: AppPalette.textS),
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => openSlideshow(context, album),
                  style: FilledButton.styleFrom(
                    backgroundColor: ColorSelect.maineColor,
                    shape: const StadiumBorder(),
                    padding: EdgeInsets.symmetric(horizontal: 18.sp, vertical: 12.sp),
                  ),
                  icon: Icon(Icons.play_arrow_rounded, size: 20.sp),
                  label: Text(
                    DeviceStrings.t(lang, 'gallery_slideshow'),
                    style: TextStyle(fontFamily: 'Poppins', fontSize: 13.sp, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NameOverlay extends StatelessWidget {
  const _NameOverlay({required this.album, required this.lang});

  final PhotoAlbum album;
  final String lang;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomLeft,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(8.sp, 14.sp, 6.sp, 6.sp),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(14.sp)),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black.withValues(alpha: 0), Colors.black.withValues(alpha: 0.6)],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _albumName(lang, album),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 11.sp, fontWeight: FontWeight.w700),
            ),
            Text(
              _count(lang, album.assetCount),
              style: TextStyle(fontFamily: 'Poppins', color: Colors.white70, fontSize: 9.5.sp),
            ),
          ],
        ),
      ),
    );
  }
}

/// Favourites · Videos · Camera · Screenshots · Recent.
class _QuickRow extends StatelessWidget {
  const _QuickRow({required this.lang});

  final String lang;

  @override
  Widget build(BuildContext context) {
    final controller = context.read<GalleryController>();
    final camera = controller.albumNamed('camera');
    final shots = controller.albumNamed('screenshots');
    String t(String k) => DeviceStrings.t(lang, k);

    Widget tile(IconData icon, Color color, String label, VoidCallback? onTap) => Expanded(
          child: Opacity(
            opacity: onTap == null ? 0.4 : 1,
            child: GestureDetector(
              onTap: onTap,
              child: Column(
                children: [
                  Container(
                    height: 58.sp,
                    width: 58.sp,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: AppPalette.isDark ? 0.22 : 0.12),
                      borderRadius: BorderRadius.circular(18.sp),
                    ),
                    child: Icon(icon, color: color, size: 26.sp),
                  ),
                  SizedBox(height: 6.sp),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.textH,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

    return Row(
      children: [
        tile(Icons.favorite_border_rounded, const Color(0xFFE11D48), t('gallery_filter_favourites'),
            () => openQuickList(context, t('gallery_filter_favourites'), GalleryFilter.favourites)),
        tile(Icons.videocam_outlined, const Color(0xFF4F46E5), t('gallery_filter_videos'),
            () => openQuickList(context, t('gallery_filter_videos'), GalleryFilter.videos)),
        tile(Icons.photo_camera_outlined, const Color(0xFF16A34A), t('gallery_camera'),
            camera == null ? null : () => openAlbum(context, camera)),
        tile(Icons.smartphone_rounded, const Color(0xFFEA580C), t('gallery_filter_screenshots'),
            shots == null ? null : () => openAlbum(context, shots)),
        tile(Icons.schedule_rounded, const Color(0xFF7C3AED), t('gallery_recent'),
            () => openQuickList(context, t('gallery_recent'), GalleryFilter.all)),
      ],
    );
  }
}

/// Cover with the album name and count under it.
class _AlbumTile extends StatelessWidget {
  const _AlbumTile({
    required this.album,
    required this.covers,
    required this.lang,
    required this.size,
  });

  final PhotoAlbum album;
  final _CoverCache covers;
  final String lang;
  final double size;

  @override
  Widget build(BuildContext context) {
    final controller = context.read<GalleryController>();
    return GestureDetector(
      onTap: () => openAlbum(context, album),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: _Cover(future: covers.covers(controller, album.id, 1), index: 0, radius: 20.sp),
          ),
          SizedBox(height: 6.sp),
          Text(
            _albumName(lang, album),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w700,
              color: AppPalette.textH,
            ),
          ),
          Text(
            '${album.assetCount}',
            style: TextStyle(fontFamily: 'Poppins', fontSize: 11.sp, color: AppPalette.textS),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// All albums
// ---------------------------------------------------------------------------

enum _AlbumSort { recent, az, most }

class AllAlbumsPage extends StatefulWidget {
  const AllAlbumsPage({super.key});

  @override
  State<AllAlbumsPage> createState() => _AllAlbumsPageState();
}

class _AllAlbumsPageState extends State<AllAlbumsPage> {
  final _CoverCache _covers = _CoverCache();
  _AlbumSort _sort = _AlbumSort.recent;
  bool _searching = false;
  String _query = '';

  /// Newest item date per album, for the Recent sort.
  final Map<String, DateTime> _latest = {};
  bool _latestLoaded = false;

  int? _recentCount;
  int? _videosCount;

  @override
  void initState() {
    super.initState();
    final c = context.read<GalleryController>();
    c.countOf(null).then((n) => mounted ? setState(() => _recentCount = n) : null);
    c.countOf(null, kind: GalleryKind.videos).then((n) => mounted ? setState(() => _videosCount = n) : null);
    _loadLatest(c);
  }

  Future<void> _loadLatest(GalleryController c) async {
    final repo = context.read<GalleryRepository>();
    await Future.wait([
      for (final a in c.albums)
        repo.loadPhotos(albumId: a.id, offset: 0, limit: 1, kind: GalleryKind.all).then((p) {
          if (p.isNotEmpty) _latest[a.id] = p.first.createdAt;
        }).catchError((_) {}),
    ]);
    if (mounted) setState(() => _latestLoaded = true);
  }

  List<PhotoAlbum> _sorted(List<PhotoAlbum> albums) {
    final list = albums
        .where((a) => _query.isEmpty || a.name.toLowerCase().contains(_query.toLowerCase()))
        .toList();
    switch (_sort) {
      case _AlbumSort.az:
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case _AlbumSort.most:
        list.sort((a, b) => b.assetCount.compareTo(a.assetCount));
      case _AlbumSort.recent:
        if (_latestLoaded) {
          final epoch = DateTime.fromMillisecondsSinceEpoch(0);
          list.sort((a, b) => (_latest[b.id] ?? epoch).compareTo(_latest[a.id] ?? epoch));
        }
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    final controller = context.watch<GalleryController>();
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => DeviceStrings.t(lang, k);
    final albums = _sorted(controller.albums);
    final camera = controller.albumNamed('camera');
    final shots = controller.albumNamed('screenshots');

    // First row of four, then the ad, then the rest.
    const cols = 4;
    final head = albums.take(cols).toList();
    final tail = albums.skip(cols).toList();

    return Scaffold(
      backgroundColor: AppPalette.surface,
      appBar: AppBar(
        backgroundColor: AppPalette.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        automaticallyImplyLeading: false,
        leadingWidth: 60.sp,
        leading: Center(
          child: GalleryCircleButton(
            icon: Icons.arrow_back_rounded,
            onTap: () => Navigator.maybePop(context),
          ),
        ),
        titleSpacing: 4.sp,
        title: _searching
            ? TextField(
                autofocus: true,
                onChanged: (v) => setState(() => _query = v),
                style: TextStyle(fontFamily: 'Poppins', color: AppPalette.textH, fontSize: 15.sp),
                cursorColor: ColorSelect.maineColor,
                decoration: InputDecoration(
                  hintText: t('gallery_search_albums'),
                  hintStyle: TextStyle(fontFamily: 'Poppins', color: AppPalette.textS),
                  border: InputBorder.none,
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t('gallery_all_albums'),
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w800,
                      color: AppPalette.textH,
                    ),
                  ),
                  Text(
                    t('gallery_albums_count').replaceAll('{count}', '${controller.albums.length}'),
                    style: TextStyle(fontFamily: 'Poppins', fontSize: 11.sp, color: AppPalette.textS),
                  ),
                ],
              ),
        actions: [
          GalleryCircleButton(
            icon: _searching ? Icons.close_rounded : Icons.search_rounded,
            onTap: () => setState(() {
              _searching = !_searching;
              _query = '';
            }),
          ),
          SizedBox(width: 12.sp),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16.sp, 4.sp, 16.sp, 24.sp),
        children: [
          Row(
            children: [
              for (final s in _AlbumSort.values)
                Padding(
                  padding: EdgeInsets.only(right: 8.sp),
                  child: _SortChip(
                    label: switch (s) {
                      _AlbumSort.recent => t('gallery_recent'),
                      _AlbumSort.az => 'A–Z',
                      _AlbumSort.most => t('gallery_most_items'),
                    },
                    selected: _sort == s,
                    onTap: () => setState(() => _sort = s),
                  ),
                ),
            ],
          ),
          if (!_searching) ...[
            SizedBox(height: 18.sp),
            _label(Icons.push_pin_outlined, t('gallery_pinned')),
            SizedBox(height: 10.sp),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10.sp,
              crossAxisSpacing: 10.sp,
              childAspectRatio: 2.4,
              children: [
                _PinnedCard(
                  title: t('gallery_recent'),
                  count: _recentCount,
                  cover: _covers.covers(controller, null, 1),
                  lang: lang,
                  onTap: () => openQuickList(context, t('gallery_recent'), GalleryFilter.all),
                ),
                _PinnedCard(
                  title: t('gallery_camera'),
                  count: camera?.assetCount,
                  cover: camera == null ? Future.value(const []) : _covers.covers(controller, camera.id, 1),
                  lang: lang,
                  onTap: camera == null ? null : () => openAlbum(context, camera),
                ),
                _PinnedCard(
                  title: t('gallery_filter_videos'),
                  count: _videosCount,
                  cover: _videoCover(controller),
                  lang: lang,
                  onTap: () => openQuickList(context, t('gallery_filter_videos'), GalleryFilter.videos),
                ),
                _PinnedCard(
                  title: t('gallery_filter_screenshots'),
                  count: shots?.assetCount,
                  cover: shots == null ? Future.value(const []) : _covers.covers(controller, shots.id, 1),
                  lang: lang,
                  onTap: shots == null ? null : () => openAlbum(context, shots),
                ),
              ],
            ),
          ],
          SizedBox(height: 20.sp),
          _label(Icons.smartphone_rounded, t('gallery_on_this_phone')),
          SizedBox(height: 10.sp),
          _grid(head, lang),
          if (tail.isNotEmpty) ...[
            SizedBox(height: 12.sp),
            Container(
              decoration: BoxDecoration(
                color: AppPalette.card,
                borderRadius: BorderRadius.circular(20.sp),
                border: Border.all(color: AppPalette.border),
              ),
              padding: EdgeInsets.all(6.sp),
              child: const HybridAdSlot(templateType: TemplateType.small, padding: EdgeInsets.zero),
            ),
            SizedBox(height: 14.sp),
            _grid(tail, lang),
          ],
          if (albums.isEmpty)
            Padding(
              padding: EdgeInsets.only(top: 30.sp),
              child: Center(
                child: Text(
                  t('gallery_no_albums'),
                  style: TextStyle(fontFamily: 'Poppins', fontSize: 12.sp, color: AppPalette.textS),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<List<String>>? _videosCoverFuture;
  Future<List<String>> _videoCover(GalleryController c) => _videosCoverFuture ??= context
      .read<GalleryRepository>()
      .loadPhotos(offset: 0, limit: 1, kind: GalleryKind.videos)
      .then((p) => [for (final x in p) x.id]);

  Widget _label(IconData icon, String text) => Row(
        children: [
          Icon(icon, size: 15.sp, color: AppPalette.textS),
          SizedBox(width: 6.sp),
          Text(
            text,
            style: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 11.sp,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.6,
              color: AppPalette.textS,
            ),
          ),
        ],
      );

  Widget _grid(List<PhotoAlbum> albums, String lang) => LayoutBuilder(
        builder: (context, c) {
          final size = (c.maxWidth - 3 * 10.sp) / 4;
          return Wrap(
            spacing: 10.sp,
            runSpacing: 14.sp,
            children: [
              for (final a in albums)
                SizedBox(
                  width: size,
                  child: _AlbumTile(album: a, covers: _covers, lang: lang, size: size),
                ),
            ],
          );
        },
      );
}

class _SortChip extends StatelessWidget {
  const _SortChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = ColorSelect.maineColor;
    return Material(
      color: selected ? accent.withValues(alpha: 0.10) : AppPalette.card,
      shape: StadiumBorder(
        side: BorderSide(color: selected ? accent.withValues(alpha: 0.45) : AppPalette.border),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 16.sp, vertical: 9.sp),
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
    );
  }
}

class _PinnedCard extends StatelessWidget {
  const _PinnedCard({
    required this.title,
    required this.count,
    required this.cover,
    required this.lang,
    required this.onTap,
  });

  final String title;
  final int? count;
  final Future<List<String>> cover;
  final String lang;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: Material(
        color: AppPalette.card,
        borderRadius: BorderRadius.circular(18.sp),
        child: InkWell(
          borderRadius: BorderRadius.circular(18.sp),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.all(8.sp),
            child: Row(
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: _Cover(future: cover, index: 0, radius: 12.sp, pixelSize: 256),
                ),
                SizedBox(width: 10.sp),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 13.5.sp,
                          fontWeight: FontWeight.w700,
                          color: AppPalette.textH,
                        ),
                      ),
                      Text(
                        count == null ? '–' : _count(lang, count!),
                        style: TextStyle(fontFamily: 'Poppins', fontSize: 11.sp, color: AppPalette.textS),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Slideshow
// ---------------------------------------------------------------------------

Future<void> openSlideshow(BuildContext context, PhotoAlbum album) async {
  final controller = context.read<GalleryController>();
  final repository = context.read<GalleryRepository>();
  final photos = await controller.photosOf(album.id);
  if (!context.mounted || photos.isEmpty) return;
  Navigator.push(
    context,
    MaterialPageRoute(
      settings: const RouteSettings(name: 'GallerySlideshowScreen'),
      builder: (_) => SlideshowPage(photos: photos, repository: repository, title: album.name),
    ),
  );
}

/// Full-screen photos, one every few seconds with a cross-fade. Tap to pause.
class SlideshowPage extends StatefulWidget {
  const SlideshowPage({
    super.key,
    required this.photos,
    required this.repository,
    required this.title,
  });

  final List<PhotoEntity> photos;
  final GalleryRepository repository;
  final String title;

  @override
  State<SlideshowPage> createState() => _SlideshowPageState();
}

class _SlideshowPageState extends State<SlideshowPage> {
  static const _interval = Duration(seconds: 3);
  int _index = 0;
  bool _paused = false;
  Timer? _timer;
  final Map<String, Future<Uint8List?>> _images = {};

  Future<Uint8List?> _image(int i) {
    final id = widget.photos[i % widget.photos.length].id;
    return _images.putIfAbsent(id, () => widget.repository.thumbnail(id, 1440));
  }

  @override
  void initState() {
    super.initState();
    _image(0);
    _image(1);
    _start();
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(_interval, (_) {
      if (!mounted || _paused) return;
      setState(() => _index = (_index + 1) % widget.photos.length);
      _image(_index + 1); // prefetch the next one
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () => setState(() => _paused = !_paused),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 700),
              child: FutureBuilder<Uint8List?>(
                key: ValueKey(_index),
                future: _image(_index),
                builder: (_, s) => s.data == null
                    ? const SizedBox.expand()
                    : Image.memory(s.data!, fit: BoxFit.contain, gaplessPlayback: true),
              ),
            ),
            SafeArea(
              child: Container(
                alignment: Alignment.topCenter,
                padding: EdgeInsets.all(12.sp),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white),
                      onPressed: () => Navigator.pop(context),
                    ),
                    Expanded(
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 15.sp, fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      '${_index + 1} / ${widget.photos.length}',
                      style: TextStyle(fontFamily: 'Poppins', color: Colors.white70, fontSize: 12.sp),
                    ),
                    SizedBox(width: 8.sp),
                  ],
                ),
              ),
            ),
            if (_paused)
              Center(
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 16.sp, vertical: 10.sp),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.pause_rounded, color: Colors.white),
                      SizedBox(width: 6.sp),
                      Text(
                        DeviceStrings.t(lang, 'gallery_slideshow_paused'),
                        style: TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 13.sp),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

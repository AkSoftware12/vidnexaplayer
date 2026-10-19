import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/gallery_permission.dart';
import '../../domain/entities/grid_density.dart';
import '../../domain/entities/photo_album.dart';
import '../../domain/entities/photo_entity.dart';
import '../../domain/entities/photo_section.dart';
import '../../domain/repositories/gallery_repository.dart';
import '../services/gallery_favourites.dart';
import '../services/photo_signature_service.dart';

/// Drives one browsing surface — either the whole library ([albumId] null) or
/// a single album.
///
/// A plain `ChangeNotifier`, matching the app's existing Provider pattern and
/// `VoiceSearchController`. Scoped to its route rather than registered in
/// `main.dart`: the album page pushes its own instance so it pages
/// independently of the Photos tab.
///
/// Selection lives here, not in a page's `setState`, because it is shared —
/// delete and share use it today, and collage and the junk cleaner will use
/// the same set in later phases.
class GalleryController extends ChangeNotifier with WidgetsBindingObserver {
  GalleryController({
    required GalleryRepository repository,
    this.albumId,
    GalleryFilter filter = GalleryFilter.all,
  })  : _repository = repository,
        _filter = filter;

  static const _pageSize = 120;
  static const _densityPrefKey = 'gallery_grid_density';

  /// Null browses the whole library; set browses one album.
  final String? albumId;

  final GalleryRepository _repository;

  GalleryPermission _permission = GalleryPermission.denied;
  GalleryPermission get permission => _permission;

  bool _ready = false;
  bool get ready => _ready;

  bool _loadingPhotos = false;
  bool get loadingPhotos => _loadingPhotos;

  bool _hasMore = true;
  bool get hasMore => _hasMore;

  final List<PhotoEntity> _photos = [];
  List<PhotoEntity> get photos => List.unmodifiable(_photos);

  /// What the photo viewer pages through: the photos only. Videos open in
  /// the video player instead.
  List<PhotoEntity> get viewable =>
      List.unmodifiable(_photos.where((p) => !p.isVideo));

  /// The Photos tab's chip. Album pages keep [GalleryFilter.all].
  GalleryFilter _filter;
  GalleryFilter get filter => _filter;

  /// The "Screenshots" album the matching chip reads, found by name.
  String? _screenshotsAlbumId;

  /// Browsing shows photos and videos; the tools read photos only and do
  /// not go through this controller.
  GalleryKind get _kind => _filter == GalleryFilter.videos ? GalleryKind.videos : GalleryKind.all;

  String? get _readAlbumId =>
      albumId ?? (_filter == GalleryFilter.screenshots ? _screenshotsAlbumId : null);

  /// The screenshots chip with no Screenshots album on the device shows
  /// nothing rather than the whole library.
  bool get _filterHasNoSource =>
      albumId == null && _filter == GalleryFilter.screenshots && _screenshotsAlbumId == null;

  Future<void> setFilter(GalleryFilter filter) async {
    if (filter == _filter) return;
    _filter = filter;
    _selected.clear();
    _selectionMode = false;
    _photos.clear();
    _sections = const [];
    _loadingPhotos = true;
    notifyListeners();
    // Albums load in the background after the first page; the Screenshots
    // chip needs them, so wait for them if the user is quicker.
    if (filter == GalleryFilter.screenshots && _albums.isEmpty) {
      await _albumsLoad;
    }
    await _loadFirstPage();
    _loadingPhotos = false;
    if (_disposed) return;
    notifyListeners();
  }

  /// The background album read started by [init].
  Future<void>? _albumsLoad;

  void _onFavouritesChanged() {
    if (_filter != GalleryFilter.favourites || _disposed) return;
    _loadFirstPage().then((_) => notifyListeners());
  }

  /// "Select" on a day header: selects that day, or clears it when it is
  /// already fully selected.
  void toggleSection(PhotoSection section) {
    final ids = section.photos.map((p) => p.id).toList();
    final all = ids.every(_selected.contains);
    if (all) {
      _selected.removeAll(ids);
    } else {
      _selected.addAll(ids);
    }
    _selectionMode = _selected.isNotEmpty;
    notifyListeners();
  }

  /// Hearts (or un-hearts, when all are already hearted) the selection.
  Future<void> favouriteSelected() async {
    final ids = _selected.toList();
    final all = ids.every(GalleryFavourites.instance.contains);
    await GalleryFavourites.instance.setAll(ids, !all);
    clearSelection();
  }

  /// First album whose name contains [needle] (case-insensitive).
  PhotoAlbum? albumNamed(String needle) {
    final n = needle.toLowerCase();
    for (final a in _albums) {
      if (a.name.toLowerCase() == n) return a;
    }
    for (final a in _albums) {
      if (a.name.toLowerCase().contains(n)) return a;
    }
    return null;
  }

  List<PhotoSection> _sections = const [];
  List<PhotoSection> get sections => _sections;

  List<PhotoAlbum> _albums = const [];
  List<PhotoAlbum> get albums => _albums;

  GridDensity _density = GridDensity.medium;
  GridDensity get density => _density;

  bool _selectionMode = false;
  bool get selectionMode => _selectionMode;

  /// A Dart set is insertion-ordered, so shares keep the order photos were
  /// tapped in.
  final Set<String> _selected = <String>{};
  Set<String> get selected => Set.unmodifiable(_selected);

  int get selectedCount => _selected.length;

  bool isSelected(String photoId) => _selected.contains(photoId);

  bool get isEmpty => _ready && _photos.isEmpty;

  /// Coalesces bursts of change events. Saving one photo can emit several
  /// MediaStore notifications, and reloading the library once per event would
  /// make the grid flicker for no benefit.
  static const _reloadDebounce = Duration(milliseconds: 400);

  Timer? _reloadTimer;

  /// The reload is debounced, so it can fire after the route is gone.
  bool _disposed = false;

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(this);
    await _restoreDensity();

    // Every await below can outlive the page (the permission dialog alone can
    // sit open indefinitely). Bail out once disposed — above all before
    // watchLibrary(): dispose() has already run stopWatchingLibrary(), so a
    // listener registered after it would never be removed.
    if (_disposed) return;
    _permission = await _repository.ensurePermission();
    if (_disposed) return;
    if (!_permission.canRead) {
      _ready = true;
      notifyListeners();
      return;
    }

    // Photos first, everything else after: the grid is what the user is
    // waiting for. Favourites only matter for the hearts (a small prefs read),
    // and albums — one count query per album — only for the Albums tab and the
    // Screenshots chip, so they arrive in the background and notify on their
    // own.
    await Future.wait([
      _loadFirstPage(),
      GalleryFavourites.instance.ensureLoaded(),
    ]);
    if (_disposed) return;
    GalleryFavourites.instance.ids.addListener(_onFavouritesChanged);
    if (albumId == null) {
      _albumsLoad = _loadAlbums().then((_) {
        if (!_disposed) notifyListeners();
      });
    }

    // React to the library changing underneath us — this app saving an
    // enhance or a filter, the camera taking a shot, another app deleting a
    // file. Without this the grid keeps showing the list it loaded on open,
    // which is what made a successful save look like it had done nothing.
    _repository.watchLibrary(_onLibraryChanged);

    _ready = true;
    notifyListeners();

    _scheduleBackgroundIndex(_indexStartDelay);
  }

  /// Background indexing.
  ///
  /// The signature index behind duplicates, junk and colour search used to be
  /// built only when one of those tools was opened, so the user always sat
  /// through the whole pass. Now the Photos tab starts it quietly a few
  /// seconds after opening (once the grid has painted), and again a while
  /// after the library changes, so a tool usually finds the index ready.
  ///
  /// The pass is incremental (a no-op once caught up) and runs at reduced
  /// speed so the grid stays smooth; a tool that needs it raises it to full
  /// speed. Only on the library-wide controller — an album page sits on top of
  /// it and would only schedule the same work twice — and only with read
  /// permission already granted, so it can never cause a prompt.
  static const _indexStartDelay = Duration(seconds: 4);
  static const _indexAfterChangeDelay = Duration(seconds: 20);
  Timer? _indexTimer;

  void _scheduleBackgroundIndex(Duration delay) {
    if (albumId != null || !_permission.canRead) return;
    _indexTimer?.cancel();
    _indexTimer = Timer(delay, () {
      if (_disposed) return;
      unawaited(
        PhotoSignatureService.instance.ensureSignatures(background: true),
      );
    });
  }

  void _onLibraryChanged() {
    _reloadTimer?.cancel();
    _reloadTimer = Timer(_reloadDebounce, () {
      if (_disposed) return;
      refresh();
    });
    // Longer than the reload: a burst of camera shots or a WhatsApp download
    // batch should end in one pass, not one per photo.
    _scheduleBackgroundIndex(_indexAfterChangeDelay);
  }

  /// Re-runs the permission request. Used by the denied state's retry button,
  /// which is the only place the module asks a second time.
  Future<void> retryPermission() async {
    _permission = await _repository.ensurePermission();
    if (_disposed) return;
    notifyListeners();
    if (_permission.canRead) {
      await refresh();
      _scheduleBackgroundIndex(_indexStartDelay);
    }
  }

  Future<void> refresh() async {
    _photos.clear();
    _sections = const [];
    _hasMore = true;
    _selected.clear();
    _selectionMode = false;
    notifyListeners();

    if (albumId == null) await _loadAlbums();
    await _loadFirstPage();
    notifyListeners();
  }

  Future<void> loadMore() async {
    if (_loadingPhotos || !_hasMore || !_permission.canRead) return;
    if (_filter == GalleryFilter.favourites || _filterHasNoSource) return;
    _loadingPhotos = true;
    notifyListeners();

    final page = await _repository.loadPhotos(
      albumId: _readAlbumId,
      offset: _photos.length,
      limit: _pageSize,
      kind: _kind,
    );

    _photos.addAll(page);
    _hasMore = page.length == _pageSize;
    _rebuildSections();
    _loadingPhotos = false;
    notifyListeners();
  }

  Future<Uint8List?> thumbnail(String photoId) =>
      _repository.thumbnail(photoId, _density.thumbnailPx);

  /// The grid's thumbnail if it is already in memory; see
  /// [GalleryRepository.cachedThumbnail].
  Uint8List? cachedThumbnail(String photoId) =>
      _repository.cachedThumbnail(photoId, _density.thumbnailPx);

  /// First photo of [albumId], used as an album's cover. Reads a one-item page
  /// rather than a dedicated query — the datasource caches the resolved album
  /// path, so this is one MediaStore range read per album.
  Future<String?> coverPhotoFor(String albumId) async {
    final covers = await coverPhotosFor(albumId, 1);
    return covers.isEmpty ? null : covers.first;
  }

  /// The newest [count] items of [albumId] (null: the whole library), photos
  /// and videos alike — a video's thumbnail is a frame.
  Future<List<String>> coverPhotosFor(String? albumId, int count) async {
    final page = await _repository.loadPhotos(
      albumId: albumId,
      offset: 0,
      limit: count,
      kind: GalleryKind.all,
    );
    return [for (final p in page) p.id];
  }

  /// Photos only, for the slideshow.
  Future<List<PhotoEntity>> photosOf(String? albumId, {int limit = 200}) =>
      _repository.loadPhotos(albumId: albumId, offset: 0, limit: limit);

  /// Item count in [albumId] (null: library), photos and videos.
  Future<int> countOf(String? albumId, {GalleryKind kind = GalleryKind.all}) =>
      _repository.photoCount(albumId: albumId, kind: kind);

  Future<File?> originalFile(String photoId) =>
      _repository.originalFile(photoId);

  void setDensity(GridDensity density) {
    if (density == _density) return;
    _density = density;
    notifyListeners();
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setString(_densityPrefKey, density.name));
  }

  void zoomIn() => setDensity(_density.zoomIn);

  void zoomOut() => setDensity(_density.zoomOut);

  void toggleSelection(String photoId) {
    if (_selected.contains(photoId)) {
      _selected.remove(photoId);
      if (_selected.isEmpty) _selectionMode = false;
    } else {
      _selected.add(photoId);
      _selectionMode = true;
    }
    notifyListeners();
  }

  void startSelection(String photoId) {
    _selectionMode = true;
    _selected.add(photoId);
    notifyListeners();
  }

  void selectAll() {
    _selected
      ..clear()
      ..addAll(_photos.map((photo) => photo.id));
    _selectionMode = _selected.isNotEmpty;
    notifyListeners();
  }

  void clearSelection() {
    _selected.clear();
    _selectionMode = false;
    notifyListeners();
  }

  /// Deletes the current selection in one batch.
  ///
  /// Returns how many photos were actually removed. Zero means the user
  /// declined the system consent dialog — the caller shows nothing rather than
  /// an error, and the selection is left intact so they can try again.
  Future<int> deleteSelected() async {
    if (_selected.isEmpty) return 0;

    final deleted = await _repository.deletePhotos(_selected.toList());
    if (deleted.isEmpty) return 0;

    final removed = deleted.toSet();
    _photos.removeWhere((photo) => removed.contains(photo.id));
    _selected.removeAll(removed);
    _selectionMode = _selected.isNotEmpty;
    _rebuildSections();

    if (albumId == null) await _loadAlbums();
    notifyListeners();
    return deleted.length;
  }

  /// Deletes a single photo from the viewer, bypassing selection mode.
  Future<int> deletePhoto(String photoId) async {
    final deleted = await _repository.deletePhotos([photoId]);
    if (deleted.isEmpty) return 0;

    final removed = deleted.toSet();
    _photos.removeWhere((photo) => removed.contains(photo.id));
    _selected.removeAll(removed);
    _rebuildSections();

    if (albumId == null) await _loadAlbums();
    notifyListeners();
    return deleted.length;
  }

  Future<void> shareSelected() => sharePhotoIds(_selected.toList());

  Future<void> sharePhotoIds(List<String> photoIds) async {
    if (photoIds.isEmpty) return;
    await _repository.sharePhotos(photoIds);
  }

  @override
  void didHaveMemoryPressure() {
    _repository.releaseMemory();
    super.didHaveMemoryPressure();
  }

  /// Safety net for every async path here (paging, refresh, delete): a late
  /// completion after the route closed must not notify a disposed notifier.
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _reloadTimer?.cancel();
    _indexTimer?.cancel();
    GalleryFavourites.instance.ids.removeListener(_onFavouritesChanged);
    _repository.stopWatchingLibrary(_onLibraryChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadFirstPage() async {
    final List<PhotoEntity> page;
    if (_filter == GalleryFilter.favourites) {
      page = await _repository.loadByIds(GalleryFavourites.instance.ids.value.toList());
      _hasMore = false;
    } else if (_filterHasNoSource) {
      page = const [];
      _hasMore = false;
    } else {
      page = await _repository.loadPhotos(
        albumId: _readAlbumId,
        offset: 0,
        limit: _pageSize,
        kind: _kind,
      );
      _hasMore = page.length == _pageSize;
    }
    _photos
      ..clear()
      ..addAll(page);
    _rebuildSections();
  }

  Future<void> _loadAlbums() async {
    try {
      _albums = await _repository.loadAlbums(kind: GalleryKind.all);
    } catch (e) {
      // Albums are extras for the grid; a failed read must not hold the
      // whole page on its spinner.
      debugPrint('[Gallery] loadAlbums failed: $e');
      return;
    }
    _screenshotsAlbumId = albumNamed('screenshots')?.id;
  }

  Future<void> _restoreDensity() async {
    final prefs = await SharedPreferences.getInstance();
    _density = GridDensity.fromName(prefs.getString(_densityPrefKey));
  }

  /// Groups the loaded photos into calendar-day sections.
  ///
  /// Runs whenever a page is appended rather than during layout — the grid
  /// builds one sticky header and one sliver per section, and recomputing that
  /// on every frame while scrolling would be wasted work.
  void _rebuildSections() {
    final sections = <PhotoSection>[];
    DateTime? currentDay;
    var bucket = <PhotoEntity>[];

    for (final photo in _photos) {
      final day = photo.day;
      if (currentDay == null) {
        currentDay = day;
      } else if (day != currentDay) {
        sections.add(PhotoSection(day: currentDay, photos: bucket));
        currentDay = day;
        bucket = <PhotoEntity>[];
      }
      bucket.add(photo);
    }

    if (currentDay != null && bucket.isNotEmpty) {
      sections.add(PhotoSection(day: currentDay, photos: bucket));
    }
    _sections = sections;
  }
}

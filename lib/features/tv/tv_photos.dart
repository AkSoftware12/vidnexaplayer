import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../LocalMusic/AUDIOCONTROLLER/global_audio_controller.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../gallery/data/repositories/gallery_repository_impl.dart';
import '../gallery/domain/repositories/gallery_repository.dart';
import 'tv_library.dart';
import 'tv_prefs.dart';
import 'tv_ui.dart';

/// A photo on the TV: from the phone's Gallery code (MediaStore), or found
/// on a pendrive by the TV library's walk ([path] set).
class TvPhoto {
  const TvPhoto({required this.id, required this.name, required this.date, this.path, this.width = 0, this.height = 0});
  final String id;
  final String name;
  final DateTime date;
  final String? path;
  final int width;
  final int height;
}

class TvPhotoAlbum {
  const TvPhotoAlbum(this.id, this.name, this.count, {this.drive});
  final String id;
  final String name;
  final int count;

  /// Mount root, for a pendrive's album.
  final String? drive;
}

/// Photos for the TV, read through the phone Gallery's repository (no new
/// scanner) plus the photos the TV library found on pendrives.
class TvPhotoSource {
  TvPhotoSource._();
  static final GalleryRepository repo = GalleryRepositoryImpl();

  static TvPhoto _fromDrive(TvMedia m) => TvPhoto(
        id: m.id,
        name: m.title,
        date: DateTime.fromMillisecondsSinceEpoch(m.modified),
        path: m.path,
      );

  static Future<List<TvPhoto>> _gallery(String? albumId, int limit) async {
    try {
      final list = await repo.loadPhotos(albumId: albumId, offset: 0, limit: limit);
      return [
        for (final p in list)
          TvPhoto(id: p.id, name: p.fileName, date: p.createdAt, width: p.width, height: p.height),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Camera and WhatsApp first, then the biggest; one album per pendrive.
  static Future<List<TvPhotoAlbum>> albums(String lang) async {
    final out = <TvPhotoAlbum>[];
    try {
      await repo.ensurePermission();
      final all = await repo.loadAlbums();
      int rank(String n) {
        final l = n.toLowerCase();
        return l.contains('camera') ? 0 : (l.contains('whatsapp') ? 1 : 2);
      }

      all.sort((a, b) {
        final r = rank(a.name).compareTo(rank(b.name));
        return r != 0 ? r : b.assetCount.compareTo(a.assetCount);
      });
      out.addAll([for (final a in all) if (a.assetCount > 0) TvPhotoAlbum(a.id, a.name, a.assetCount)]);
    } catch (_) {}
    final lib = TvLibrary.instance;
    final drives = lib.drives;
    for (final d in drives) {
      final n = lib.drivePhotos.where((m) => m.root == d.path).length;
      if (n == 0) continue;
      final name = drives.length == 1 ? TvStrings.t(lang, 'tv_pendrive') : '${TvStrings.t(lang, 'tv_pendrive')} · ${d.label}';
      out.insert(0, TvPhotoAlbum('drive:${d.path}', name, n, drive: d.path));
    }
    return out;
  }

  /// [album]'s photos, or everything (newest first) when it is null.
  static Future<List<TvPhoto>> photos(TvPhotoAlbum? album, {int limit = 300}) async {
    final drive = [
      for (final m in TvLibrary.instance.drivePhotos)
        if (album == null || m.root == album.drive) _fromDrive(m),
    ];
    if (album?.drive != null) return drive..sort((a, b) => b.date.compareTo(a.date));
    final g = await _gallery(album?.id, limit);
    if (album != null) return g;
    // Pendrive photos MediaStore indexed too would show twice.
    final names = {for (final p in g) p.name.toLowerCase()};
    final all = [...g, ...drive.where((p) => !names.contains(p.name.toLowerCase()))]
      ..sort((a, b) => b.date.compareTo(a.date));
    return all.take(limit).toList();
  }
}

/// A photo decoded at [size] pixels at most (never the full 48 MP).
class TvPhotoImage extends StatelessWidget {
  const TvPhotoImage({super.key, required this.photo, required this.size, this.fit = BoxFit.cover});
  final TvPhoto photo;
  final int size;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final path = photo.path;
    if (path != null) {
      return Image(
        image: ResizeImage(FileImage(File(path)), width: size, height: size, policy: ResizeImagePolicy.fit),
        fit: fit,
        gaplessPlayback: true,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, _, _) => const _PhotoPlaceholder(),
      );
    }
    final cached = TvPhotoSource.repo.cachedThumbnail(photo.id, size);
    return FutureBuilder<Uint8List?>(
      future: cached != null ? Future.value(cached) : TvPhotoSource.repo.thumbnail(photo.id, size),
      initialData: cached,
      builder: (_, s) => s.data == null
          ? const _PhotoPlaceholder()
          : Image.memory(s.data!, fit: fit, gaplessPlayback: true, width: double.infinity, height: double.infinity),
    );
  }
}

class _PhotoPlaceholder extends StatelessWidget {
  const _PhotoPlaceholder();

  @override
  Widget build(BuildContext context) => const ColoredBox(
        color: Color(0xFF2E1784),
        child: Center(child: Icon(Icons.photo_outlined, color: Colors.white30, size: 56)),
      );
}

/// Photos tab: Albums on top (Camera, WhatsApp, each pendrive), recent
/// photos below. OK opens a photo full screen.
class TvPhotosTab extends StatefulWidget {
  const TvPhotosTab({super.key});

  @override
  State<TvPhotosTab> createState() => _TvPhotosTabState();
}

class _TvPhotosTabState extends State<TvPhotosTab> {
  List<TvPhotoAlbum> _albums = const [];
  List<TvPhoto> _photos = const [];
  TvPhotoAlbum? _album;
  bool _all = false;
  bool _loading = true;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    TvLibrary.instance.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    TvLibrary.instance.removeListener(_reload);
    TvBack.handler = null;
    super.dispose();
  }

  Future<void> _reload() async {
    final gen = ++_gen;
    final lang = context.read<LocaleProvider>().locale.languageCode;
    final albums = await TvPhotoSource.albums(lang);
    final photos = await TvPhotoSource.photos(_album, limit: _all || _album != null ? 300 : 60);
    if (!mounted || gen != _gen) return;
    setState(() {
      _albums = albums;
      _photos = photos;
      _loading = false;
    });
  }

  void _open(TvPhotoAlbum? album, {bool all = false}) {
    setState(() {
      _album = album;
      _all = all;
      _loading = true;
    });
    TvBack.handler = album != null || all
        ? () {
            _open(null);
            return true;
          }
        : null;
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => TvStrings.t(lang, k);
    final driveAlbum = _albums.where((a) => a.drive != null).firstOrNull;
    final title = _album?.name ?? (_all ? t('tv_all_photos') : t('tv_recent_photos'));
    return CustomScrollView(
      clipBehavior: Clip.none,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 30, 10),
            child: Row(children: [
              Expanded(child: Text(t('tv_photos'), style: tvStyle(76, weight: FontWeight.w800))),
              TvFocusable(
                radius: 40,
                onTap: () => _open(null, all: true),
                child: TvPill(t('tv_all_photos'), selected: _all),
              ),
              const SizedBox(width: 20),
              TvFocusable(
                radius: 40,
                onTap: () => _photos.isEmpty ? null : openTvPhotos(context, _photos, 0, title: title, slideshow: true),
                child: TvPill(t('tv_slideshow'), icon: Icons.play_arrow_rounded),
              ),
              if (driveAlbum != null) ...[
                const SizedBox(width: 20),
                TvFocusable(radius: 40, onTap: () => _open(driveAlbum), child: TvPill('USB', selected: _album?.drive != null)),
              ],
            ]),
          ),
        ),
        if (_albums.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t('tv_albums'), style: tvStyle(34, color: Colors.white70)),
                SizedBox(
                  height: 290,
                  child: TvRow(
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      itemCount: _albums.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 24),
                      itemBuilder: (_, i) => _AlbumCard(album: _albums[i], onTap: () => _open(_albums[i])),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 24),
            child: Text(title, style: tvStyle(34, color: Colors.white70)),
          ),
        ),
        if (!_loading && _photos.isEmpty) SliverToBoxAdapter(child: Text(t('tv_empty'), style: kTvMuted)),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(4, 0, 30, 60),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 5,
              mainAxisSpacing: 22,
              crossAxisSpacing: 22,
              childAspectRatio: 255 / 152,
            ),
            delegate: SliverChildBuilderDelegate(
              (_, i) => TvFocusable(
                radius: 20,
                onTap: () => openTvPhotos(context, _photos, i, title: title),
                child: TvPhotoImage(photo: _photos[i], size: 360),
              ),
              childCount: _photos.length,
            ),
          ),
        ),
      ],
    );
  }
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({required this.album, required this.onTap});
  final TvPhotoAlbum album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      radius: 26,
      onTap: onTap,
      child: SizedBox(
        width: 430,
        height: 236,
        child: Stack(fit: StackFit.expand, children: [
          FutureBuilder<List<TvPhoto>>(
            future: _cover(album),
            builder: (_, s) => (s.data?.isNotEmpty ?? false)
                ? TvPhotoImage(photo: s.data!.first, size: 480)
                : const _PhotoPlaceholder(),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              padding: const EdgeInsets.fromLTRB(24, 40, 24, 14),
              decoration: const BoxDecoration(
                gradient: LinearGradient(colors: [Colors.transparent, Color(0xCC12063F)], begin: Alignment.topCenter, end: Alignment.bottomCenter),
              ),
              child: Row(children: [
                Expanded(child: Text(album.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: tvStyle(30, weight: FontWeight.w700))),
                Text('${album.count}', style: tvStyle(24, color: Colors.white70)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  static final Map<String, Future<List<TvPhoto>>> _covers = {};

  static Future<List<TvPhoto>> _cover(TvPhotoAlbum a) =>
      _covers[a.id] ??= TvPhotoSource.photos(a, limit: 1);
}

/// Full-screen photos: ◀ ▶ previous / next, ▼ to the buttons (slideshow,
/// rotate, with music, info), Back closes. View only: no delete or edit.
Future<void> openTvPhotos(BuildContext context, List<TvPhoto> photos, int index, {required String title, bool slideshow = false}) {
  if (photos.isEmpty) return Future.value();
  return Navigator.push(
    context,
    MaterialPageRoute(
      settings: const RouteSettings(name: 'TvPhotoViewer'),
      builder: (_) => TvPhotoViewer(photos: photos, index: index, title: title, slideshow: slideshow),
    ),
  );
}

class TvPhotoViewer extends StatefulWidget {
  const TvPhotoViewer({super.key, required this.photos, required this.index, required this.title, this.slideshow = false});
  final List<TvPhoto> photos;
  final int index;
  final String title;
  final bool slideshow;

  @override
  State<TvPhotoViewer> createState() => _TvPhotoViewerState();
}

class _TvPhotoViewerState extends State<TvPhotoViewer> {
  late int _i = widget.index.clamp(0, widget.photos.length - 1);
  final FocusNode _root = FocusNode(debugLabel: 'tvPhoto');
  final FocusScopeNode _buttons = FocusScopeNode(debugLabel: 'tvPhotoButtons');
  Timer? _slide;
  Timer? _hideUi;
  bool _ui = true;
  bool _info = false;
  int _turns = 0;
  bool _music = false;

  @override
  void initState() {
    super.initState();
    if (widget.slideshow) _toggleSlideshow();
    _bumpUi();
  }

  @override
  void dispose() {
    _slide?.cancel();
    _hideUi?.cancel();
    _root.dispose();
    _buttons.dispose();
    super.dispose();
  }

  TvPhoto get _photo => widget.photos[_i];

  /// Shows the strip and buttons; during a slideshow they fade after 4 s.
  void _bumpUi() {
    _hideUi?.cancel();
    if (!_ui) setState(() => _ui = true);
    if (_slide != null) {
      _hideUi = Timer(const Duration(seconds: 4), () {
        if (mounted && _slide != null && !_buttons.hasFocus) setState(() => _ui = false);
      });
    }
  }

  void _go(int d) {
    if (widget.photos.isEmpty) return;
    setState(() {
      _i = (_i + d) % widget.photos.length;
      if (_i < 0) _i += widget.photos.length;
      _turns = 0;
    });
  }

  void _toggleSlideshow() {
    if (_slide != null) {
      _slide?.cancel();
      _slide = null;
    } else {
      _slide = Timer.periodic(Duration(seconds: TvPrefs.instance.slideSecs.value), (_) {
        if (mounted) _go(1);
      });
    }
    if (mounted) setState(() {});
    _bumpUi();
  }

  /// Plays the songs already queued in the Music player, else every song
  /// on the TV (pendrives too), shuffled.
  Future<void> _toggleMusic() async {
    final audio = GlobalAudioController();
    if (_music && audio.player.playing) {
      audio.pause();
      setState(() => _music = false);
      return;
    }
    setState(() => _music = true);
    if (audio.hasPlayedOnce.value) {
      audio.play();
      return;
    }
    final songs = TvLibrary.instance.songs..shuffle();
    if (songs.isEmpty) return;
    await audio.playUris([for (final s in songs) (uri: s.uri, title: s.name, artist: s.artist)], 0, source: 'TV');
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    _bumpUi();
    final k = e.logicalKey;
    if (_buttons.hasFocus) {
      if (k == LogicalKeyboardKey.arrowUp) {
        _root.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored; // the buttons move with ◀ ▶, OK presses
    }
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
      _go(k == LogicalKeyboardKey.arrowLeft ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter) {
      (tvFirstIn(_buttons))?.requestFocus();
      return KeyEventResult.handled;
    }
    return k == LogicalKeyboardKey.arrowUp ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => TvStrings.t(lang, k);
    final media = MediaQuery.of(context);
    final cap = (media.size.longestSide * media.devicePixelRatio).clamp(1280.0, 2560.0).round();
    final p = _photo;
    final d = p.date;
    final date = '${d.day}/${d.month}/${d.year}';
    Widget button(IconData icon, String label, VoidCallback onTap, {bool on = false}) => Padding(
          padding: const EdgeInsets.only(right: 22),
          child: TvFocusable(
            radius: 24,
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 16),
              color: on ? kTvPurple : const Color(0xCC4A2BB8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, color: on ? kTvYellow : Colors.white, size: 34),
                const SizedBox(width: 12),
                Text(label, style: tvStyle(30, weight: FontWeight.w700)),
              ]),
            ),
          ),
        );

    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _root,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Stack(fit: StackFit.expand, children: [
          RotatedBox(
            quarterTurns: _turns,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 500),
              child: TvPhotoImage(key: ValueKey(p.id), photo: p, size: cap, fit: BoxFit.contain),
            ),
          ),
          if (_ui || _info)
            TvCanvas(
              child: Stack(children: [
                const Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 260,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [Color(0xAA000000), Colors.transparent], begin: Alignment.topCenter, end: Alignment.bottomCenter),
                    ),
                  ),
                ),
                Positioned(
                  left: 88,
                  top: 60,
                  right: 600,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tvStyle(48, weight: FontWeight.w800)),
                    Text('$date · ${t('tv_of').replaceAll('{i}', '${_i + 1}').replaceAll('{n}', '${widget.photos.length}')}',
                        style: tvStyle(26, color: Colors.white70)),
                  ]),
                ),
                if (_slide != null)
                  Positioned(
                    right: 88,
                    top: 70,
                    child: TvPill(t('tv_slideshow_secs').replaceAll('{s}', '${TvPrefs.instance.slideSecs.value}'),
                        icon: Icons.play_arrow_rounded, color: kTvPurple),
                  ),
                if (_info)
                  Positioned(
                    right: 88,
                    top: 160,
                    child: Container(
                      width: 560,
                      padding: const EdgeInsets.all(30),
                      decoration: BoxDecoration(color: const Color(0xE6230A7A), borderRadius: BorderRadius.circular(26)),
                      child: Text(
                        [
                          p.name,
                          date,
                          if (p.width > 0) '${p.width} × ${p.height}',
                          if (p.path != null) p.path!,
                        ].join('\n'),
                        style: tvStyle(26),
                      ),
                    ),
                  ),
                if (_ui) ...[
                  // Strip of the photos around this one.
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 150,
                    height: 120,
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      for (var j = _i - 4; j <= _i + 4; j++)
                        if (j >= 0 && j < widget.photos.length)
                          Container(
                            width: j == _i ? 180 : 150,
                            height: j == _i ? 116 : 96,
                            margin: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              border: Border.all(color: j == _i ? Colors.white : Colors.transparent, width: 5),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Opacity(
                                opacity: j == _i ? 1 : 0.6,
                                child: TvPhotoImage(photo: widget.photos[j], size: 240),
                              ),
                            ),
                          ),
                    ]),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 46,
                    child: FocusScope(
                      node: _buttons,
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        button(_slide != null ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            _slide != null ? t('tv_slideshow_stop') : t('tv_slideshow'), _toggleSlideshow,
                            on: _slide != null),
                        button(Icons.rotate_right_rounded, t('tv_rotate'), () => setState(() => _turns = (_turns + 1) % 4)),
                        button(Icons.music_note_rounded, t('tv_with_music'), _toggleMusic, on: _music),
                        button(Icons.info_outline_rounded, t('tv_info'), () => setState(() => _info = !_info), on: _info),
                      ]),
                    ),
                  ),
                ],
              ]),
            ),
        ]),
      ),
    );
  }
}

import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:on_audio_query_forked/on_audio_query.dart';
import 'package:provider/provider.dart';

import '../../Billing/paywall_screen.dart';
import '../../LocalMusic/AUDIOCONTROLLER/global_audio_controller.dart';
import '../../LocalMusic/MusicLibrary/music_library_store.dart';
import '../../NotifyListeners/LanguageProvider/language_picker_sheet.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../VideoPLayer/Resume/playback_position_store.dart';
import '../series/series_repository.dart';
import 'tv_player_page.dart';
import 'tv_storage.dart';
import 'tv_ui.dart';

enum _Tab { home, videos, series, music, usb, settings }

/// The 10-foot Home for Android TV: a menu on the left, a big "Continue
/// watching" card and a "Recently added" row; everything reachable with
/// the remote's arrows and OK. Back from here leaves the app.
class TvHomePage extends StatefulWidget {
  const TvHomePage({super.key});

  @override
  State<TvHomePage> createState() => _TvHomePageState();
}

class _TvHomePageState extends State<TvHomePage> {
  _Tab _tab = _Tab.home;
  List<AssetEntity> _recent = const [];
  AssetEntity? _continue;
  StreamSubscription<TvVolume?>? _usbSub;
  TvVolume? _usbBanner;
  Timer? _bannerTimer;

  @override
  void initState() {
    super.initState();
    _load();
    _usbSub = TvStorage.instance.changes().listen((v) {
      if (!mounted) return;
      final lang = context.read<LocaleProvider>().locale.languageCode;
      if (v == null) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(TvStrings.t(lang, 'tv_usb_out'))));
        return;
      }
      setState(() => _usbBanner = v);
      _bannerTimer?.cancel();
      _bannerTimer = Timer(const Duration(seconds: 10), () {
        if (mounted) setState(() => _usbBanner = null);
      });
    });
  }

  Future<void> _load() async {
    try {
      final ps = await PhotoManager.requestPermissionExtend();
      if (!ps.hasAccess) return;
      final all = await PhotoManager.getAssetPathList(type: RequestType.video, onlyAll: true);
      if (all.isEmpty) return;
      final recent = await all.first.getAssetListRange(start: 0, end: 30);
      await PlaybackPositionStore.ensureLoaded();
      AssetEntity? cont;
      for (final a in recent) {
        if (PlaybackPositionStore.positionOf(a.id) != null) {
          cont = a;
          break;
        }
      }
      if (mounted) {
        setState(() {
          _recent = recent;
          _continue = cont;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _usbSub?.cancel();
    _bannerTimer?.cancel();
    super.dispose();
  }

  void _play(List<AssetEntity> list, int i, {bool series = false}) async {
    final items = <TvPlayItem>[];
    for (final a in list) {
      final f = await a.file;
      if (f != null) items.add(TvPlayItem(uri: f.path, title: _name(a.title), id: a.id));
    }
    if (!mounted || items.isEmpty) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: 'TvPlayerScreen'),
        builder: (_) => TvPlayerPage(items: items, index: i.clamp(0, items.length - 1), seriesMode: series),
      ),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => TvStrings.t(lang, k);
    final tabs = {
      _Tab.home: (Icons.home_rounded, t('tv_home')),
      _Tab.videos: (Icons.video_library_rounded, t('tv_videos')),
      _Tab.series: (Icons.live_tv_rounded, t('tv_series')),
      _Tab.music: (Icons.music_note_rounded, t('tv_music')),
      _Tab.usb: (Icons.usb_rounded, t('tv_usb')),
      _Tab.settings: (Icons.settings_rounded, t('tv_settings')),
    };

    return Scaffold(
      backgroundColor: kTvBg,
      body: Padding(
        padding: const EdgeInsets.all(kTvSafe),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Left menu.
            FocusTraversalGroup(
              child: SizedBox(
                width: 230,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Image.asset('assets/appblue.png', width: 40, height: 40),
                      const SizedBox(width: 10),
                      const Text('Vidnexa', style: TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                    ]),
                    const SizedBox(height: 28),
                    for (final e in tabs.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: TvFocusable(
                          autofocus: e.key == _Tab.home,
                          radius: 12,
                          onFocus: () => setState(() => _tab = e.key),
                          onTap: () => setState(() => _tab = e.key),
                          child: Container(
                            color: _tab == e.key ? kTvPurple.withValues(alpha: 0.35) : Colors.transparent,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                            child: Row(children: [
                              Icon(e.value.$1, color: Colors.white),
                              const SizedBox(width: 14),
                              Text(e.value.$2, style: kTvBody),
                            ]),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 32),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_usbBanner != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: TvFocusable(
                        autofocus: true,
                        onTap: () => setState(() {
                          _tab = _Tab.usb;
                          _usbBanner = null;
                        }),
                        child: Container(
                          color: kTvPurple,
                          padding: const EdgeInsets.all(16),
                          child: Row(children: [
                            const Icon(Icons.usb_rounded, color: Colors.white),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                t('tv_usb_in').replaceAll('{name}', _usbBanner!.name).replaceAll('{n}', '${_usbBanner!.count}'),
                                style: kTvBody,
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  Expanded(child: FocusTraversalGroup(child: _body(lang))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(String lang) {
    String t(String k) => TvStrings.t(lang, k);
    switch (_tab) {
      case _Tab.home:
        return ListView(children: [
          if (_continue != null) ...[
            Text(t('tv_continue'), style: kTvTitle),
            const SizedBox(height: 14),
            SizedBox(
              height: 260,
              child: _AssetCard(
                asset: _continue!,
                width: 460,
                onTap: () => _play(_recent, _recent.indexOf(_continue!)),
              ),
            ),
            const SizedBox(height: 28),
          ],
          Text(t('tv_recent'), style: kTvTitle),
          const SizedBox(height: 14),
          _AssetRow(assets: _recent, onTap: (i) => _play(_recent, i)),
        ]);
      case _Tab.videos:
        return _VideosGrid(onPlay: _play);
      case _Tab.series:
        return _SeriesList(onPlay: (eps, i) => _play(eps, i, series: true));
      case _Tab.usb:
        return const _UsbBrowser();
      case _Tab.settings:
        return _TvSettings(lang: lang);
      case _Tab.music:
        return const _TvMusic();
    }
  }
}

String _name(String? title) => (title ?? '').replaceFirst(RegExp(r'\.[^.]+$'), '');

class _AssetCard extends StatelessWidget {
  const _AssetCard({required this.asset, required this.onTap, this.width = 300});
  final AssetEntity asset;
  final VoidCallback onTap;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: TvFocusable(
        onTap: onTap,
        child: Stack(fit: StackFit.expand, children: [
          FutureBuilder<Uint8List?>(
            future: asset.thumbnailDataWithSize(const ThumbnailSize(640, 360)),
            builder: (_, s) => s.data == null
                ? Container(color: kTvCard)
                : Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true),
          ),
          Align(
            alignment: Alignment.bottomLeft,
            child: Container(
              width: double.infinity,
              color: Colors.black54,
              padding: const EdgeInsets.all(10),
              child: Text(_name(asset.title), maxLines: 1, overflow: TextOverflow.ellipsis, style: kTvBody),
            ),
          ),
        ]),
      ),
    );
  }
}

/// One row of big thumbnails, scrolled with ◀ ▶.
class _AssetRow extends StatelessWidget {
  const _AssetRow({required this.assets, required this.onTap});
  final List<AssetEntity> assets;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    if (assets.isEmpty) return Text(TvStrings.t(lang, 'tv_empty'), style: kTvMuted);
    return SizedBox(
      height: 190,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.symmetric(vertical: 10),
        itemCount: assets.length,
        separatorBuilder: (_, _) => const SizedBox(width: 18),
        itemBuilder: (_, i) => _AssetCard(asset: assets[i], onTap: () => onTap(i)),
      ),
    );
  }
}

class _VideosGrid extends StatefulWidget {
  const _VideosGrid({required this.onPlay});
  final void Function(List<AssetEntity>, int) onPlay;

  @override
  State<_VideosGrid> createState() => _VideosGridState();
}

class _VideosGridState extends State<_VideosGrid> {
  List<(AssetPathEntity, List<AssetEntity>)> _albums = const [];

  @override
  void initState() {
    super.initState();
    () async {
      final list = await PhotoManager.getAssetPathList(type: RequestType.video);
      final out = <(AssetPathEntity, List<AssetEntity>)>[];
      for (final a in list.take(12)) {
        out.add((a, await a.getAssetListRange(start: 0, end: 40)));
      }
      if (mounted) setState(() => _albums = out);
    }();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(children: [
      for (final (a, items) in _albums) ...[
        Text(a.name, style: kTvTitle),
        const SizedBox(height: 10),
        _AssetRow(assets: items, onTap: (i) => widget.onPlay(items, i)),
        const SizedBox(height: 22),
      ],
    ]);
  }
}

class _SeriesList extends StatelessWidget {
  const _SeriesList({required this.onPlay});
  final void Function(List<AssetEntity>, int) onPlay;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Series>>(
      future: SeriesRepository.instance.load(),
      builder: (_, s) {
        final list = s.data ?? const <Series>[];
        return ListView(children: [
          for (final series in list) ...[
            Text(series.name, style: kTvTitle),
            const SizedBox(height: 10),
            _AssetRow(
              assets: [for (final e in series.episodes) e.asset],
              onTap: (i) => onPlay([for (final e in series.episodes) e.asset], i),
            ),
            const SizedBox(height: 22),
          ],
        ]);
      },
    );
  }
}

/// "USB / Folders": a card per storage (TV storage, each drive), then its
/// video folders, then the videos.
class _UsbBrowser extends StatefulWidget {
  const _UsbBrowser();

  @override
  State<_UsbBrowser> createState() => _UsbBrowserState();
}

class _UsbBrowserState extends State<_UsbBrowser> {
  List<TvVolume> _volumes = const [];
  TvVolume? _volume;
  List<TvFolder> _folders = const [];
  TvFolder? _folder;
  List<TvVideo> _videos = const [];

  @override
  void initState() {
    super.initState();
    TvStorage.instance.volumes().then((v) => mounted ? setState(() => _volumes = v) : null);
  }

  Future<void> _openVolume(TvVolume v) async {
    final f = await TvStorage.instance.folders(v.volume);
    if (mounted) {
      setState(() {
        _volume = v;
        _folders = f;
        _folder = null;
      });
    }
  }

  Future<void> _openFolder(TvFolder f) async {
    final v = await TvStorage.instance.videos(_volume!.volume, bucket: f.bucket);
    if (mounted) {
      setState(() {
        _folder = f;
        _videos = v;
      });
    }
  }

  Widget _tile(String title, String sub, IconData icon, VoidCallback onTap, {bool autofocus = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TvFocusable(
          autofocus: autofocus,
          onTap: onTap,
          child: Container(
            color: kTvCard,
            padding: const EdgeInsets.all(18),
            child: Row(children: [
              Icon(icon, color: Colors.white, size: 32),
              const SizedBox(width: 16),
              Expanded(child: Text(title, style: kTvBody)),
              Text(sub, style: kTvMuted),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => TvStrings.t(lang, k);
    String n(int c) => t('tv_videos_n').replaceAll('{n}', '$c');

    return PopScope(
      // Back goes up one level (videos → folders → drives).
      canPop: _volume == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() => _folder != null ? _folder = null : _volume = null);
      },
      child: ListView(children: [
        if (_volume == null)
          for (final (i, v) in _volumes.indexed)
            _tile(v.removable ? v.name : t('tv_storage_tv'), n(v.count),
                v.removable ? Icons.usb_rounded : Icons.tv_rounded, () => _openVolume(v), autofocus: i == 0)
        else if (_folder == null)
          for (final (i, f) in _folders.indexed)
            _tile(f.name, n(f.count), Icons.folder_rounded, () => _openFolder(f), autofocus: i == 0)
        else
          for (final (i, v) in _videos.indexed)
            _tile(v.title, vxTimeTv(v.duration), Icons.play_circle_rounded, () {
              Navigator.push(context, MaterialPageRoute(
                settings: const RouteSettings(name: 'TvPlayerScreen'),
                builder: (_) => TvPlayerPage(
                  items: [for (final x in _videos) TvPlayItem(uri: x.uri, title: x.title, id: x.id)],
                  index: i,
                ),
              ));
            }, autofocus: i == 0),
      ]),
    );
  }
}

class _TvSettings extends StatelessWidget {
  const _TvSettings({required this.lang});
  final String lang;

  @override
  Widget build(BuildContext context) {
    String t(String k) => TvStrings.t(lang, k);
    Widget row(IconData i, String label, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TvFocusable(
            onTap: onTap,
            child: Container(
              color: kTvCard,
              padding: const EdgeInsets.all(18),
              child: Row(children: [Icon(i, color: Colors.white), const SizedBox(width: 16), Text(label, style: kTvBody)]),
            ),
          ),
        );
    return ListView(children: [
      row(Icons.language_rounded, t('tv_language'), () => showLanguagePickerSheet(context)),
      row(Icons.workspace_premium_rounded, t('tv_premium'), () => PaywallScreen.show(context)),
      FutureBuilder<PackageInfo>(
        future: PackageInfo.fromPlatform(),
        builder: (_, s) => row(Icons.info_outline_rounded, '${t('tv_about')} · v${s.data?.version ?? ''}', () {}),
      ),
    ]);
  }
}

/// Songs on the TV: OK plays from that song on (the queue goes on with
/// the rest).
class _TvMusic extends StatelessWidget {
  const _TvMusic();

  @override
  Widget build(BuildContext context) {
    final store = MusicLibraryStore.instance;
    store.ensureSongs();
    return ValueListenableBuilder<List<SongModel>?>(
      valueListenable: store.songs,
      builder: (_, all, _) => _list(all ?? const []),
    );
  }

  Widget _list(List<SongModel> songs) {
    return ListView.builder(
        itemCount: songs.length,
        itemBuilder: (_, i) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TvFocusable(
            autofocus: i == 0,
            onTap: () => GlobalAudioController().playSongs(songs, i, source: 'TV'),
            child: Container(
              color: kTvCard,
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                const Icon(Icons.music_note_rounded, color: Colors.white),
                const SizedBox(width: 14),
                Expanded(child: Text(songs[i].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: kTvBody)),
                Text(songs[i].artist ?? '', style: kTvMuted),
              ]),
            ),
          ),
        ),
    );
  }
}

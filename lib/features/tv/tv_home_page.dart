import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';

import '../../Home/HomeScreen/hidden_folders.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../Utils/asset_file.dart';
import '../../VideoPLayer/4kPlayer/4k_player.dart';
import '../../VideoPLayer/Resume/playback_position_store.dart';
import '../../VideoPLayer/Resume/watch_history.dart';
import 'tv_home_tab.dart';
import 'tv_library.dart';
import 'tv_music.dart';
import 'tv_photos.dart';
import 'tv_prefs.dart';
import 'tv_settings.dart';
import 'tv_storage.dart';
import 'tv_usb.dart';
import 'tv_ui.dart';

enum TvTab { home, videos, series, photos, music, usb, settings }

/// The 10-foot Home for Android TV: a menu on the left and the open tab on
/// the right, laid out on the design canvas. Everything works with the
/// remote's arrows, OK and Back: Back inside a tab goes to the menu, Back on
/// the menu goes Home, then leaves the app.
///
/// Every tab reads the same [TvLibrary] — MediaStore plus a walk of each
/// USB drive — so a pendrive's videos, songs and photos show up everywhere.
class TvHomePage extends StatefulWidget {
  const TvHomePage({super.key});

  @override
  State<TvHomePage> createState() => _TvHomePageState();
}

class _TvHomePageState extends State<TvHomePage> {
  TvTab _tab = TvTab.home;
  StreamSubscription<TvVolume?>? _usbSub;
  final FocusScopeNode _menu = FocusScopeNode(debugLabel: 'tvMenu');
  final FocusScopeNode _area = FocusScopeNode(debugLabel: 'tvArea');
  final Map<TvTab, FocusNode> _menuNodes = {for (final t in TvTab.values) t: FocusNode(debugLabel: 'tvMenu.${t.name}')};

  TvLibrary get _lib => TvLibrary.instance;

  /// The Home card may take focus once, while the app is just opening.
  bool _startFocus = true;

  bool _takeStartFocus() {
    final r = _startFocus;
    _startFocus = false;
    return r;
  }

  @override
  void initState() {
    super.initState();
    _lib.addListener(_onLibrary);
    _start();
    _usbSub = TvStorage.instance.changes().listen((v) async {
      if (!mounted) return;
      final lang = context.read<LocaleProvider>().locale.languageCode;
      // Every tab reads the library: re-scan on any drive change.
      _lib.onStorageChanged();
      if (v == null) {
        tvToast(context, TvStrings.t(lang, 'tv_usb_out'));
        return;
      }
      // Count from the merged library (the drive itself is walked), not
      // from MediaStore, which may not have indexed it yet.
      await _lib.refresh();
      if (!mounted) return;
      final root = _lib.drives.where((r) => r.label == v.name).firstOrNull;
      final count = root == null ? v.count : _lib.videoCountOn(root.path);
      tvToast(context, TvStrings.t(lang, 'tv_usb_in').replaceAll('{name}', v.name).replaceAll('{n}', '$count'));
      if (TvPrefs.instance.openUsb.value) _select(TvTab.usb, focusMenu: true);
    });
  }

  Future<void> _start() async {
    try {
      // Media read access first: without it MediaStore returns nothing and
      // the USB walk only sees what scoped storage lets through.
      await PhotoManager.requestPermissionExtend();
    } catch (_) {}
    await Future.wait([
      PlaybackPositionStore.ensureLoaded(),
      WatchHistory.ensureLoaded(),
      HiddenFolders.load(),
      TvPrefs.instance.load(),
    ]);
    _lib.ensureLoaded();
    if (mounted) setState(() {});
  }

  void _onLibrary() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _lib.removeListener(_onLibrary);
    _usbSub?.cancel();
    _menu.dispose();
    _area.dispose();
    for (final n in _menuNodes.values) {
      n.dispose();
    }
    TvBack.handler = null;
    super.dispose();
  }

  void _select(TvTab t, {bool focusMenu = false}) {
    if (_tab != t) {
      TvBack.handler = null;
      _startFocus = false;
      setState(() => _tab = t);
    }
    if (focusMenu) _menuNodes[t]!.requestFocus();
  }

  /// Into the open tab: the item it had focused last, else its first one.
  void _focusArea() {
    if (_area.focusedChild != null) {
      // Follows the remembered chain down (a row keeps its own card).
      _area.requestFocus();
      return;
    }
    // A row scope remembers its own card.
    final first = tvFirstIn(_area);
    final row = first?.nearestScope;
    ((row != null && row != _area ? row.focusedChild : null) ?? first)?.requestFocus();
  }

  KeyEventResult _onMenuKey(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowRight) {
      _focusArea();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
      FocusManager.instance.primaryFocus
          ?.focusInDirection(k == LogicalKeyboardKey.arrowUp ? TraversalDirection.up : TraversalDirection.down);
      return KeyEventResult.handled;
    }
    return k == LogicalKeyboardKey.arrowLeft ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  void _onBack() {
    if (_area.hasFocus) {
      if (TvBack.handler?.call() ?? false) return;
      _menuNodes[_tab]!.requestFocus();
      return;
    }
    if (_tab != TvTab.home) {
      _select(TvTab.home, focusMenu: true);
      return;
    }
    SystemNavigator.pop();
  }

  /// Plays in the phone's own video player (every feature: subtitles, audio
  /// track, speed, EQ, A-B, sleep, filters, bookmarks, Skip Intro…), which
  /// on a TV is driven by the remote. USB-only files go in as `file:` assets.
  Future<void> _play(List<TvMedia> list, int i, {bool series = false}) async {
    final videos = [
      for (final m in list)
        videoAssetFor(id: m.id, title: m.title, duration: m.duration, modifiedSeconds: m.modified ~/ 1000),
    ];
    if (!mounted || videos.isEmpty) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: 'VideoPlayerScreen'),
        builder: (_) => FullScreenVideoPlayerFixed(
          videos: videos,
          initialIndex: i.clamp(0, videos.length - 1),
          seriesMode: series,
        ),
      ),
    );
    // Resume points changed: redraw "Continue watching".
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => TvStrings.t(lang, k);
    const icons = {
      TvTab.home: Icons.home_outlined,
      TvTab.videos: Icons.videocam_outlined,
      TvTab.series: Icons.live_tv_outlined,
      TvTab.photos: Icons.photo_outlined,
      TvTab.music: Icons.music_note_outlined,
      TvTab.usb: Icons.usb_rounded,
      TvTab.settings: Icons.settings_outlined,
    };
    final drives = _lib.drives;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        backgroundColor: kTvBg,
        body: TvBackground(
          child: TvCanvas(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(52, 60, 50, 40),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // Left menu.
                SizedBox(
                  width: 386,
                  child: FocusScope(
                    node: _menu,
                    onKeyEvent: _onMenuKey,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Container(
                          width: 80,
                          height: 80,
                          decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF5B21E6)),
                          child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 58),
                        ),
                        const SizedBox(width: 20),
                        Text('Vidnexa', style: tvStyle(58, weight: FontWeight.w800)),
                      ]),
                      const SizedBox(height: 40),
                      for (final e in icons.entries)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: TvFocusable(
                            focusNode: _menuNodes[e.key],
                            autofocus: e.key == TvTab.home,
                            radius: 24,
                            scale: 1.03,
                            onFocus: () => _select(e.key),
                            onTap: () {
                              _select(e.key);
                              _focusArea();
                            },
                            child: Container(
                              color: _tab == e.key ? kTvPurple : Colors.transparent,
                              padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 15),
                              child: Row(children: [
                                Icon(e.value, color: Colors.white, size: 42),
                                const SizedBox(width: 26),
                                Expanded(child: Text(t('tv_${e.key.name}'), maxLines: 1, style: tvStyle(34))),
                                if (e.key == TvTab.photos)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                    decoration: BoxDecoration(color: kTvYellow, borderRadius: BorderRadius.circular(10)),
                                    child: Text(t('tv_new'), style: tvStyle(18, weight: FontWeight.w800, color: const Color(0xFF3A2000))),
                                  ),
                              ]),
                            ),
                          ),
                        ),
                      const Spacer(),
                      if (drives.isNotEmpty)
                        TvFocusable(
                          radius: 22,
                          scale: 1.03,
                          onTap: () {
                            _select(TvTab.usb, focusMenu: true);
                            _focusArea();
                          },
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
                            decoration: BoxDecoration(
                              color: const Color(0xFF3A2266),
                              border: Border.all(color: const Color(0xFF7A5A3A), width: 2),
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Text(
                              t('tv_usb_menu').replaceAll('{n}', '${_lib.driveVideoCount}'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tvStyle(24, color: kTvYellow),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ),
                const SizedBox(width: 44),
                // The open tab.
                Expanded(
                  child: ClipRect(
                    child: FocusScope(
                      node: _area,
                      onKeyEvent: (_, e) => tvAreaKey(_area, e, onLeftEdge: () => _menuNodes[_tab]!.requestFocus()),
                      child: KeyedSubtree(key: ValueKey(_tab), child: _body(lang)),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// Spinner while the first scan runs; "nothing here" only after it.
  Widget? _scanning(String lang) {
    if (_lib.loadedOnce && !_lib.loading) return null;
    if (_lib.items.isNotEmpty) return null;
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(width: 80, height: 80, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 6)),
        const SizedBox(height: 30),
        Text(TvStrings.t(lang, 'tv_scanning'), style: kTvMuted),
      ]),
    );
  }

  Widget _body(String lang) {
    if (_tab != TvTab.settings) {
      final wait = _scanning(lang);
      if (wait != null) return wait;
    }
    switch (_tab) {
      case TvTab.home:
        return TvHomeTab(menuHome: _menuNodes[TvTab.home]!, onPlay: _play, takeStartFocus: _takeStartFocus);
      case TvTab.videos:
        return TvVideosTab(onPlay: _play);
      case TvTab.series:
        return TvSeriesTab(onPlay: _play);
      case TvTab.photos:
        return const TvPhotosTab();
      case TvTab.usb:
        return TvUsbTab(onPlay: _play);
      case TvTab.settings:
        return const TvSettingsTab();
      case TvTab.music:
        return const TvMusicTab();
    }
  }
}

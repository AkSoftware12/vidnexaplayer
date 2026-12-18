import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';

import 'package:videoplayer/Home/HomeBottomnavigation/home_bottomNavigation.dart';
import 'package:videoplayer/LocalMusic/AudioServiceInit/audio_service_init.dart';
import 'package:videoplayer/LockScreen/LockScreen/lock_screen.dart';
import 'package:videoplayer/NotifyListeners/LanguageProvider/language_provider.dart';
import 'package:videoplayer/Utils/pm_filter.dart';
import 'package:videoplayer/VideoPLayer/4kPlayer/4k_player.dart';
import 'package:videoplayer/VideoPLayer/Resume/playback_position_store.dart';
import 'package:videoplayer/VideoPLayer/VideoList/video_list.dart';
import 'package:videoplayer/VideoPLayer/clean_title.dart';
import 'package:videoplayer/app_globals.dart';
import 'package:videoplayer/features/cleanup/smart_cleanup_page.dart';
import 'package:videoplayer/features/kids/kids_mode.dart';
import 'package:videoplayer/features/tv/tv_mode.dart';
import 'package:videoplayer/theme/theme_bridge.dart';

import 'home_widget_strings.dart';

/// Feeds the three home-screen widgets (android .../widgets/HomeWidgets.kt)
/// and opens what a tap on them asked for.
///
/// Battery: nothing here runs on a timer. The Music widget is redrawn when
/// the track, play/pause or a seek changes; the Continue widget when the
/// last unfinished video changes, and once when the app goes to the
/// background (so its "time left" is current). Started from
/// [VideoIntentService.markBootComplete]; does nothing on a TV.
class HomeWidgetBridge {
  HomeWidgetBridge._();

  static final HomeWidgetBridge instance = HomeWidgetBridge._();

  static const MethodChannel _channel =
      MethodChannel('com.vidnexa.videoplayer/home_widgets');

  bool _started = false;
  bool _bootComplete = false;
  bool _musicBound = false;

  LocaleProvider? _locale;
  String _lang = '';

  Timer? _musicTimer;
  String _musicStateKey = '';
  String _musicSig = '';

  Timer? _continueTimer;
  String _continueSig = '';
  String? _lastCandidate;

  // ignore: unused_field
  AppLifecycleListener? _lifecycle;

  /// Called once Home is on the navigator (and again on later boots of the
  /// same engine, which is harmless).
  void onBootComplete() {
    if (!Platform.isAndroid || TvMode.isTv) return;
    _bootComplete = true;
    _start();
    unawaited(_claimLaunch());
  }

  void _start() {
    if (_started) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'launch') await _claimLaunch();
    });
    ThemeBridge.addListener(_onTheme);
    _watchLocale();
    _bindMusic(0);
    PlaybackPositionStore.revision.addListener(() => _scheduleContinue(force: false));
    _lifecycle = AppLifecycleListener(
      onPause: () {
        _scheduleContinue(force: true, delay: Duration.zero);
        _musicSoon();
      },
    );
    _scheduleContinue(force: true);
  }

  Future<void> _invoke(String method, [Object? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } catch (e) {
      debugPrint('[widgets] $method failed: $e');
    }
  }

  // ------------------------------------------------------------ theme / text

  void _onTheme(ThemeColorsSnapshot snapshot) {
    unawaited(_invoke('setTheme', snapshot.toMap()));
  }

  void _watchLocale() {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    try {
      final provider = Provider.of<LocaleProvider>(ctx, listen: false);
      _locale = provider;
      provider.addListener(_onLocale);
    } catch (_) {}
    _onLocale();
  }

  void _onLocale() {
    final code = _locale?.locale.languageCode ?? 'en';
    if (code == _lang) return;
    _lang = code;
    unawaited(_invoke('setStrings', HomeWidgetStrings.forNative(code)));
    // "x min left" is written in the language too.
    _continueSig = '';
    _scheduleContinue(force: true);
  }

  // ------------------------------------------------------------------ music

  /// audio_service may still be starting (main.dart stops waiting for it
  /// after 3 s); retried for a while, then left alone.
  void _bindMusic(int attempt) {
    if (_musicBound) return;
    if (!AudioServiceInit.isReady) {
      if (attempt < 40) {
        Timer(const Duration(seconds: 3), () => _bindMusic(attempt + 1));
      }
      return;
    }
    _musicBound = true;
    final handler = AudioServiceInit.handler;
    handler.mediaItem.listen((_) => _musicSoon());
    handler.playbackState.listen((state) {
      // playbackState fires on every buffering tick; only these matter.
      final key = '${state.playing}|${state.processingState.index}';
      if (key == _musicStateKey) return;
      _musicStateKey = key;
      _musicSoon();
    });
    // Seeks (and auto-advance) move the progress line.
    handler.player.positionDiscontinuityStream.listen((_) => _musicSoon());
    _musicSoon();
  }

  void _musicSoon() {
    if (!_musicBound) return;
    _musicTimer?.cancel();
    _musicTimer = Timer(const Duration(milliseconds: 500), () => unawaited(_pushMusic()));
  }

  Future<void> _pushMusic() async {
    if (!AudioServiceInit.isReady) return;
    final handler = AudioServiceInit.handler;
    final item = handler.mediaItem.value;
    final state = handler.playbackState.value;
    final live = item != null &&
        handler.queue.value.isNotEmpty &&
        state.processingState != AudioProcessingState.idle;

    String? art;
    final artUri = item?.artUri;
    if (artUri != null && artUri.scheme == 'file') {
      try {
        art = artUri.toFilePath();
      } catch (_) {}
    }
    var artist = item?.artist ?? '';
    if (artist == 'Unknown' || artist == '<unknown>') artist = '';
    final position = live ? handler.player.position : Duration.zero;
    final duration = item?.duration ?? handler.player.duration ?? Duration.zero;

    final title = item?.title;
    final args = <String, Object?>{
      'live': live,
      'title': live ? title : null,
      'artist': live ? artist : null,
      'art': live ? art : null,
      'playing': live && state.playing,
      'posMs': position.inMilliseconds,
      'durMs': duration.inMilliseconds,
    };
    final sig = args.toString();
    if (sig == _musicSig) return;
    _musicSig = sig;
    await _invoke('setMusic', args);
  }

  // --------------------------------------------------------------- continue

  void _scheduleContinue({required bool force, Duration delay = const Duration(milliseconds: 1500)}) {
    _continueTimer?.cancel();
    _continueTimer = Timer(delay, () => unawaited(_pushContinue(force: force)));
  }

  /// The newest resume point that is a gallery video. Vault videos and
  /// streams are stored under a path / link, never a MediaStore id, so they
  /// can never reach the widget.
  Future<List<String>> _candidates() async {
    final ids = await PlaybackPositionStore.idsNewestFirst();
    return [
      for (final id in ids)
        if (int.tryParse(id) != null && PlaybackPositionStore.positionOf(id) != null) id,
    ];
  }

  Future<void> _pushContinue({required bool force}) async {
    try {
      final candidates = await _candidates();
      final first = candidates.isEmpty ? null : candidates.first;
      // While a video plays its position is saved every few seconds; the
      // widget only cares when the video itself changes.
      if (!force && first == _lastCandidate) return;
      _lastCandidate = first;

      for (final id in candidates.take(15)) {
        AssetEntity? asset;
        try {
          asset = await AssetEntity.fromId(id);
        } catch (_) {}
        if (asset == null || asset.type != AssetType.video) continue;
        if (!await asset.exists) continue;
        final position = PlaybackPositionStore.positionOf(id);
        if (position == null) continue;

        final total = Duration(seconds: asset.duration);
        final progress = PlaybackPositionStore.progressOf(id, fallbackDuration: total) ?? 0.0;
        final left = total > position ? total - position : Duration.zero;
        final lang = _lang.isEmpty ? 'en' : _lang;
        final title = cleanTitle(asset.title ?? '');
        final leftText = HomeWidgetStrings.timeLeft(lang, left);
        final sig = '$id|$title|$leftText|${(progress * 100).round()}';
        if (sig == _continueSig) return;
        final thumb = await _thumbFile(asset);
        _continueSig = sig;
        await _invoke('setContinue', <String, Object?>{
          'id': id,
          'title': title.isEmpty ? (asset.title ?? '') : title,
          'thumb': thumb,
          'left': leftText,
          'progress': progress,
        });
        return;
      }

      if (_continueSig == 'none') return;
      _continueSig = 'none';
      await _invoke('setContinue', <String, Object?>{'id': null});
    } catch (e) {
      debugPrint('[widgets] continue failed: $e');
    }
  }

  /// The video's thumbnail as a JPEG in app storage, where the widget can
  /// read it (same photo_manager call the Home "Continue watching" row and
  /// VideoThumb use). One file per video; older ones are removed.
  Future<String?> _thumbFile(AssetEntity asset) async {
    try {
      final dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'home_widgets'));
      if (!await dir.exists()) await dir.create(recursive: true);
      final file = File(p.join(dir.path, 'continue_${asset.id}.jpg'));
      if (await file.exists()) return file.path;
      final bytes = await asset.thumbnailDataWithSize(const ThumbnailSize(480, 270), quality: 80);
      if (bytes == null || bytes.isEmpty) return null;
      await for (final old in dir.list()) {
        if (old is File && p.basename(old.path).startsWith('continue_')) {
          try {
            await old.delete();
          } catch (_) {}
        }
      }
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (e) {
      debugPrint('[widgets] thumbnail failed: $e');
      return null;
    }
  }

  // ----------------------------------------------------------------- launch

  Future<void> _claimLaunch() async {
    if (!_bootComplete) return;
    Map<String, dynamic>? launch;
    try {
      launch = await _channel.invokeMapMethod<String, dynamic>('takeLaunch');
    } catch (_) {
      return;
    }
    if (launch == null) return;
    await _run(launch['target'] as String?, launch['id'] as String?);
  }

  Future<void> _run(String? target, String? id) async {
    // Kids Mode: a widget must not lead a child out of the kids screen.
    if (TvMode.isTv || KidsMode.instance.active.value) return;
    // Let Home (just pushed on a cold start) build first.
    await WidgetsBinding.instance.endOfFrame;
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    nav.popUntil((route) => route.isFirst);

    switch (target) {
      case 'continue':
        await _openContinue(nav, id);
      case 'videos':
        await _openVideos(nav);
      case 'music':
        _openMusic(nav);
      case 'vault':
        // The vault screen asks for the PIN / fingerprint itself.
        unawaited(nav.push(_route('VaultScreen', const VaultScreen())));
      case 'cleanup':
        unawaited(nav.push(_route('SmartCleanupScreen', const SmartCleanupPage())));
    }
  }

  MaterialPageRoute<void> _route(String name, Widget page) => MaterialPageRoute<void>(
        settings: RouteSettings(name: name),
        builder: (_) => page,
      );

  Future<void> _openContinue(NavigatorState nav, String? id) async {
    AssetEntity? asset;
    if (id != null && int.tryParse(id) != null) {
      try {
        asset = await AssetEntity.fromId(id);
      } catch (_) {}
    }
    if (asset == null) {
      await _openVideos(nav);
      return;
    }
    final video = asset;
    unawaited(nav.push(_route(
      'VideoPlayerScreen',
      FullScreenVideoPlayerFixed(videos: [video], initialIndex: 0, resumeWithoutAsking: true),
    )));
  }

  /// All Videos, the same screen as Home's "All Videos" square.
  Future<void> _openVideos(NavigatorState nav) async {
    AssetPathEntity? all;
    try {
      final ps = await PhotoManager.getPermissionState(
        requestOption: const PermissionRequestOption(
          androidPermission: AndroidPermission(type: RequestType.video, mediaLocation: false),
        ),
      );
      // Without access Home already shows its permission card.
      if (!ps.hasAccess) return;
      final albums = await PhotoManager.getAssetPathList(
        type: RequestType.video,
        filterOption: await PmFilter.option(),
      );
      for (final album in albums) {
        if (album.isAll) {
          all = album;
          break;
        }
      }
      all ??= albums.isEmpty ? null : albums.first;
    } catch (e) {
      debugPrint('[widgets] albums failed: $e');
    }
    final album = all;
    if (album == null) return;
    unawaited(nav.push(_route(
      'AllVideosScreen',
      VideoFolderScreen(folderName: 'All Videos', videos: album),
    )));
  }

  /// Switches the bottom bar to Music; if Home's bar is not found (Kids /
  /// onboarding root), opens Home on the Music tab like the app's own
  /// fallback does.
  void _openMusic(NavigatorState nav) {
    BuildContext? inside;
    void visit(Element element) {
      if (inside != null) return;
      if (element.widget is HomeBottomNavigation) {
        element.visitChildElements((child) => inside ??= child);
        return;
      }
      element.visitChildElements(visit);
    }

    try {
      nav.context.visitChildElements(visit);
    } catch (_) {}
    final ctx = inside;
    if (ctx != null && HomeBottomNavigation.goToTab(ctx, HomeBottomNavigation.musicTab)) return;
    unawaited(nav.push(_route(
      'OfflineMusicScreen',
      const HomeBottomNavigation(bottomIndex: HomeBottomNavigation.musicTab),
    )));
  }
}

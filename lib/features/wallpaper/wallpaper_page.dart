import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../VideoPLayer/4kPlayer/Extras/media_tools.dart';
import '../../VideoPLayer/4kPlayer/Extras/vx_ui.dart';
import '../../VideoPLayer/safe_player_dispose.dart';
import '../../VideoPLayer/live_video_players.dart';
import '../../ads/ads_manager.dart';
import 'wallpaper_range.dart';

class WallStrings {
  static const Map<String, Map<String, String>> _values = {
    'en': {
      'lw_menu': 'Make Live Wallpaper',
      'lw_title': 'Live Wallpaper',
      'lw_part': 'Part of the video',
      'lw_hint': 'Drag the yellow frame; drag its right edge to change the length (5–30 s)',
      'lw_secs': '{n} sec',
      'lw_where': 'Set on',
      'lw_home': 'Home screen',
      'lw_lock': 'Lock screen',
      'lw_both': 'Both',
      'lw_lock_note': 'Android shows its own screen next; where it offers "Home and lock screen", pick that.',
      'lw_lock_unsupported':
          'This phone sets live wallpapers on the home screen; some phones don\'t allow a moving lock screen.',
      'lw_set': 'Set wallpaper',
      'lw_working': 'Making the wallpaper…',
      'lw_failed': 'Something went wrong. Please try again.',
      'lw_cancel': 'Cancel',
      'lw_no_picker': 'This phone does not support live wallpapers.',
    },
    'hi': {
      'lw_menu': 'Live Wallpaper बनाएँ',
      'lw_title': 'Live Wallpaper',
      'lw_part': 'Video का हिस्सा',
      'lw_hint': 'पीला frame खींचें; लंबाई बदलने के लिए उसका दायाँ किनारा खींचें (5–30 सेकंड)',
      'lw_secs': '{n} सेकंड',
      'lw_where': 'कहाँ लगाएँ',
      'lw_home': 'Home screen',
      'lw_lock': 'Lock screen',
      'lw_both': 'दोनों',
      'lw_lock_note': 'आगे Android अपनी screen दिखाएगा; वहाँ "Home and lock screen" मिले तो वही चुनें।',
      'lw_lock_unsupported':
          'इस phone में live wallpaper Home screen पर लगता है; कुछ phones lock screen पर चलता wallpaper नहीं लगाने देते।',
      'lw_set': 'Wallpaper लगाएँ',
      'lw_working': 'Wallpaper बन रहा है…',
      'lw_failed': 'कुछ गड़बड़ हुई। फिर से कोशिश करें।',
      'lw_cancel': 'रद्द करें',
      'lw_no_picker': 'यह phone live wallpaper support नहीं करता।',
    },
  };

  static String t(String lang, String key) => _values[lang]?[key] ?? _values['en']![key] ?? key;
  static Iterable<String> get keys => _values['en']!.keys;
  static bool hasHindi(String key) => _values['hi']!.containsKey(key);
}

Future<void> openLiveWallpaper(BuildContext context, {required String path, Duration from = Duration.zero}) =>
    Navigator.push(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: 'LiveWallpaperScreen'),
        builder: (_) => LiveWallpaperPage(path: path, from: from),
      ),
    );

/// Turns 5–30 s of a video into the phone's moving wallpaper: a silent,
/// at most 1080p MP4 in the app's own storage, looped by
/// VideoWallpaperService.
class LiveWallpaperPage extends StatefulWidget {
  const LiveWallpaperPage({super.key, required this.path, this.from = Duration.zero});

  final String path;
  final Duration from;

  @override
  State<LiveWallpaperPage> createState() => _LiveWallpaperPageState();
}

class _LiveWallpaperPageState extends State<LiveWallpaperPage> {
  static const _wall = MethodChannel('com.vidnexa.videoplayer/media_tools');

  late final Player _player = LiveVideoPlayers.track(Player());
  late final VideoController _controller = VideoController(_player);
  StreamSubscription<Duration>? _posSub;
  Duration _total = Duration.zero;
  WallRange _range = const WallRange(Duration.zero, kWallDefault);
  List<Uint8List> _strip = const [];
  WallTarget _target = WallTarget.both;
  bool _busy = false;

  String get _lang => context.read<LocaleProvider>().locale.languageCode;

  @override
  void initState() {
    super.initState();
    _player.setVolume(0);
    _player.setPlaylistMode(PlaylistMode.none);
    _player.open(Media(widget.path), play: false);
    _player.stream.duration.listen((d) {
      if (d > Duration.zero && _total == Duration.zero && mounted) {
        setState(() {
          _total = d;
          _range = initialRange(d, from: widget.from);
        });
        _loop();
      }
    });
    // The preview loops inside the chosen part.
    _posSub = _player.stream.position.listen((p) {
      if (_total > Duration.zero && (p >= _range.end || p < _range.start - const Duration(seconds: 1))) {
        _player.seek(_range.start);
      }
    });
    MediaTools.instance
        .frames(widget.path, count: 10, width: 120)
        .then((f) => mounted ? setState(() => _strip = f) : null)
        .catchError((_) => null);
  }

  Future<void> _loop() async {
    await _player.seek(_range.start);
    await _player.play();
  }

  @override
  void dispose() {
    _posSub?.cancel();
    disposePlayerSafely(_player);
    super.dispose();
  }

  void _setRange(WallRange r) {
    final moved = r.start != _range.start;
    setState(() => _range = r);
    if (moved) _player.seek(r.start);
  }

  Future<void> _apply() async {
    final lang = _lang;
    String t(String k) => WallStrings.t(lang, k);
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/wallpaper');
    await dir.create(recursive: true);
    final tmp = '${dir.path}/next.mp4';
    if (!mounted) return;
    setState(() => _busy = true);
    var cancelled = false;
    final dialog = showVxProgress(
      context,
      title: t('lw_working'),
      progress: MediaTools.instance.progress,
      cancelLabel: t('lw_cancel'),
      onCancel: () {
        cancelled = true;
        MediaTools.instance.cancel();
        Navigator.of(context, rootNavigator: true).pop();
      },
    );
    try {
      await MediaTools.instance.export(
        path: widget.path,
        out: tmp,
        start: _range.start,
        end: _range.end,
        removeAudio: true,
        shortSide: 1080,
      );
    } catch (_) {
      if (!cancelled) _toast(t('lw_failed'));
      cancelled = true;
    } finally {
      if (!cancelled && mounted) Navigator.of(context, rootNavigator: true).pop();
      await dialog;
      if (mounted) setState(() => _busy = false);
    }
    if (cancelled) {
      try {
        await File(tmp).delete();
      } catch (_) {}
      return;
    }
    // Swapped in one step, so the running wallpaper never reads half a file.
    await File(tmp).rename('${dir.path}/current.mp4');
    AdsManager.skipNextAppOpen();
    final ok = await _wall.invokeMethod<bool>('setLiveWallpaper') ?? false;
    if (!ok) {
      _toast(t('lw_no_picker'));
    } else if (_target != WallTarget.home) {
      _toast(t('lw_lock_note'));
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 5)));
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => WallStrings.t(lang, k);
    return Scaffold(
      backgroundColor: VxColors.bg,
      appBar: AppBar(
        backgroundColor: VxColors.bg,
        foregroundColor: Colors.white,
        title: Text(t('lw_title'), style: const TextStyle(fontFamily: 'Poppins')),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: Center(child: _PhonePreview(controller: _controller))),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(t('lw_part'),
                          style: const TextStyle(
                              fontFamily: 'Poppins', color: Colors.white, fontWeight: FontWeight.w700)),
                      const Spacer(),
                      Text(
                        '${vxTime(_range.start)} · ${t('lw_secs').replaceAll('{n}', '${_range.length.inSeconds}')}',
                        style: const TextStyle(fontFamily: 'Poppins', color: Color(0xFFFBBF24)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _Strip(
                    frames: _strip,
                    total: _total,
                    range: _range,
                    onMove: (d) => _setRange(moveRange(_range, d, _total)),
                    onResize: (d) => _setRange(resizeRange(_range, d, _total)),
                  ),
                  const SizedBox(height: 4),
                  Text(t('lw_hint'),
                      style: const TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 11.5)),
                  const SizedBox(height: 12),
                  VxLabel(t('lw_where')),
                  VxSegmented<WallTarget>(
                    values: WallTarget.values,
                    selected: _target,
                    label: (w) => t(switch (w) {
                      WallTarget.home => 'lw_home',
                      WallTarget.lock => 'lw_lock',
                      WallTarget.both => 'lw_both',
                    }),
                    onChanged: (w) => setState(() => _target = w),
                  ),
                  if (_target != WallTarget.home)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(t('lw_lock_unsupported'),
                          style: const TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 11)),
                    ),
                  const SizedBox(height: 12),
                  VxPrimaryButton(
                    icon: Icons.wallpaper_rounded,
                    label: t('lw_set'),
                    onPressed: _busy || _total == Duration.zero ? null : _apply,
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A phone outline with a fake clock and app-icon boxes over the looping
/// video, to show roughly how it will look.
class _PhonePreview extends StatelessWidget {
  const _PhonePreview({required this.controller});
  final VideoController controller;

  @override
  Widget build(BuildContext context) {
    final now = TimeOfDay.now();
    return AspectRatio(
      aspectRatio: 9 / 19.5,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: Colors.white24, width: 6),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Video(controller: controller, controls: null, fit: BoxFit.cover, fill: Colors.black),
              Align(
                alignment: const Alignment(0, -0.6),
                child: Text(
                  '${now.hourOfPeriod == 0 ? 12 : now.hourOfPeriod}:${now.minute.toString().padLeft(2, '0')}',
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    color: Colors.white,
                    fontSize: 40,
                    fontWeight: FontWeight.w300,
                    shadows: [Shadow(blurRadius: 8)],
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (var i = 0; i < 4; i++)
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Thumbnails with a draggable yellow frame; its right edge changes the
/// length.
class _Strip extends StatelessWidget {
  const _Strip({
    required this.frames,
    required this.total,
    required this.range,
    required this.onMove,
    required this.onResize,
  });

  final List<Uint8List> frames;
  final Duration total;
  final WallRange range;
  final ValueChanged<double> onMove;
  final ValueChanged<double> onResize;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (_, c) {
      final w = c.maxWidth;
      final ms = total.inMilliseconds;
      final left = ms == 0 ? 0.0 : w * range.start.inMilliseconds / ms;
      final width = ms == 0 ? w : w * range.length.inMilliseconds / ms;
      return SizedBox(
        height: 56,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Row(
                  children: frames.isEmpty
                      ? [Expanded(child: Container(color: VxColors.cardHi))]
                      : [for (final f in frames) Expanded(child: Image.memory(f, fit: BoxFit.cover, height: 56))],
                ),
              ),
            ),
            Positioned(
              left: left,
              width: width.clamp(12.0, w),
              top: 0,
              bottom: 0,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragUpdate: (d) => onMove(d.delta.dx / w),
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFFFBBF24), width: 3),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.centerRight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (d) => onResize(d.delta.dx / w),
                    child: Container(
                      width: 14,
                      color: const Color(0xFFFBBF24),
                      child: const Icon(Icons.drag_indicator_rounded, size: 14, color: Colors.black),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
}

/// "NEW" on the Live Wallpaper menu entries for 14 days from first sight.
class WallpaperNewBadge {
  WallpaperNewBadge._();
  static const _key = 'live_wallpaper_new_since';
  static bool _show = true;
  static bool _loaded = false;

  static bool get show {
    if (!_loaded) {
      _loaded = true;
      SharedPreferences.getInstance().then((p) {
        var since = p.getInt(_key);
        if (since == null) {
          since = DateTime.now().millisecondsSinceEpoch;
          p.setInt(_key, since);
        }
        _show = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(since)) < const Duration(days: 14);
      }).catchError((_) {});
    }
    return _show;
  }
}

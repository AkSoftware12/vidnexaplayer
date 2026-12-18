import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:videoplayer/ads/ads_manager.dart';

import '../../safe_player_dispose.dart';
import '../../live_video_players.dart';
import 'media_tools.dart';
import 'video_extras.dart' show VideoT;
import 'vx_ui.dart';

enum ClipFormat { video, gif }

/// GIF limits: past this it gets too large to share and slow to encode on
/// the phone.
const Duration _maxGif = Duration(seconds: 15);
const int _gifFps = 10;
const int _gifWidth = 360;

/// Encodes JPEG frames into a looping GIF. Runs in a background isolate.
Uint8List _encodeGif(List<Uint8List> jpegs) {
  final enc = img.GifEncoder(delay: 100 ~/ _gifFps, repeat: 0, samplingFactor: 20);
  for (final j in jpegs) {
    final frame = img.decodeJpg(j);
    if (frame != null) enc.addFrame(frame, duration: 100 ~/ _gifFps);
  }
  return enc.finish() ?? Uint8List(0);
}

/// "Create clip": pick part of the video with two handles on a frame strip
/// and save it as a video clip (480p / 720p / 1080p, with or without sound)
/// or as a GIF.
class ClipPage extends StatefulWidget {
  const ClipPage({
    super.key,
    required this.path,
    required this.t,
    required this.duration,
    required this.initialStart,
    this.videoHeight,
  });

  final String path;
  final VideoT t;
  final Duration duration;
  final Duration initialStart;

  /// Source height; qualities above it are not offered (no upscaling).
  final int? videoHeight;

  @override
  State<ClipPage> createState() => _ClipPageState();
}

class _ClipPageState extends State<ClipPage> {
  late final Player _player = LiveVideoPlayers.track(Player());
  late final VideoController _controller = VideoController(_player);
  StreamSubscription<Duration>? _posSub;

  late Duration _start;
  late Duration _end;
  List<Uint8List> _strip = const [];
  ClipFormat _format = ClipFormat.video;
  int _quality = 720;
  bool _keepSound = true;
  bool _busy = false;

  /// Output of the last export, reused when the same settings are shared
  /// right after being saved.
  String? _lastOut;
  String? _lastSignature;

  VideoT get t => widget.t;
  int get _totalMs => widget.duration.inMilliseconds.clamp(1, 1 << 31);

  @override
  void initState() {
    super.initState();
    _start = widget.initialStart;
    if (_start >= widget.duration) _start = Duration.zero;
    _end = _start + const Duration(seconds: 12);
    if (_end > widget.duration) _end = widget.duration;

    final h = widget.videoHeight ?? 1080;
    _quality = h >= 720 ? 720 : (h >= 480 ? 480 : h);

    _player.open(Media(widget.path), play: false).then((_) async {
      await _player.seek(_start);
    }).catchError((_) {});
    // Preview loops inside the selection.
    _posSub = _player.stream.position.listen((p) {
      if (_player.state.playing && p >= _end) _player.seek(_start);
    });

    MediaTools.instance
        .frames(widget.path, count: 8, width: 120)
        .then((f) => mounted ? setState(() => _strip = f) : null)
        .catchError((_) => null);
  }

  @override
  void dispose() {
    _posSub?.cancel();
    disposePlayerSafely(_player);
    super.dispose();
  }

  Duration get _length => _end - _start;

  void _setRange(double startF, double endF) {
    var s = Duration(milliseconds: (startF * _totalMs).round());
    var e = Duration(milliseconds: (endF * _totalMs).round());
    const minLen = Duration(seconds: 1);
    if (e - s < minLen) {
      if (startF != _start.inMilliseconds / _totalMs) {
        s = e - minLen;
      } else {
        e = s + minLen;
      }
    }
    if (_format == ClipFormat.gif && e - s > _maxGif) {
      if (startF != _start.inMilliseconds / _totalMs) {
        s = e - _maxGif;
      } else {
        e = s + _maxGif;
      }
    }
    setState(() {
      _start = s < Duration.zero ? Duration.zero : s;
      _end = e > widget.duration ? widget.duration : e;
    });
  }

  String get _signature => '$_format|$_quality|$_keepSound|${_start.inMilliseconds}|${_end.inMilliseconds}';

  Future<String?> _render() async {
    if (_lastOut != null && _lastSignature == _signature && File(_lastOut!).existsSync()) {
      return _lastOut;
    }
    final dir = '${(await getTemporaryDirectory()).path}/clips';
    await Directory(dir).create(recursive: true);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    if (!mounted) return null;
    setState(() => _busy = true);
    try {
      if (_format == ClipFormat.video) {
        final out = '$dir/Vidnexa_clip_$stamp.mp4';
        var cancelled = false;
        final dialog = showVxProgress(
          context,
          title: t('clip_working'),
          progress: MediaTools.instance.progress,
          cancelLabel: t('common_cancel'),
          onCancel: () {
            cancelled = true;
            MediaTools.instance.cancel();
            Navigator.of(context, rootNavigator: true).pop();
          },
        );
        try {
          await MediaTools.instance.export(
            path: widget.path,
            out: out,
            start: _start,
            end: _end,
            height: (widget.videoHeight ?? 99999) > _quality ? _quality : null,
            removeAudio: !_keepSound,
          );
        } finally {
          if (!cancelled && mounted) Navigator.of(context, rootNavigator: true).pop();
          await dialog;
        }
        if (cancelled) return null;
        _lastOut = out;
      } else {
        final count = (_length.inMilliseconds / 1000 * _gifFps).round().clamp(2, _maxGif.inSeconds * _gifFps);
        final jpegs = await MediaTools.instance.frames(
          widget.path,
          start: _start,
          end: _end,
          count: count,
          width: _gifWidth,
          exact: true,
        );
        final bytes = await compute(_encodeGif, jpegs);
        if (bytes.isEmpty) throw StateError('empty gif');
        final out = '$dir/Vidnexa_$stamp.gif';
        await File(out).writeAsBytes(bytes, flush: true);
        _lastOut = out;
      }
      _lastSignature = _signature;
      return _lastOut;
    } catch (_) {
      _toast(t('clip_failed'));
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final out = await _render();
    if (out == null) return;
    try {
      if (!await Gal.hasAccess(toAlbum: true)) {
        if (!await Gal.requestAccess(toAlbum: true)) {
          _toast(t('clip_no_permission'));
          return;
        }
      }
      if (_format == ClipFormat.video) {
        await Gal.putVideo(out, album: 'Vidnexa');
      } else {
        await Gal.putImage(out, album: 'Vidnexa');
      }
      _toast(t('clip_saved'));
    } catch (_) {
      _toast(t('clip_failed'));
    }
  }

  Future<void> _share() async {
    final out = await _render();
    if (out == null) return;
    AdsManager.skipNextAppOpen();
    await SharePlus.instance.share(ShareParams(files: [XFile(out)]));
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    final qualities = [480, 720, 1080];
    final srcH = widget.videoHeight;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  Material(
                    color: VxColors.cardHi,
                    shape: const CircleBorder(),
                    child: IconButton(
                      icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Text(
                    t('clip_title'),
                    style: const TextStyle(
                      fontFamily: 'Poppins',
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Video(controller: _controller, controls: null, fill: Colors.black),
                  Center(
                    child: StreamBuilder<bool>(
                      stream: _player.stream.playing,
                      builder: (_, s) {
                        final playing = s.data ?? false;
                        return GestureDetector(
                          onTap: () async {
                            if (playing) {
                              await _player.pause();
                            } else {
                              final p = _player.state.position;
                              if (p < _start || p >= _end) await _player.seek(_start);
                              await _player.play();
                            }
                          },
                          child: AnimatedOpacity(
                            opacity: playing ? 0.0 : 1.0,
                            duration: const Duration(milliseconds: 200),
                            child: Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                children: [
                  Row(
                    children: [
                      Text(
                        '${vxTime(_start)} – ${vxTime(_end)}',
                        style: const TextStyle(
                          fontFamily: 'Poppins',
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        t('clip_secs').replaceAll('{n}', '${(_length.inMilliseconds / 1000).round()}'),
                        style: const TextStyle(fontFamily: 'Poppins', color: VxColors.accent, fontSize: 14),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _RangeStrip(
                    frames: _strip,
                    start: _start.inMilliseconds / _totalMs,
                    end: _end.inMilliseconds / _totalMs,
                    onChanged: _setRange,
                    onSeek: (f) => _player.seek(Duration(milliseconds: (f * _totalMs).round())),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _format == ClipFormat.gif ? t('clip_gif_hint') : t('clip_drag_hint'),
                    style: const TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 12.5),
                  ),
                  const SizedBox(height: 18),
                  VxLabel(t('clip_save_as')),
                  VxSegmented<ClipFormat>(
                    values: ClipFormat.values,
                    selected: _format,
                    label: (f) => f == ClipFormat.video ? t('clip_video') : 'GIF',
                    onChanged: (f) {
                      setState(() => _format = f);
                      // A GIF is capped; shrink the range to fit.
                      _setRange(_start.inMilliseconds / _totalMs, _end.inMilliseconds / _totalMs);
                    },
                  ),
                  if (_format == ClipFormat.video) ...[
                    const SizedBox(height: 18),
                    VxLabel(t('clip_quality')),
                    VxSegmented<int>(
                      values: qualities,
                      selected: _quality,
                      label: (q) => '${q}p',
                      enabled: (q) => srcH == null || q <= srcH || q == qualities.first,
                      onChanged: (q) => setState(() => _quality = q),
                    ),
                    const SizedBox(height: 14),
                    VxSwitchTile(
                      title: t('clip_keep_sound'),
                      value: _keepSound,
                      onChanged: (v) => setState(() => _keepSound = v),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: _busy
                  ? const SizedBox(
                      height: 54,
                      child: Center(child: CircularProgressIndicator(color: VxColors.accent)),
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: VxOutlineButton(icon: Icons.ios_share_rounded, label: t('clip_share'), onPressed: _share),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: VxPrimaryButton(icon: Icons.download_rounded, label: t('clip_save'), onPressed: _save),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Frame strip with a draggable purple selection.
class _RangeStrip extends StatelessWidget {
  const _RangeStrip({
    required this.frames,
    required this.start,
    required this.end,
    required this.onChanged,
    required this.onSeek,
  });

  final List<Uint8List> frames;
  final double start;
  final double end;
  final void Function(double start, double end) onChanged;
  final ValueChanged<double> onSeek;

  static const double _h = 58;
  static const double _handle = 14;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        final left = start * w;
        final right = end * w;

        Widget handle(bool isStart) => Positioned(
              left: (isStart ? left - _handle : right).clamp(0.0, w - _handle),
              top: 0,
              bottom: 0,
              width: _handle + 16,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragUpdate: (d) {
                  final f = ((isStart ? left : right) + d.delta.dx) / w;
                  if (isStart) {
                    final s = f.clamp(0.0, end);
                    onChanged(s, end);
                    onSeek(s);
                  } else {
                    final e = f.clamp(start, 1.0);
                    onChanged(start, e);
                    onSeek(e);
                  }
                },
                child: Align(
                  alignment: isStart ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    width: _handle,
                    height: _h * 0.62,
                    decoration: BoxDecoration(
                      color: VxColors.accent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            );

        return SizedBox(
          height: _h,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Row(
                    children: frames.isEmpty
                        ? [Expanded(child: Container(color: VxColors.cardHi))]
                        : [
                            for (final f in frames)
                              Expanded(child: Image.memory(f, fit: BoxFit.cover, height: _h, gaplessPlayback: true)),
                          ],
                  ),
                ),
              ),
              // Dim outside the selection.
              Positioned(
                left: 0,
                width: left.clamp(0.0, w),
                top: 0,
                bottom: 0,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: const BorderRadius.horizontal(left: Radius.circular(14)),
                  ),
                ),
              ),
              Positioned(
                left: right.clamp(0.0, w),
                right: 0,
                top: 0,
                bottom: 0,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: const BorderRadius.horizontal(right: Radius.circular(14)),
                  ),
                ),
              ),
              Positioned(
                left: left,
                width: (right - left).clamp(0.0, w),
                top: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: VxColors.accent, width: 3),
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              handle(true),
              handle(false),
            ],
          ),
        );
      },
    );
  }
}

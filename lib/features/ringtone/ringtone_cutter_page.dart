import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../LocalMusic/AUDIOCONTROLLER/global_audio_controller.dart';
import '../../NotifyListeners/LanguageProvider/feature_strings.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../ads/ads_manager.dart';
import '../common/nf_ui.dart';
import 'ringtone_saved_page.dart';
import 'ringtone_service.dart';

/// Opens the cutter for [path] (a song or a video — the audio is used).
Future<void> openRingtoneCutter(
  BuildContext context, {
  required String path,
  required String title,
  String? subtitle,
}) {
  // The music player keeps playing otherwise, over the preview.
  try {
    GlobalAudioController().pause();
  } catch (_) {}
  return Navigator.push(
    context,
    MaterialPageRoute(
      settings: const RouteSettings(name: 'RingtoneCutterScreen'),
      builder: (_) => RingtoneCutterPage(path: path, title: title, subtitle: subtitle),
    ),
  );
}

/// Music → Tools: pick any audio file, then cut it.
Future<void> pickAndOpenRingtoneCutter(BuildContext context) async {
  AdsManager.skipNextAppOpen();
  final result = await FilePicker.pickFiles(type: FileType.audio);
  final path = result?.files.single.path;
  if (path == null || !context.mounted) return;
  final name = path.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  await openRingtoneCutter(context, path: path, title: dot > 0 ? name.substring(0, dot) : name);
}

String _fmtTenths(Duration d) {
  final ms = d.inMilliseconds.clamp(0, 1 << 31);
  final m = ms ~/ 60000;
  final s = (ms % 60000) / 1000.0;
  return '$m:${s.toStringAsFixed(1).padLeft(4, '0')}';
}

class RingtoneCutterPage extends StatefulWidget {
  const RingtoneCutterPage({super.key, required this.path, required this.title, this.subtitle});
  final String path;
  final String title;
  final String? subtitle;

  @override
  State<RingtoneCutterPage> createState() => _RingtoneCutterPageState();
}

class _RingtoneCutterPageState extends State<RingtoneCutterPage> {
  static const Duration _step = Duration(milliseconds: 100);
  static const Duration _minLength = Duration(seconds: 1);

  final AudioPlayer _preview = AudioPlayer();
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<PlayerState>? _stateSub;

  Waveform? _wave;
  String? _error;
  Duration _start = Duration.zero;
  Duration _end = Duration.zero;
  RingtoneKind _kind = RingtoneKind.ringtone;
  double _fadeIn = 0; // seconds
  double _fadeOut = 0;
  double _gainDb = 0;
  bool _loop = false;
  bool _playing = false;
  Duration? _playhead;
  bool _saving = false;

  /// Visible part of the waveform (zoom), 0..1 of the whole.
  double _viewStart = 0;
  double _viewEnd = 1;

  Duration get _total => _wave?.duration ?? Duration.zero;

  @override
  void initState() {
    super.initState();
    _load();
    _posSub = _preview.positionStream.listen((p) {
      if (!mounted || !_playing) return;
      setState(() => _playhead = p);
    });
    _stateSub = _preview.playerStateStream.listen((s) {
      if (!mounted) return;
      final playing = s.playing && s.processingState != ProcessingState.completed;
      if (playing != _playing) setState(() => _playing = playing);
      if (s.processingState == ProcessingState.completed) {
        _preview.pause();
        setState(() => _playhead = null);
      }
    });
  }

  Future<void> _load() async {
    try {
      final w = await RingtoneService.instance.waveform(widget.path);
      if (!mounted) return;
      if (w.duration <= Duration.zero) throw StateError('empty');
      setState(() {
        _wave = w;
        _applyPreset(RingtoneKind.ringtone, from: _defaultStart(w.duration));
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  /// Songs usually get going a little in; start a fifth of the way through
  /// for a long track, at 0 for a short one.
  Duration _defaultStart(Duration total) =>
      total > const Duration(minutes: 1) ? Duration(milliseconds: total.inMilliseconds ~/ 5) : Duration.zero;

  void _applyPreset(RingtoneKind kind, {Duration? from}) {
    _kind = kind;
    final total = _total;
    var start = from ?? _start;
    var end = start + kind.presetLength;
    if (end > total) {
      end = total;
      start = end - kind.presetLength;
      if (start < Duration.zero) start = Duration.zero;
    }
    _start = start;
    _end = end;
    if (kind == RingtoneKind.notification) {
      _fadeIn = 0;
      _fadeOut = math.min(_fadeOut, 1);
    }
    _focusView();
  }

  /// A short part (a 5 s notification in a 4 min song) would put both
  /// handles on top of each other: zoom so it fills the middle third.
  void _focusView() {
    final total = _total.inMilliseconds;
    if (total <= 0) return;
    final a = _start.inMilliseconds / total;
    final b = _end.inMilliseconds / total;
    final sel = b - a;
    if (sel >= 0.15) {
      _viewStart = 0;
      _viewEnd = 1;
      return;
    }
    final span = (sel * 3).clamp(0.02, 1.0);
    final vs = ((a + b) / 2 - span / 2).clamp(0.0, 1.0 - span);
    _viewStart = vs;
    _viewEnd = vs + span;
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _stateSub?.cancel();
    _preview.dispose();
    super.dispose();
  }

  void _setStart(Duration d) {
    final max = _end - _minLength;
    setState(() => _start = d < Duration.zero ? Duration.zero : (d > max ? max : d));
  }

  void _setEnd(Duration d) {
    final min = _start + _minLength;
    setState(() => _end = d > _total ? _total : (d < min ? min : d));
  }

  Future<void> _play({Duration? from, Duration? to}) async {
    try {
      if (_playing) {
        await _preview.pause();
        setState(() => _playhead = null);
        return;
      }
      final s = from ?? _start;
      final e = to ?? _end;
      await _preview.setFilePath(widget.path);
      await _preview.setClip(start: s, end: e);
      await _preview.setLoopMode(_loop ? LoopMode.one : LoopMode.off);
      await _preview.setVolume(math.min(1.0, math.pow(10, _gainDb / 20).toDouble()));
      await _preview.seek(Duration.zero);
      setState(() => _playhead = Duration.zero);
      unawaited(_preview.play());
    } catch (e) {
      debugPrint('preview failed: $e');
    }
  }

  Future<void> _save(String lang) async {
    String t(String k) => FeatureStrings.t(lang, k);
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _preview.pause();
      final dir = await getTemporaryDirectory();
      final tmp = '${dir.path}/rt_${DateTime.now().millisecondsSinceEpoch}.m4a';
      final out = await RingtoneService.instance.cut(
        path: widget.path,
        out: tmp,
        start: _start,
        end: _end,
        fadeIn: Duration(milliseconds: (_fadeIn * 1000).round()),
        fadeOut: Duration(milliseconds: (_fadeOut * 1000).round()),
        gainDb: _gainDb,
      );
      final bytes = await File(out).length();
      final kindLabel = switch (_kind) {
        RingtoneKind.ringtone => 'Ringtone',
        RingtoneKind.notification => 'Notification',
        RingtoneKind.alarm => 'Alarm',
      };
      final safe = widget.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').trim();
      final saved = await RingtoneService.instance.save(
        out,
        '${safe.isEmpty ? 'Vidnexa' : safe} - $kindLabel.m4a',
        _end - _start,
        bytes,
      );
      if (!mounted) return;
      await Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          settings: const RouteSettings(name: 'RingtoneSavedScreen'),
          builder: (_) => RingtoneSavedPage(ringtone: saved, kind: _kind, tempPath: out),
        ),
      );
    } catch (e) {
      debugPrint('ringtone save failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(t('rt_save_failed'), style: const TextStyle(fontFamily: kNfFont))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => FeatureStrings.t(lang, k);
    final wave = _wave;

    Widget body;
    if (_error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Text(t('rt_load_failed'), textAlign: TextAlign.center, style: nfText(14, color: NfColors.muted)),
        ),
      );
    } else if (wave == null) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: NfColors.accentSoft),
            const SizedBox(height: 12),
            Text(t('rt_reading'), style: nfText(13, color: NfColors.muted)),
          ],
        ),
      );
    } else {
      final selected = _end - _start;
      body = ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        children: [
          // Song row
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFF6D28D9), Color(0xFFDB2777)]),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.music_note_rounded, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.title,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: nfText(15, weight: FontWeight.w600)),
                    Text(
                      [if ((widget.subtitle ?? '').isNotEmpty) widget.subtitle!, nfClock(_total)].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: nfText(12, color: NfColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(color: NfColors.card, borderRadius: BorderRadius.circular(16)),
            child: Column(
              children: [
                Row(
                  children: [
                    Text(nfClock(Duration(milliseconds: (_total.inMilliseconds * _viewStart).round())),
                        style: nfText(11, color: NfColors.muted)),
                    Expanded(
                      child: Text(
                        t('rt_selected').replaceAll('{s}', (selected.inMilliseconds / 1000).toStringAsFixed(1)),
                        textAlign: TextAlign.center,
                        style: nfText(12, weight: FontWeight.w600, color: NfColors.accentSoft),
                      ),
                    ),
                    Text(nfClock(Duration(milliseconds: (_total.inMilliseconds * _viewEnd).round())),
                        style: nfText(11, color: NfColors.muted)),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 130,
                  child: _WaveEditor(
                    peaks: wave.peaks,
                    total: _total,
                    start: _start,
                    end: _end,
                    playhead: _playhead == null ? null : _start + _playhead!,
                    viewStart: _viewStart,
                    viewEnd: _viewEnd,
                    onStart: _setStart,
                    onEnd: _setEnd,
                    onView: (a, b) => setState(() {
                      _viewStart = a;
                      _viewEnd = b;
                    }),
                  ),
                ),
                const SizedBox(height: 8),
                Text(t('rt_hint'), style: nfText(11, color: NfColors.muted)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _FineTune(
                  label: t('rt_start'),
                  value: _fmtTenths(_start),
                  onMinus: () => _setStart(_start - _step),
                  onPlus: () => _setStart(_start + _step),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _FineTune(
                  label: t('rt_end'),
                  value: _fmtTenths(_end),
                  onMinus: () => _setEnd(_end - _step),
                  onPlus: () => _setEnd(_end + _step),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: NfOutlineButton(
                  label: t('rt_listen_start'),
                  icon: Icons.hearing_rounded,
                  onTap: () => _play(from: _start, to: _start + const Duration(seconds: 3) < _end
                      ? _start + const Duration(seconds: 3)
                      : _end),
                ),
              ),
              const SizedBox(width: 10),
              Material(
                color: NfColors.accent,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => _play(),
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        color: Colors.white, size: 30, semanticLabel: t('rt_play_selection')),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Material(
                  color: _loop ? NfColors.violetBg : NfColors.card,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: _loop ? NfColors.accentSoft : NfColors.border),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () async {
                      setState(() => _loop = !_loop);
                      await _preview.setLoopMode(_loop ? LoopMode.one : LoopMode.off);
                    },
                    child: SizedBox(
                      height: 48,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.repeat_rounded, color: _loop ? NfColors.violetFg : NfColors.text, size: 19),
                          const SizedBox(width: 6),
                          Text('Loop', style: nfText(14, weight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final k in RingtoneKind.values) ...[
                if (k != RingtoneKind.ringtone) const SizedBox(width: 8),
                Expanded(
                  child: _PresetChip(
                    label: switch (k) {
                      RingtoneKind.ringtone => t('rt_preset_ringtone'),
                      RingtoneKind.notification => t('rt_preset_notification'),
                      RingtoneKind.alarm => t('rt_preset_alarm'),
                    },
                    selected: _kind == k,
                    onTap: () => setState(() => _applyPreset(k)),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: NfColors.card, borderRadius: BorderRadius.circular(16)),
            child: Column(
              children: [
                _SliderRow(
                  label: t('rt_fade_in'),
                  value: _fadeIn,
                  max: 5,
                  divisions: 10,
                  display: '${_fadeIn.toStringAsFixed(_fadeIn % 1 == 0 ? 0 : 1)}s',
                  onChanged: (v) => setState(() => _fadeIn = v),
                ),
                _SliderRow(
                  label: t('rt_fade_out'),
                  value: _fadeOut,
                  max: 5,
                  divisions: 10,
                  display: '${_fadeOut.toStringAsFixed(_fadeOut % 1 == 0 ? 0 : 1)}s',
                  onChanged: (v) => setState(() => _fadeOut = v),
                ),
                _SliderRow(
                  label: t('rt_volume'),
                  value: _gainDb,
                  min: -6,
                  max: 6,
                  divisions: 12,
                  display: '${_gainDb > 0 ? '+' : ''}${_gainDb.toStringAsFixed(0)}dB',
                  onChanged: (v) => setState(() => _gainDb = v),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return Scaffold(
      backgroundColor: NfColors.bg,
      appBar: nfAppBar(context, t('rt_title')),
      body: body,
      bottomNavigationBar: wave == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: NfPrimaryButton(
                  label: _saving ? t('rt_saving') : t('rt_cut_save'),
                  icon: Icons.content_cut_rounded,
                  onTap: _saving ? null : () => _save(lang),
                ),
              ),
            ),
    );
  }
}

class _FineTune extends StatelessWidget {
  const _FineTune({required this.label, required this.value, required this.onMinus, required this.onPlus});
  final String label;
  final String value;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    Widget btn(String text, VoidCallback onTap) => InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Container(
            width: 44,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: NfColors.cardHi, borderRadius: BorderRadius.circular(10)),
            child: Text(text, style: nfText(12.5, weight: FontWeight.w600)),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: NfColors.card, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: nfText(11.5, color: NfColors.muted)),
          const SizedBox(height: 6),
          Row(
            children: [
              btn('−0.1', onMinus),
              Expanded(
                child: Text(value, textAlign: TextAlign.center, style: nfText(15, weight: FontWeight.w700)),
              ),
              btn('+0.1', onPlus),
            ],
          ),
        ],
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? NfColors.accent : NfColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? NfColors.accent : NfColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          height: 40,
          child: Center(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: nfText(12, weight: FontWeight.w600, color: selected ? Colors.white : NfColors.text)),
          ),
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.max,
    required this.divisions,
    required this.display,
    required this.onChanged,
    this.min = 0,
  });
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String display;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 78, child: Text(label, style: nfText(12.5))),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: NfColors.accentSoft,
              inactiveTrackColor: NfColors.border,
              thumbColor: Colors.white,
              overlayColor: NfColors.accentSoft.withValues(alpha: 0.15),
              trackHeight: 4,
            ),
            child: Slider(value: value, min: min, max: max, divisions: divisions, onChanged: onChanged),
          ),
        ),
        SizedBox(
          width: 48,
          child: Text(display, textAlign: TextAlign.end, style: nfText(12.5, weight: FontWeight.w600)),
        ),
      ],
    );
  }
}

/// Waveform with the selected part lit, two drag handles, a playhead, and
/// two-finger zoom / one-finger pan of the view when zoomed.
class _WaveEditor extends StatefulWidget {
  const _WaveEditor({
    required this.peaks,
    required this.total,
    required this.start,
    required this.end,
    required this.playhead,
    required this.viewStart,
    required this.viewEnd,
    required this.onStart,
    required this.onEnd,
    required this.onView,
  });

  final Float64List peaks;
  final Duration total;
  final Duration start;
  final Duration end;
  final Duration? playhead;
  final double viewStart;
  final double viewEnd;
  final ValueChanged<Duration> onStart;
  final ValueChanged<Duration> onEnd;
  final void Function(double, double) onView;

  @override
  State<_WaveEditor> createState() => _WaveEditorState();
}

enum _Drag { none, start, end, pan }

class _WaveEditorState extends State<_WaveEditor> {
  _Drag _drag = _Drag.none;
  double _scaleStartSpan = 1;
  double _scaleStartViewStart = 0;
  double _scaleStartViewEnd = 1;
  double _lastFocalX = 0;

  double _fracOf(Duration d) =>
      widget.total.inMilliseconds == 0 ? 0 : d.inMilliseconds / widget.total.inMilliseconds;

  double _xOf(Duration d, double width) =>
      (_fracOf(d) - widget.viewStart) / (widget.viewEnd - widget.viewStart) * width;

  Duration _timeAt(double x, double width) {
    final f = widget.viewStart + (x / width).clamp(0.0, 1.0) * (widget.viewEnd - widget.viewStart);
    return Duration(milliseconds: (f * widget.total.inMilliseconds).round());
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: (d) {
          _lastFocalX = d.localFocalPoint.dx;
          if (d.pointerCount >= 2) {
            _drag = _Drag.none;
            _scaleStartSpan = widget.viewEnd - widget.viewStart;
            _scaleStartViewStart = widget.viewStart;
            _scaleStartViewEnd = widget.viewEnd;
            return;
          }
          final x = d.localFocalPoint.dx;
          final ds = (x - _xOf(widget.start, width)).abs();
          final de = (x - _xOf(widget.end, width)).abs();
          if (math.min(ds, de) <= 32) {
            _drag = ds <= de ? _Drag.start : _Drag.end;
          } else {
            _drag = (widget.viewEnd - widget.viewStart) < 0.999 ? _Drag.pan : _Drag.none;
          }
        },
        onScaleUpdate: (d) {
          if (d.pointerCount >= 2) {
            final span = (_scaleStartSpan / d.horizontalScale).clamp(0.02, 1.0);
            final centre = (_scaleStartViewStart + _scaleStartViewEnd) / 2;
            var a = centre - span / 2;
            var b = centre + span / 2;
            if (a < 0) {
              b -= a;
              a = 0;
            }
            if (b > 1) {
              a -= b - 1;
              b = 1;
            }
            widget.onView(a.clamp(0.0, 1.0), b.clamp(0.0, 1.0));
            return;
          }
          final x = d.localFocalPoint.dx;
          switch (_drag) {
            case _Drag.start:
              widget.onStart(_timeAt(x, width));
            case _Drag.end:
              widget.onEnd(_timeAt(x, width));
            case _Drag.pan:
              final span = widget.viewEnd - widget.viewStart;
              final df = -(x - _lastFocalX) / width * span;
              var a = (widget.viewStart + df).clamp(0.0, 1.0 - span);
              widget.onView(a, a + span);
            case _Drag.none:
              break;
          }
          _lastFocalX = x;
        },
        onScaleEnd: (_) => _drag = _Drag.none,
        child: CustomPaint(
          size: Size(width, box.maxHeight),
          painter: _WavePainter(
            peaks: widget.peaks,
            viewStart: widget.viewStart,
            viewEnd: widget.viewEnd,
            selStart: _fracOf(widget.start),
            selEnd: _fracOf(widget.end),
            playhead: widget.playhead == null ? null : _fracOf(widget.playhead!),
          ),
        ),
      );
    });
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter({
    required this.peaks,
    required this.viewStart,
    required this.viewEnd,
    required this.selStart,
    required this.selEnd,
    required this.playhead,
  });

  final Float64List peaks;
  final double viewStart;
  final double viewEnd;
  final double selStart;
  final double selEnd;
  final double? playhead;

  @override
  void paint(Canvas canvas, Size size) {
    final span = viewEnd - viewStart;
    double xOf(double f) => (f - viewStart) / span * size.width;
    final midY = size.height / 2;

    // Selected band
    final a = xOf(selStart).clamp(0.0, size.width);
    final b = xOf(selEnd).clamp(0.0, size.width);
    canvas.drawRect(
      Rect.fromLTRB(a, 0, b, size.height),
      Paint()..color = NfColors.accentSoft.withValues(alpha: 0.14),
    );

    // Bars
    const barW = 3.0;
    const gap = 2.0;
    final count = (size.width / (barW + gap)).floor();
    final on = Paint()..color = NfColors.accentSoft;
    final off = Paint()..color = NfColors.border;
    for (var i = 0; i < count; i++) {
      final f0 = viewStart + span * i / count;
      final f1 = viewStart + span * (i + 1) / count;
      final i0 = (f0 * peaks.length).floor().clamp(0, peaks.length - 1);
      final i1 = math.max(i0 + 1, (f1 * peaks.length).ceil()).clamp(1, peaks.length);
      var v = 0.0;
      for (var j = i0; j < i1; j++) {
        if (peaks[j] > v) v = peaks[j];
      }
      final h = math.max(3.0, v * (size.height - 16));
      final x = i * (barW + gap);
      final mid = (f0 + f1) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x + barW / 2, midY), width: barW, height: h),
          const Radius.circular(2),
        ),
        mid >= selStart && mid <= selEnd ? on : off,
      );
    }

    // Handles
    final handle = Paint()..color = Colors.white;
    for (final x in [xOf(selStart), xOf(selEnd)]) {
      if (x < -1 || x > size.width + 1) continue;
      canvas.drawRect(Rect.fromLTWH(x - 1.5, 0, 3, size.height), handle);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, midY), width: 14, height: 34),
            const Radius.circular(7)),
        handle,
      );
      canvas.drawRect(
        Rect.fromCenter(center: Offset(x, midY), width: 2, height: 14),
        Paint()..color = NfColors.accent,
      );
    }

    // Playhead
    final p = playhead;
    if (p != null) {
      final x = xOf(p);
      if (x >= 0 && x <= size.width) {
        canvas.drawRect(Rect.fromLTWH(x - 1, 0, 2, size.height), Paint()..color = const Color(0xFFFFD27A));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) =>
      old.peaks != peaks ||
      old.viewStart != viewStart ||
      old.viewEnd != viewEnd ||
      old.selStart != selStart ||
      old.selEnd != selEnd ||
      old.playhead != playhead;
}

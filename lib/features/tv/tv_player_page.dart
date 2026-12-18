import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../NotifyListeners/LanguageProvider/video_strings.dart';
import '../../VideoPLayer/4kPlayer/Extras/video_extras.dart';
import '../../VideoPLayer/Resume/playback_position_store.dart';
import '../../VideoPLayer/safe_player_dispose.dart';
import '../../VideoPLayer/live_video_players.dart';
import '../intro/intro_match.dart';
import '../intro/intro_service.dart';
import 'tv_ui.dart';

class TvPlayItem {
  const TvPlayItem({required this.uri, required this.title, this.id});

  /// File path or content:// uri.
  final String uri;
  final String title;

  /// Gallery (MediaStore) id: resume position, Skip Intro.
  final String? id;
}

/// The TV player, driven by the remote:
/// OK = play/pause · ◀ ▶ = −/+10 s (held: faster) · ▲ = controls ·
/// ▼ = options · Back = hide controls, then leave · media keys work.
/// No Air Gesture, swipes, rotate, lock, screenshot or PiP here.
class TvPlayerPage extends StatefulWidget {
  const TvPlayerPage({super.key, required this.items, this.index = 0, this.seriesMode = false});

  final List<TvPlayItem> items;
  final int index;
  final bool seriesMode;

  @override
  State<TvPlayerPage> createState() => _TvPlayerPageState();
}

class _TvPlayerPageState extends State<TvPlayerPage> {
  late final Player _player = LiveVideoPlayers.track(Player());
  late final VideoController _video = VideoController(_player);
  late final VideoExtras _x = VideoExtras(_player);
  late int _i = widget.index;
  final FocusNode _root = FocusNode(debugLabel: 'tvPlayer');
  final FocusNode _skipNode = FocusNode(), _nextNode = FocusNode();

  bool _controls = true;
  bool _options = false;
  bool _ended = false;
  Timer? _hide;
  IntroRange? _intro;
  bool _inIntro = false;
  BoxFit _fit = BoxFit.contain;
  int _held = 0;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<bool>? _endSub;

  TvPlayItem get _item => widget.items[_i];
  bool get _hasNext => widget.seriesMode && _i + 1 < widget.items.length;

  @override
  void initState() {
    super.initState();
    _open();
    _posSub = _player.stream.position.listen(_onPosition);
    _endSub = _player.stream.completed.listen((done) {
      if (done && _hasNext && mounted) {
        setState(() => _ended = true);
        WidgetsBinding.instance.addPostFrameCallback((_) => _nextNode.requestFocus());
      }
    });
    _bump();
  }

  Future<void> _open() async {
    _ended = false;
    _intro = null;
    final id = _item.id;
    await _player.open(Media(_item.uri));
    if (id != null) {
      await PlaybackPositionStore.ensureLoaded();
      final saved = PlaybackPositionStore.positionOf(id);
      if (saved != null) await _player.seek(saved);
      if (widget.seriesMode) {
        await IntroService.instance.load();
        _intro = IntroService.instance.introOf(id);
        unawaited(IntroService.instance.onEpisodeOpened(id));
      }
    }
    if (mounted) setState(() {});
  }

  void _onPosition(Duration p) {
    final r = _intro;
    final inside = r != null && inIntro(r, p);
    if (inside != _inIntro && mounted) {
      setState(() => _inIntro = inside);
      if (inside) WidgetsBinding.instance.addPostFrameCallback((_) => _skipNode.requestFocus());
    }
  }

  void _savePosition() {
    final id = _item.id;
    if (id == null) return;
    unawaited(PlaybackPositionStore.save(
      id: id,
      position: _player.state.position,
      duration: _player.state.duration,
    ));
  }

  /// Show the controls for 4 s.
  void _bump() {
    _hide?.cancel();
    if (!_controls) setState(() => _controls = true);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && !_options) setState(() => _controls = false);
    });
  }

  void _seek(int seconds) {
    final d = _player.state.position + Duration(seconds: seconds);
    _player.seek(d.isNegative ? Duration.zero : d);
    _bump();
  }

  Future<void> _go(int delta) async {
    final n = _i + delta;
    if (n < 0 || n >= widget.items.length) return;
    _savePosition();
    setState(() => _i = n);
    await _open();
    _root.requestFocus();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) {
      _held = 0;
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    final repeat = e is KeyRepeatEvent;
    if (k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.mediaPlayPause) {
      if (repeat) return KeyEventResult.handled;
      _player.playOrPause();
      _bump();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaPlay) return _do(_player.play);
    if (k == LogicalKeyboardKey.mediaPause) return _do(_player.pause);
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight ||
        k == LogicalKeyboardKey.mediaRewind || k == LogicalKeyboardKey.mediaFastForward) {
      // Held: the step grows to 30 s after a second of repeats.
      _held = repeat ? _held + 1 : 0;
      final step = _held > 8 ? 30 : 10;
      final back = k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.mediaRewind;
      _seek(back ? -step : step);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp) {
      _bump();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown) {
      setState(() => _options = true);
      _bump();
      return KeyEventResult.ignored; // lets focus move into the options row
    }
    if (k == LogicalKeyboardKey.mediaTrackNext) return _do(() => _go(1));
    if (k == LogicalKeyboardKey.mediaTrackPrevious) return _do(() => _go(-1));
    return KeyEventResult.ignored;
  }

  KeyEventResult _do(void Function() f) {
    f();
    _bump();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _savePosition();
    _hide?.cancel();
    _posSub?.cancel();
    _endSub?.cancel();
    _x.dispose();
    disposePlayerSafely(_player);
    _root.dispose();
    _skipNode.dispose();
    _nextNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => TvStrings.t(lang, k);
    String vt(String k) => VideoStrings.t(lang, k);
    void toast(String m) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m)));

    Widget option(IconData icon, String label, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(right: 14),
          child: TvFocusable(
            onTap: onTap,
            child: Container(
              color: kTvCard,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: Row(children: [Icon(icon, color: Colors.white), const SizedBox(width: 10), Text(label, style: kTvBody)]),
            ),
          ),
        );

    return PopScope(
      // Back: first hide the controls / options, then leave.
      canPop: !_controls && !_options,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          _options = false;
          _controls = false;
        });
        _root.requestFocus();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _root,
          autofocus: true,
          onKeyEvent: _onKey,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Video(controller: _video, controls: null, fit: _fit, fill: Colors.black),
              if (_controls)
                Positioned(
                  left: kTvSafe,
                  right: kTvSafe,
                  bottom: kTvSafe,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: kTvTitle),
                      const SizedBox(height: 12),
                      StreamBuilder<Duration>(
                        stream: _player.stream.position,
                        builder: (_, s) {
                          final p = s.data ?? Duration.zero;
                          final d = _player.state.duration;
                          final f = d.inMilliseconds == 0 ? 0.0 : p.inMilliseconds / d.inMilliseconds;
                          return Row(children: [
                            Text(vxTimeTv(p), style: kTvMuted),
                            const SizedBox(width: 14),
                            Expanded(
                              child: LinearProgressIndicator(
                                value: f.clamp(0.0, 1.0),
                                minHeight: 6,
                                color: kTvPurple,
                                backgroundColor: Colors.white24,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Text(vxTimeTv(d), style: kTvMuted),
                          ]);
                        },
                      ),
                      if (_options) ...[
                        const SizedBox(height: 18),
                        FocusTraversalGroup(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(children: [
                              option(Icons.subtitles_outlined, t('tv_opt_subs'),
                                  () => showSubtitlesSheet(context, _x, vt, toast: toast)),
                              option(Icons.queue_music_rounded, t('tv_opt_audio'),
                                  () => showAudioTrackSheet(context, _x, vt)),
                              option(Icons.speed_rounded, '${t('tv_opt_speed')} ${_player.state.rate}×', () {
                                const rates = [0.75, 1.0, 1.25, 1.5, 2.0];
                                final i = rates.indexOf(_player.state.rate);
                                _player.setRate(rates[(i + 1) % rates.length]);
                                setState(() {});
                              }),
                              option(Icons.fit_screen_outlined, t('tv_opt_fit'), () {
                                setState(() => _fit = switch (_fit) {
                                      BoxFit.contain => BoxFit.cover,
                                      BoxFit.cover => BoxFit.fill,
                                      _ => BoxFit.contain,
                                    });
                              }),
                              option(Icons.bedtime_outlined, t('tv_opt_sleep'),
                                  () => showSleepTimerSheet(context, _x, vt, toast: toast)),
                              option(Icons.multitrack_audio_rounded, t('tv_opt_sync'),
                                  () => showAudioSyncSheet(context, _x, vt)),
                            ]),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              // Skip Intro / Next episode get focus by themselves, so one OK
              // press does it.
              if (_inIntro)
                Positioned(
                  right: kTvSafe,
                  top: kTvSafe,
                  child: TvFocusable(
                    focusNode: _skipNode,
                    onTap: () {
                      final r = _intro;
                      if (r != null) _player.seek(r.end);
                      _root.requestFocus();
                    },
                    child: Container(
                      color: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                      child: Text('${t('tv_skip_intro')} ⏭',
                          style: const TextStyle(fontFamily: 'Poppins', fontSize: 20, fontWeight: FontWeight.w800)),
                    ),
                  ),
                ),
              if (_ended && _hasNext)
                Positioned(
                  right: kTvSafe,
                  bottom: kTvSafe * 3,
                  child: TvFocusable(
                    focusNode: _nextNode,
                    onTap: () => _go(1),
                    child: Container(
                      color: kTvPurple,
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                      child: Text('${t('tv_next_ep')} ▶  ${widget.items[_i + 1].title}', style: kTvBody),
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

String vxTimeTv(Duration d) {
  final h = d.inHours, m = (d.inMinutes % 60).toString().padLeft(2, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

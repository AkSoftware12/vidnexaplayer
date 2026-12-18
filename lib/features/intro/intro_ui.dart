import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import '../../VideoPLayer/4kPlayer/Extras/vx_ui.dart';
import '../tv/tv_mode.dart';
import 'intro_match.dart';
import 'intro_service.dart';

class IntroStrings {
  static const Map<String, Map<String, String>> _values = {
    'en': {
      'in_skip': 'Skip Intro',
      'in_skipped': 'Intro skipped',
      'in_back': 'Back',
      'in_auto': 'Skip intros automatically',
      'in_auto_sub': 'Series Mode episodes only',
    },
    'hi': {
      'in_skip': 'Skip Intro',
      'in_skipped': 'Intro skip किया',
      'in_back': 'वापस',
      'in_auto': 'Intro अपने आप skip करें',
      'in_auto_sub': 'सिर्फ़ Series Mode की videos में',
    },
  };

  static String t(String lang, String key) => _values[lang]?[key] ?? _values['en']![key] ?? key;
  static Iterable<String> get keys => _values['en']!.keys;
  static bool hasHindi(String key) => _values['hi']!.containsKey(key);
}

/// "Skip Intro ⏭" bottom-right while the intro plays: shows for 10 s when
/// the intro starts, and again whenever the controls are shown during it.
/// With auto-skip on, jumps straight past it with a "Back" toast.
class SkipIntroLayer extends StatefulWidget {
  const SkipIntroLayer({
    super.key,
    required this.player,
    required this.assetId,
    required this.controlsVisible,
    required this.lang,
  });

  final Player player;

  /// Current Series Mode episode, or null (then nothing is shown).
  final String? assetId;
  final bool controlsVisible;
  final String lang;

  @override
  State<SkipIntroLayer> createState() => _SkipIntroLayerState();
}

class _SkipIntroLayerState extends State<SkipIntroLayer> {
  StreamSubscription<Duration>? _pos;
  IntroRange? _range;
  bool _inside = false;
  bool _autoDone = false;
  Timer? _hide;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    IntroService.instance.revision.addListener(_refresh);
    _pos = widget.player.stream.position.listen(_onPosition);
    _refresh();
  }

  @override
  void didUpdateWidget(SkipIntroLayer old) {
    super.didUpdateWidget(old);
    if (old.assetId != widget.assetId) {
      _autoDone = false;
      _refresh();
      final id = widget.assetId;
      if (id != null) unawaited(IntroService.instance.onEpisodeOpened(id));
    }
    if (widget.controlsVisible && !old.controlsVisible && _inside) _show();
  }

  void _refresh() {
    final id = widget.assetId;
    if (id == null) {
      _range = null;
    } else {
      IntroService.instance.load().then((_) {
        if (mounted) setState(() => _range = IntroService.instance.introOf(id));
      });
      if (_range == null) unawaited(IntroService.instance.onEpisodeOpened(id));
    }
  }

  void _onPosition(Duration p) {
    final r = _range;
    final inside = r != null && inIntro(r, p);
    if (inside == _inside) return;
    _inside = inside;
    if (!inside) {
      _hide?.cancel();
      if (mounted) setState(() => _shown = false);
      return;
    }
    if (IntroService.instance.autoSkip.value && !_autoDone) {
      _autoDone = true;
      _skip(auto: true);
      return;
    }
    _show(focus: true);
  }

  /// TV: the button takes focus when the intro starts, so one OK skips.
  final FocusNode _button = FocusNode(debugLabel: 'skipIntro');

  void _show({bool focus = false}) {
    _hide?.cancel();
    if (mounted) setState(() => _shown = true);
    if (focus && TvMode.isTv) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _shown) _button.requestFocus();
      });
    }
    _hide = Timer(const Duration(seconds: 10), () {
      if (mounted) setState(() => _shown = false);
    });
  }

  void _skip({bool auto = false}) {
    final r = _range;
    if (r == null) return;
    final from = widget.player.state.position;
    widget.player.seek(r.end);
    _hide?.cancel();
    setState(() => _shown = false);
    if (auto) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        duration: const Duration(seconds: 4),
        content: Text(IntroStrings.t(widget.lang, 'in_skipped')),
        action: SnackBarAction(
          label: IntroStrings.t(widget.lang, 'in_back'),
          onPressed: () => widget.player.seek(from),
        ),
      ));
    }
  }

  @override
  void dispose() {
    IntroService.instance.revision.removeListener(_refresh);
    _pos?.cancel();
    _hide?.cancel();
    _button.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shown || !_inside) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.bottomRight,
      child: Padding(
      padding: const EdgeInsets.only(right: 20, bottom: 96),
      child: FilledButton.icon(
        focusNode: _button,
        onPressed: _skip,
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        icon: const Icon(Icons.skip_next_rounded),
        label: Text(IntroStrings.t(widget.lang, 'in_skip'),
            style: const TextStyle(fontFamily: 'Poppins', fontSize: 16, fontWeight: FontWeight.w800)),
      ),
      ),
    );
  }
}

/// The intro part of the seek bar in light yellow, drawn behind the
/// slider's track (the slider keeps 24 px of padding at each end).
class IntroSeekBand extends StatelessWidget {
  const IntroSeekBand({super.key, required this.assetId, required this.total});

  final String? assetId;
  final Duration total;

  @override
  Widget build(BuildContext context) {
    final id = assetId;
    if (id == null || total <= Duration.zero) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: IntroService.instance.revision,
      builder: (_, _, _) {
        final r = IntroService.instance.introOf(id);
        if (r == null) return const SizedBox.shrink();
        return LayoutBuilder(builder: (_, c) {
          final w = c.maxWidth - 48;
          if (w <= 0) return const SizedBox.shrink();
          final ms = total.inMilliseconds;
          final left = 24 + w * (r.start.inMilliseconds / ms).clamp(0.0, 1.0);
          final width = w * ((r.end - r.start).inMilliseconds / ms).clamp(0.0, 1.0);
          return Stack(children: [
            Positioned(
              left: left,
              width: width,
              top: c.maxHeight / 2 - 3,
              height: 6,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFFFDE68A).withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
          ]);
        });
      },
    );
  }
}

/// Player menu → Player settings: "Skip intros automatically".
class IntroAutoSkipTile extends StatelessWidget {
  const IntroAutoSkipTile({super.key, required this.lang});
  final String lang;

  @override
  Widget build(BuildContext context) {
    final svc = IntroService.instance;
    svc.load();
    return ValueListenableBuilder<bool>(
      valueListenable: svc.autoSkip,
      builder: (_, on, _) => VxSwitchTile(
        title: IntroStrings.t(lang, 'in_auto'),
        subtitle: IntroStrings.t(lang, 'in_auto_sub'),
        value: on,
        onChanged: svc.setAutoSkip,
      ),
    );
  }
}

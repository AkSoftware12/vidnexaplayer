import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../VideoPLayer/live_video_players.dart';
import 'tv_mode.dart';
import 'tv_photos.dart';
import 'tv_prefs.dart';
import 'tv_ui.dart';

/// On a TV, a white ring with a purple glow around whatever the remote has
/// focused, on every screen, sheet and dialog. The phone screens reused on a
/// TV (the video player and its sheets) only have Material's faint focus
/// tint, which can't be seen from a sofa.
///
/// Sits once above the Navigator (MaterialApp.builder). On a phone it draws
/// nothing and does no work beyond one bool check per focus change.
class TvFocusRing extends StatefulWidget {
  const TvFocusRing({super.key, required this.child});

  final Widget child;

  @override
  State<TvFocusRing> createState() => _TvFocusRingState();
}

class _TvFocusRingState extends State<TvFocusRing> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  Duration _since = Duration.zero;
  Rect? _rect;
  final GlobalKey _box = GlobalKey();

  /// How long to keep following the focused widget after focus moves: long
  /// enough for scroll-into-view and the focus scale animations to settle.
  static const _follow = Duration(milliseconds: 700);

  @override
  void initState() {
    super.initState();
    // TV only: Settings → Overscan and Screensaver.
    TvMode.init().then((_) {
      if (!TvMode.isTv || !mounted) return;
      TvPrefs.instance.load();
      TvPrefs.instance.overscan.addListener(_onOverscan);
      HardwareKeyboard.instance.addHandler(_onAnyKey);
      _idle = Timer.periodic(const Duration(seconds: 20), (_) => _checkIdle());
    });
    FocusManager.instance.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _idle?.cancel();
    if (TvMode.isTv) {
      TvPrefs.instance.overscan.removeListener(_onOverscan);
      HardwareKeyboard.instance.removeHandler(_onAnyKey);
    }
    FocusManager.instance.removeListener(_onFocusChange);
    _ticker.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------- screensaver

  Timer? _idle;
  DateTime _lastInput = DateTime.now();

  /// Photos on screen while the screensaver runs; null otherwise.
  List<TvPhoto>? _saver;
  bool _swallowUp = false;

  void _onOverscan() {
    if (mounted) setState(() {});
  }

  void _poke() => _lastInput = DateTime.now();

  /// Any key ends the screensaver, and does nothing else.
  bool _onAnyKey(KeyEvent e) {
    _poke();
    if (_saver != null) {
      if (e is KeyDownEvent) {
        _swallowUp = true;
        setState(() => _saver = null);
      }
      return true;
    }
    if (_swallowUp && e is KeyUpEvent) {
      _swallowUp = false;
      return true;
    }
    return false;
  }

  /// After Settings → Screensaver minutes without a key, while no video
  /// plays: a slideshow of the photos.
  void _checkIdle() {
    final mins = TvPrefs.instance.screensaver.value;
    if (mins <= 0 || _saver != null || DateTime.now().difference(_lastInput) < Duration(minutes: mins)) return;
    final playing = LiveVideoPlayers.alive.any((p) {
      try {
        return p.state.playing;
      } catch (_) {
        return false;
      }
    });
    if (playing) return;
    TvPhotoSource.photos(null, limit: 80).then((list) {
      if (!mounted || list.isEmpty || _saver != null) return;
      setState(() => _saver = list..shuffle());
    });
  }

  /// TvMode.isTv as of the last build (detection ends after the first one).
  bool _builtForTv = false;

  void _onFocusChange() {
    if (!TvMode.isTv) return;
    if (!_builtForTv && mounted) setState(() {});
    _since = Duration.zero;
    if (!_ticker.isActive) _ticker.start();
    _measure();
    _maybeRescue();
  }

  /// A popup (sheet, dialog, playlist, ⋮ menu) opened with nothing focused
  /// in it, or a screen whose focused item went away: focus its first
  /// option, so the remote starts there and focus is never invisible.
  /// Close (✕) buttons are skipped. When the popup closes, Flutter hands
  /// focus back to the button that opened it.
  void _maybeRescue() {
    final p = FocusManager.instance.primaryFocus;
    if (p is! FocusScopeNode || p.focusedChild != null) return;
    Future.delayed(const Duration(milliseconds: 80), () {
      if (!mounted || FocusManager.instance.primaryFocus != p || p.focusedChild != null) return;
      final ctx = p.context;
      final route = ctx == null || !ctx.mounted ? null : ModalRoute.of(ctx);
      if (route == null || !route.isCurrent) return;
      tvFirstIn(p, skip: _isClose)?.requestFocus();
    });
  }

  static bool _isClose(FocusNode n) {
    final icon = n.context?.findAncestorWidgetOfExactType<IconButton>()?.icon;
    return icon is Icon && (icon.icon == Icons.close || icon.icon == Icons.close_rounded);
  }

  void _tick(Duration elapsed) {
    if (_since == Duration.zero) _since = elapsed;
    _measure();
    if (elapsed - _since > _follow) _ticker.stop();
  }

  void _measure() {
    final r = _focusedRect();
    if (r != _rect && mounted) setState(() => _rect = r);
  }

  Rect? _focusedRect() {
    final node = FocusManager.instance.primaryFocus;
    final ctx = node?.context;
    if (node == null || ctx == null || node is FocusScopeNode || !ctx.mounted) return null;
    // TV Home cards draw their own focus look.
    if (ctx.findAncestorWidgetOfExactType<TvFocusable>() != null) return null;
    final ro = ctx.findRenderObject();
    final me = _box.currentContext?.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize || me is! RenderBox || !me.hasSize) return null;
    final topLeft = me.globalToLocal(ro.localToGlobal(Offset.zero));
    final rect = topLeft & ro.size;
    // A node over (nearly) the whole screen — the video player's own key
    // handler — is not a control: no ring around the screen edge.
    final screen = me.size;
    if (rect.width * rect.height > screen.width * screen.height * 0.6) return null;
    return rect;
  }

  @override
  Widget build(BuildContext context) {
    final r = _rect;
    _builtForTv = TvMode.isTv;
    return Stack(
      key: _box,
      textDirection: TextDirection.ltr,
      fit: StackFit.expand,
      children: [
        // Directional navigation: a focused slider takes only ◀ ▶, so ▲ ▼
        // can always leave it (in the default mode it would trap them).
        // (Always wrapped, so the tree under it keeps its shape — and its
        // state — when TV detection finishes after the first frame.)
        // Overscan (TV Settings): the whole app a little smaller.
        DecoratedBox(
          decoration: BoxDecoration(color: TvMode.isTv ? Colors.black : null),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _poke(),
            onPointerHover: (_) => _poke(),
            child: Padding(
              padding: TvMode.isTv && TvPrefs.instance.overscan.value
                  ? EdgeInsets.symmetric(
                      horizontal: MediaQuery.sizeOf(context).width * 0.03,
                      vertical: MediaQuery.sizeOf(context).height * 0.03,
                    )
                  : EdgeInsets.zero,
              child: MediaQuery(
          data: TvMode.isTv
              ? MediaQuery.of(context).copyWith(navigationMode: NavigationMode.directional)
              : MediaQuery.of(context),
          child: widget.child,
        ),
            ),
          ),
        ),
        if (_saver != null) Positioned.fill(child: _Screensaver(photos: _saver!)),
        if (r != null)
          Positioned.fromRect(
            rect: r.inflate(6),
            // White ring inside a purple one: visible on dark and light
            // backgrounds alike, and it never covers the control itself.
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: kTvPurple, width: 2),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white, width: 3),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Screensaver extends StatefulWidget {
  const _Screensaver({required this.photos});
  final List<TvPhoto> photos;

  @override
  State<_Screensaver> createState() => _ScreensaverState();
}

class _ScreensaverState extends State<_Screensaver> {
  int _i = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(Duration(seconds: TvPrefs.instance.slideSecs.value), (_) {
      if (mounted) setState(() => _i = (_i + 1) % widget.photos.length);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = MediaQuery.of(context);
    final cap = (m.size.longestSide * m.devicePixelRatio).clamp(1280.0, 2560.0).round();
    return ColoredBox(
      color: Colors.black,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 900),
        child: TvPhotoImage(key: ValueKey(_i), photo: widget.photos[_i], size: cap, fit: BoxFit.contain),
      ),
    );
  }
}

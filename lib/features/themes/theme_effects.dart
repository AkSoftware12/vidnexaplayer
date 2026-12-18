import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import '../../VideoPLayer/live_video_players.dart';
import 'app_theme.dart';

/// A theme's background animation. Runs at ~30 fps, only while visible
/// (TickerMode stops it under a covering route and in the background) and
/// never while a video is playing. Nothing but a CustomPainter: no assets.
class ThemeEffectLayer extends StatefulWidget {
  const ThemeEffectLayer({
    super.key,
    required this.effect,
    required this.color,
    this.strength = 1,
  });

  final ThemeEffect effect;

  /// Main colour of the effect (the theme's accent or effect colour).
  final Color color;

  /// Scales every alpha; the small previews use a little more.
  final double strength;

  @override
  State<ThemeEffectLayer> createState() => _ThemeEffectLayerState();
}

class _ThemeEffectLayerState extends State<ThemeEffectLayer>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<double> _time = ValueNotifier<double>(0);
  Duration _last = Duration.zero;
  int _frames = 0;
  bool _videoPlaying = false;

  @override
  void initState() {
    super.initState();
    _videoPlaying = _anyVideoPlaying();
    _ticker = createTicker(_tick)..start();
  }

  void _tick(Duration elapsed) {
    // ~30 fps is plenty for these slow effects and halves the cost.
    if (elapsed - _last < const Duration(milliseconds: 33)) return;
    _last = elapsed;
    // Re-check the video players about once a second.
    if (++_frames % 30 == 0) _videoPlaying = _anyVideoPlaying();
    if (_videoPlaying) return;
    _time.value = elapsed.inMicroseconds / 1e6;
  }

  static bool _anyVideoPlaying() {
    try {
      return LiveVideoPlayers.alive.any((p) => p.state.playing);
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: ThemeEffectPainter(
            effect: widget.effect,
            color: widget.color,
            strength: widget.strength,
            time: _time,
          ),
        ),
      ),
    );
  }
}

/// Draws one frame of [effect] at [time] seconds.
class ThemeEffectPainter extends CustomPainter {
  ThemeEffectPainter({
    required this.effect,
    required this.color,
    required this.strength,
    required this.time,
  }) : super(repaint: time);

  final ThemeEffect effect;
  final Color color;
  final double strength;
  final ValueListenable<double> time;

  /// Stable pseudo-random number in [0, 1) for particle [i].
  static double _r(int i, int salt) {
    final v = math.sin(i * 12.9898 + salt * 78.233) * 43758.5453;
    return v - v.floorToDouble();
  }

  Color _c(Color c, double alpha) =>
      c.withValues(alpha: (alpha * strength).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = time.value;
    switch (effect) {
      case ThemeEffect.none:
        return;
      case ThemeEffect.rain:
        _rain(canvas, size, t);
      case ThemeEffect.floodlights:
        _beams(canvas, size, t, 0.07, wide: true);
      case ThemeEffect.stadium:
        _beams(canvas, size, t, 0.05, wide: false);
      case ThemeEffect.diya:
        _flames(canvas, size, t, count: 5, radius: 70);
      case ThemeEffect.diwali:
        _flames(canvas, size, t, count: 7, radius: 46);
        _sparks(canvas, size, t, 18);
      case ThemeEffect.vinyl:
        _vinyl(canvas, size, t);
      case ThemeEffect.stars:
        _stars(canvas, size, t, 90);
      case ThemeEffect.goldDust:
        _sparks(canvas, size, t, 40);
      case ThemeEffect.galaxy:
        _nebula(canvas, size, t);
        _stars(canvas, size, t, 60);
    }
  }

  // Slanted rain streaks falling down-left.
  void _rain(Canvas canvas, Size s, double t) {
    final paint = Paint()
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 70; i++) {
      final speed = 0.45 + _r(i, 2) * 0.55;
      final y = ((_r(i, 3) + t * speed) % 1.0) * (s.height + 60) - 30;
      final x = _r(i, 1) * s.width * 1.3 - y * 0.25;
      final len = 12 + _r(i, 4) * 16;
      paint.color = _c(color, 0.08 + _r(i, 5) * 0.12);
      canvas.drawLine(Offset(x, y), Offset(x - len * 0.25, y + len), paint);
    }
  }

  // Soft light beams from the top corners, swaying slowly.
  void _beams(Canvas canvas, Size s, double t, double alpha,
      {required bool wide}) {
    final corners = [Offset(s.width * 0.08, -10), Offset(s.width * 0.92, -10)];
    for (var i = 0; i < corners.length; i++) {
      final apex = corners[i];
      final dir = i == 0 ? 1.0 : -1.0;
      final base = math.pi / 2 - dir * 0.45;
      final angle = base + math.sin(t * 0.35 + i * 1.7) * 0.12;
      final spread = wide ? 0.20 : 0.13;
      final len = s.height * 0.95;
      final p1 = apex + Offset(math.cos(angle - spread), math.sin(angle - spread)) * len;
      final p2 = apex + Offset(math.cos(angle + spread), math.sin(angle + spread)) * len;
      final mid = apex + Offset(math.cos(angle), math.sin(angle)) * len;
      final path = Path()
        ..moveTo(apex.dx, apex.dy)
        ..lineTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.linear(
            apex,
            mid,
            [_c(color, alpha), _c(color, 0)],
          ),
      );
      // The lamp itself.
      canvas.drawCircle(
        apex + const Offset(0, 14),
        26,
        Paint()
          ..shader = ui.Gradient.radial(
            apex + const Offset(0, 14),
            26,
            [_c(color, alpha * 2.2), _c(color, 0)],
          ),
      );
    }
  }

  // Diya flames along the bottom, flickering.
  void _flames(Canvas canvas, Size s, double t,
      {required int count, required double radius}) {
    for (var i = 0; i < count; i++) {
      final x = s.width * (i + 0.5) / count;
      final y = s.height - 26 - _r(i, 7) * 18;
      final flicker = 0.75 +
          0.15 * math.sin(t * 5.3 + i * 2.1) +
          0.10 * math.sin(t * 8.7 + i);
      final r = radius * flicker;
      final c = Offset(x, y);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = ui.Gradient.radial(
            c,
            r,
            [_c(color, 0.16 * flicker), _c(color, 0)],
          ),
      );
      canvas.drawCircle(c, 2.4, Paint()..color = _c(color, 0.55 * flicker));
    }
  }

  // Small golden sparks rising and twinkling.
  void _sparks(Canvas canvas, Size s, double t, int count) {
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final speed = 0.03 + _r(i, 11) * 0.05;
      final y = s.height - ((_r(i, 12) + t * speed) % 1.0) * (s.height + 20);
      final x = _r(i, 13) * s.width + math.sin(t * 0.6 + i) * 10;
      final tw = 0.5 + 0.5 * math.sin(t * (1.2 + _r(i, 14) * 2) + i);
      paint.color = _c(color, 0.15 + 0.45 * tw);
      canvas.drawCircle(Offset(x, y), 0.8 + _r(i, 15) * 1.6, paint);
    }
  }

  // Slowly turning record grooves.
  void _vinyl(Canvas canvas, Size s, double t) {
    final c = Offset(s.width * 0.8, s.height * 0.62);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final maxR = s.shortestSide * 0.75;
    for (var r = 40.0; r < maxR; r += 18) {
      ring.color = _c(color, 0.05);
      canvas.drawCircle(c, r, ring);
    }
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 4; i++) {
      final r = 58.0 + i * 36;
      if (r > maxR) break;
      arc.color = _c(color, 0.12);
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        t * (0.25 + i * 0.05) + i * 1.3,
        0.9,
        false,
        arc,
      );
    }
  }

  // Twinkling stars.
  void _stars(Canvas canvas, Size s, double t, int count) {
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final tw = 0.5 + 0.5 * math.sin(t * (0.8 + _r(i, 21) * 1.5) + _r(i, 22) * 6.28);
      paint.color = _c(const Color(0xFFFFFFFF), 0.15 + 0.55 * tw);
      canvas.drawCircle(
        Offset(_r(i, 23) * s.width, _r(i, 24) * s.height),
        0.6 + _r(i, 25) * 1.2,
        paint,
      );
    }
  }

  // Two faint clouds of colour orbiting slowly.
  void _nebula(Canvas canvas, Size s, double t) {
    for (var i = 0; i < 2; i++) {
      final a = t * 0.05 + i * math.pi;
      final c = Offset(
        s.width * (0.5 + 0.3 * math.cos(a)),
        s.height * (0.4 + 0.2 * math.sin(a)),
      );
      final r = s.shortestSide * 0.6;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = ui.Gradient.radial(c, r, [_c(color, 0.08), _c(color, 0)]),
      );
    }
  }

  @override
  bool shouldRepaint(ThemeEffectPainter old) =>
      old.effect != effect || old.color != color || old.strength != strength;
}

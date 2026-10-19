import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'music_ui.dart';
import 'player_themes.dart';

/// How a player theme lays out the big area above the song title, and the
/// style of its transport buttons. Each theme picks one, so switching theme
/// changes the player's look, not only its colours.
enum PlayerLayout {
  /// Vinyl record and tonearm.
  vinyl,

  /// Big album-cover card that shrinks back when paused.
  cover,

  /// Round artwork inside a neon progress ring you drag to seek.
  ring,

  /// Retro cassette whose tape winds from one reel to the other.
  cassette,

  /// The cover blurred across the whole screen, glass buttons on top.
  immersive,

  /// Shiny CD over a row of equaliser bars, outline buttons.
  cd,
}

/// The song's cover, or a gradient tile with a note when it has none.
class PlayerArtwork extends StatelessWidget {
  const PlayerArtwork({
    super.key,
    required this.songId,
    required this.size,
    this.circle = false,
    this.radius = 0,
  });

  final int? songId;
  final double size;
  final bool circle;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = MusicPalette.of(context);
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: p.labelGradient,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
      ),
      child: Icon(
        Icons.music_note_rounded,
        color: Colors.white,
        size: size * 0.38,
      ),
    );

    final id = songId;
    if (id == null || id <= 0) return fallback;

    return FutureBuilder<Uint8List?>(
      future: MusicArtwork.bytes(id),
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null || bytes.isEmpty) return fallback;
        final image = Image.memory(
          bytes,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => fallback,
        );
        return circle
            ? ClipOval(child: image)
            : ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: image,
              );
      },
    );
  }
}

/// Keeps an [AnimationController] spinning while [playing].
mixin _Spinner<T extends StatefulWidget>
    on State<T>, SingleTickerProviderStateMixin<T> {
  late final AnimationController spin = AnimationController(
    vsync: this,
    duration: spinPeriod,
  );

  Duration get spinPeriod;
  bool get playing;

  @override
  void initState() {
    super.initState();
    if (playing) spin.repeat();
  }

  void syncSpin() {
    if (playing && !spin.isAnimating) {
      spin.repeat();
    } else if (!playing && spin.isAnimating) {
      spin.stop();
    }
  }

  @override
  void dispose() {
    spin.dispose();
    super.dispose();
  }
}

// ---------------------------------------------------------------------------
// Cover
// ---------------------------------------------------------------------------

/// Album cover card. [glass] gives it the frosted border the immersive layout
/// uses over its blurred background.
class CoverHero extends StatelessWidget {
  const CoverHero({
    super.key,
    required this.size,
    required this.playing,
    required this.songId,
    this.glass = false,
  });

  final double size;
  final bool playing;
  final int? songId;
  final bool glass;

  @override
  Widget build(BuildContext context) {
    final p = MusicPalette.of(context);
    final radius = size * 0.08;
    return AnimatedScale(
      scale: playing ? 1.0 : 0.86,
      duration: const Duration(milliseconds: 450),
      curve: playing ? Curves.easeOutBack : Curves.easeOut,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: glass
              ? Border.all(
                  color: Colors.white.withValues(alpha: 0.35),
                  width: 1.5,
                )
              : null,
          boxShadow: [
            BoxShadow(
              color: (glass ? Colors.black : p.accent2).withValues(alpha: 0.35),
              blurRadius: size * 0.12,
              offset: Offset(0, size * 0.06),
            ),
          ],
        ),
        child: PlayerArtwork(songId: songId, size: size, radius: radius),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Neon ring
// ---------------------------------------------------------------------------

/// Round, slowly turning artwork inside a progress ring. Drag around the
/// ring to seek; [onSeek] gets the chosen fraction when the finger lifts.
class RingHero extends StatefulWidget {
  const RingHero({
    super.key,
    required this.size,
    required this.playing,
    required this.songId,
    required this.progress,
    required this.onSeek,
  });

  final double size;
  final bool playing;
  final int? songId;
  final double progress;
  final ValueChanged<double> onSeek;

  @override
  State<RingHero> createState() => _RingHeroState();
}

class _RingHeroState extends State<RingHero>
    with SingleTickerProviderStateMixin, _Spinner<RingHero> {
  double? _drag;

  @override
  Duration get spinPeriod => const Duration(seconds: 20);
  @override
  bool get playing => widget.playing;

  @override
  void didUpdateWidget(covariant RingHero old) {
    super.didUpdateWidget(old);
    syncSpin();
  }

  double _fractionAt(Offset local) {
    final c = Offset(widget.size / 2, widget.size / 2);
    final v = local - c;
    // 0 at 12 o'clock, growing clockwise.
    var a = math.atan2(v.dx, -v.dy);
    if (a < 0) a += 2 * math.pi;
    return a / (2 * math.pi);
  }

  @override
  Widget build(BuildContext context) {
    final p = MusicPalette.of(context);
    final s = widget.size;
    final value = (_drag ?? widget.progress).clamp(0.0, 1.0);

    return GestureDetector(
      onPanStart: (d) => setState(() => _drag = _fractionAt(d.localPosition)),
      onPanUpdate: (d) => setState(() => _drag = _fractionAt(d.localPosition)),
      onPanEnd: (_) {
        final f = _drag;
        setState(() => _drag = null);
        if (f != null) widget.onSeek(f);
      },
      child: SizedBox.square(
        dimension: s,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Neon glow.
            Container(
              width: s * 0.8,
              height: s * 0.8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: p.accent.withValues(alpha: 0.35),
                    blurRadius: s * 0.12,
                  ),
                  BoxShadow(
                    color: p.seek.first.withValues(alpha: 0.25),
                    blurRadius: s * 0.2,
                  ),
                ],
              ),
            ),
            CustomPaint(
              size: Size.square(s),
              painter: _RingPainter(
                progress: value,
                track: p.track,
                colors: p.seek,
                thumb: p.accent,
              ),
            ),
            RotationTransition(
              turns: spin,
              child: PlayerArtwork(
                songId: widget.songId,
                size: s * 0.74,
                circle: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.track,
    required this.colors,
    required this.thumb,
  });

  final double progress;
  final Color track;
  final List<Color> colors;
  final Color thumb;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final stroke = size.width * 0.035;
    final r = size.width / 2 - stroke * 1.4;
    final rect = Rect.fromCircle(center: c, radius: r);

    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track,
    );

    final sweep = 2 * math.pi * progress;
    if (sweep > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..shader = SweepGradient(
            colors: colors,
            startAngle: 0,
            endAngle: 2 * math.pi,
            transform: const GradientRotation(-math.pi / 2),
          ).createShader(rect),
      );
    }

    final a = -math.pi / 2 + sweep;
    final t = c + Offset(math.cos(a), math.sin(a)) * r;
    canvas.drawCircle(t, stroke * 1.25, Paint()..color = Colors.white);
    canvas.drawCircle(t, stroke * 0.8, Paint()..color = thumb);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.progress != progress || old.track != track || old.thumb != thumb;
}

// ---------------------------------------------------------------------------
// Cassette
// ---------------------------------------------------------------------------

/// A cassette tape. The reels turn while playing, and the tape moves from the
/// left reel to the right one as the song progresses.
class CassetteHero extends StatefulWidget {
  const CassetteHero({
    super.key,
    required this.width,
    required this.playing,
    required this.progress,
    required this.title,
  });

  final double width;
  final bool playing;
  final double progress;
  final String title;

  @override
  State<CassetteHero> createState() => _CassetteHeroState();
}

class _CassetteHeroState extends State<CassetteHero>
    with SingleTickerProviderStateMixin, _Spinner<CassetteHero> {
  @override
  Duration get spinPeriod => const Duration(milliseconds: 2400);
  @override
  bool get playing => widget.playing;

  @override
  void didUpdateWidget(covariant CassetteHero old) {
    super.didUpdateWidget(old);
    syncSpin();
  }

  @override
  Widget build(BuildContext context) {
    final p = MusicPalette.of(context);
    final w = widget.width;
    final h = w / 1.58;

    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(w * 0.05),
        border: Border.all(color: p.border, width: 2),
        boxShadow: [
          BoxShadow(
            color: p.accent2.withValues(alpha: 0.28),
            blurRadius: w * 0.08,
            offset: Offset(0, w * 0.04),
          ),
        ],
      ),
      padding: EdgeInsets.all(w * 0.045),
      child: Column(
        children: [
          // Label strip.
          Container(
            height: h * 0.2,
            padding: EdgeInsets.symmetric(horizontal: w * 0.04),
            decoration: BoxDecoration(
              gradient: p.labelGradient,
              borderRadius: BorderRadius.circular(w * 0.025),
            ),
            child: Row(
              children: [
                Text(
                  'A',
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: h * 0.1,
                  ),
                ),
                SizedBox(width: w * 0.03),
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: h * 0.07,
                    ),
                  ),
                ),
                Text(
                  'C-60',
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    color: Colors.white.withValues(alpha: 0.85),
                    fontWeight: FontWeight.w800,
                    fontSize: h * 0.06,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: h * 0.05),
          Expanded(
            child: AnimatedBuilder(
              animation: spin,
              builder: (context, _) => CustomPaint(
                size: Size.infinite,
                painter: _CassettePainter(
                  angle: spin.value * 2 * math.pi,
                  progress: widget.progress.clamp(0.0, 1.0),
                  window: p.dark
                      ? const Color(0xFF07070C)
                      : const Color(0xFF1B1B24),
                  tape: const Color(0xFF3B2A22),
                  hub: Colors.white,
                  accent: p.accent,
                  body: p.softTint,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CassettePainter extends CustomPainter {
  _CassettePainter({
    required this.angle,
    required this.progress,
    required this.window,
    required this.tape,
    required this.hub,
    required this.accent,
    required this.body,
  });

  final double angle;
  final double progress;
  final Color window;
  final Color tape;
  final Color hub;
  final Color accent;
  final Color body;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Tape window.
    final win = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.1, 0, w * 0.8, h * 0.72),
      Radius.circular(h * 0.36),
    );
    canvas.drawRRect(win, Paint()..color = window);

    final cy = h * 0.36;
    final left = Offset(w * 0.3, cy);
    final right = Offset(w * 0.7, cy);
    final minR = h * 0.13;
    final maxR = h * 0.32;
    final leftR = minR + (maxR - minR) * (1 - progress);
    final rightR = minR + (maxR - minR) * progress;

    final tapePaint = Paint()..color = tape;
    canvas.drawCircle(left, leftR, tapePaint);
    canvas.drawCircle(right, rightR, tapePaint);

    // Tape running between the reels along the bottom of the window.
    canvas.drawLine(
      Offset(left.dx, cy + leftR),
      Offset(right.dx, cy + rightR),
      Paint()
        ..color = tape
        ..strokeWidth = h * 0.02,
    );

    _hub(canvas, left, minR);
    _hub(canvas, right, minR);

    // Bottom trapezoid with guide holes.
    final path = Path()
      ..moveTo(w * 0.22, h)
      ..lineTo(w * 0.28, h * 0.8)
      ..lineTo(w * 0.72, h * 0.8)
      ..lineTo(w * 0.78, h)
      ..close();
    canvas.drawPath(path, Paint()..color = body);
    for (final x in [0.36, 0.45, 0.55, 0.64]) {
      canvas.drawCircle(
        Offset(w * x, h * 0.9),
        h * 0.025,
        Paint()..color = window,
      );
    }
  }

  void _hub(Canvas canvas, Offset c, double r) {
    canvas.drawCircle(c, r * 0.85, Paint()..color = hub);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    final tooth = Paint()..color = accent;
    for (var i = 0; i < 6; i++) {
      canvas.rotate(math.pi / 3);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(0, -r * 0.5),
            width: r * 0.2,
            height: r * 0.34,
          ),
          Radius.circular(r * 0.06),
        ),
        tooth,
      );
    }
    canvas.restore();
    canvas.drawCircle(c, r * 0.22, Paint()..color = window);
  }

  @override
  bool shouldRepaint(covariant _CassettePainter old) =>
      old.angle != angle || old.progress != progress || old.accent != accent;
}

// ---------------------------------------------------------------------------
// Immersive
// ---------------------------------------------------------------------------

/// The cover, blurred and darkened, filling the whole screen. Falls back to
/// the theme's glows for a song without artwork.
class ImmersiveBackground extends StatelessWidget {
  const ImmersiveBackground({super.key, required this.songId});

  final int? songId;

  @override
  Widget build(BuildContext context) {
    final p = MusicPalette.of(context);
    final id = songId;
    final glows = const MusicBackdrop();
    if (id == null || id <= 0) return glows;

    return FutureBuilder<Uint8List?>(
      future: MusicArtwork.bytes(id),
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null || bytes.isEmpty) return glows;
        return Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: p.background),
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40),
              child: Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    p.background.withValues(alpha: 0.35),
                    p.background.withValues(alpha: 0.75),
                    p.background.withValues(alpha: 0.95),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// CD + equaliser
// ---------------------------------------------------------------------------

/// A shiny compact disc with the cover on its label, over a row of bars that
/// bounce while the song plays. The bars are decoration, not a real
/// spectrum.
class CdHero extends StatefulWidget {
  const CdHero({
    super.key,
    required this.size,
    required this.playing,
    required this.songId,
  });

  final double size;
  final bool playing;
  final int? songId;

  @override
  State<CdHero> createState() => _CdHeroState();
}

class _CdHeroState extends State<CdHero>
    with SingleTickerProviderStateMixin, _Spinner<CdHero> {
  @override
  Duration get spinPeriod => const Duration(seconds: 4);
  @override
  bool get playing => widget.playing;

  @override
  void didUpdateWidget(covariant CdHero old) {
    super.didUpdateWidget(old);
    syncSpin();
  }

  @override
  Widget build(BuildContext context) {
    final p = MusicPalette.of(context);
    final s = widget.size;
    final disc = s * 0.8;

    return SizedBox(
      width: s,
      height: s,
      child: Column(
        children: [
          Container(
            width: disc,
            height: disc,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: p.accent.withValues(alpha: 0.30),
                  blurRadius: disc * 0.12,
                ),
              ],
            ),
            child: RotationTransition(
              turns: spin,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(size: Size.square(disc), painter: _CdPainter()),
                  PlayerArtwork(
                    songId: widget.songId,
                    size: disc * 0.36,
                    circle: true,
                  ),
                  Container(
                    width: disc * 0.1,
                    height: disc * 0.1,
                    decoration: BoxDecoration(
                      color: p.background,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white54, width: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          SizedBox(
            height: s * 0.13,
            width: disc,
            child: AnimatedBuilder(
              animation: spin,
              builder: (context, _) => CustomPaint(
                painter: _BarsPainter(
                  t: spin.value,
                  playing: widget.playing,
                  gradient: p.seekGradient,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CdPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final rect = Rect.fromCircle(center: c, radius: r);

    canvas.drawCircle(c, r, Paint()..color = const Color(0xFFD9DBE3));
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = SweepGradient(
          colors: [
            const Color(0xFFFFB3D9).withValues(alpha: 0.75),
            const Color(0xFFB3E5FF).withValues(alpha: 0.75),
            const Color(0xFFFFF3B0).withValues(alpha: 0.75),
            const Color(0xFFC7B3FF).withValues(alpha: 0.75),
            const Color(0xFFB3FFD9).withValues(alpha: 0.75),
            const Color(0xFFFFB3D9).withValues(alpha: 0.75),
          ],
        ).createShader(rect),
    );
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6;
    for (double rr = r * 0.25; rr < r; rr += r * 0.035) {
      ring.color = Colors.white.withValues(alpha: 0.25);
      canvas.drawCircle(c, rr, ring);
    }
    canvas.drawCircle(
      c,
      r - 1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: 0.7),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.t,
    required this.playing,
    required this.gradient,
  });

  final double t;
  final bool playing;
  final Gradient gradient;

  static const int _bars = 24;

  @override
  void paint(Canvas canvas, Size size) {
    final gap = size.width * 0.012;
    final bw = (size.width - gap * (_bars - 1)) / _bars;
    final paint = Paint()..shader = gradient.createShader(Offset.zero & size);
    for (var i = 0; i < _bars; i++) {
      final wave = playing
          ? 0.25 +
                0.75 *
                    (0.5 +
                        0.5 *
                            math.sin(t * 2 * math.pi * 3 + i * 0.7) *
                            math.cos(t * 2 * math.pi * 2 + i * 0.3))
          : 0.12;
      final bh = size.height * wave.clamp(0.08, 1.0);
      final x = i * (bw + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, size.height - bh, bw, bh),
          Radius.circular(bw / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BarsPainter old) =>
      old.t != t || old.playing != playing;
}

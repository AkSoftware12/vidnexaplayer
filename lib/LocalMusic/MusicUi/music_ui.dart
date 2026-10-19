import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:on_audio_query_forked/on_audio_query.dart';

import '../../Utils/app_palette.dart';
import '../../ads/ads_manager.dart';
import 'player_themes.dart';

/// Colours for the music surfaces (Library tab, full player, queue).
///
/// Light is the lavender / pink / orange "Vidnexa Music" look; dark keeps the
/// same accents over the app's slate surfaces so the tab doesn't glare when
/// the rest of the app is dark.
class MusicColors {
  MusicColors._();

  static const Color pink = Color(0xFFF0287A);
  static const Color magenta = Color(0xFFB03AE8);
  static const Color violet = Color(0xFF7B3FE4);
  static const Color orange = Color(0xFFFF8A3D);
  static const Color blue = Color(0xFF4F8BFF);
  static const Color teal = Color(0xFF14B8A6);
  static const Color green = Color(0xFF22C55E);

  static bool get _dark => AppPalette.isDark;

  /// Same as the app's page colour, so the Music tab meets the home app bar's
  /// gradient (which fades into [AppPalette.surface]) without a seam.
  static Color get background => AppPalette.surface;
  static Color get card => _dark ? const Color(0xFF1E293B) : Colors.white;
  static Color get ink => _dark ? Colors.white : const Color(0xFF14142B);
  static Color get muted =>
      _dark ? Colors.white60 : const Color(0xFF8A8AA3);
  static Color get border =>
      _dark ? Colors.white12 : const Color(0xFFE6E2F2);
  static Color get track =>
      _dark ? Colors.white12 : const Color(0xFFE4E1EE);
  static Color get softTint =>
      _dark ? const Color(0xFF283548) : const Color(0xFFF3EEFB);

  /// Shadow for the white cards and round buttons.
  static List<BoxShadow> get cardShadow => [
        BoxShadow(
          color: _dark
              ? Colors.black.withValues(alpha: 0.30)
              : const Color(0xFF6D4BB5).withValues(alpha: 0.08),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ];
}

class MusicGradients {
  MusicGradients._();

  /// Hero cards ("Continue listening", "Now playing").
  static const LinearGradient hero = LinearGradient(
    colors: [Color(0xFF8B3FE6), MusicColors.pink, MusicColors.orange],
    stops: [0.0, 0.55, 1.0],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Big play button.
  static const LinearGradient play = LinearGradient(
    colors: [MusicColors.pink, MusicColors.magenta],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Seek bar.
  static const LinearGradient seek = LinearGradient(
    colors: [MusicColors.blue, MusicColors.magenta, MusicColors.pink],
  );

  /// Record label.
  static const LinearGradient label = LinearGradient(
    colors: [MusicColors.pink, MusicColors.magenta, MusicColors.blue],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const List<LinearGradient> _tiles = [
    LinearGradient(colors: [Color(0xFFFF5B5B), Color(0xFFFFA24C)]),
    LinearGradient(colors: [Color(0xFF3B82F6), Color(0xFF8B5CF6)]),
    LinearGradient(colors: [Color(0xFF0EA5A4), Color(0xFF34D399)]),
    LinearGradient(colors: [Color(0xFFA855F7), Color(0xFFEC4899)]),
    LinearGradient(colors: [Color(0xFFF97316), Color(0xFFEF4444)]),
  ];

  /// Per-song tile colour, stable across screens for the same song.
  static LinearGradient tile(int seed) => LinearGradient(
        colors: _tiles[seed.abs() % _tiles.length].colors,
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
}

class MusicFormat {
  MusicFormat._();

  static String duration(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  static String millis(int? ms) =>
      ms == null ? '--:--' : duration(Duration(milliseconds: ms));

  /// MediaStore reports a missing artist as the literal `<unknown>`.
  static String artist(String? artist, String unknown) {
    if (artist == null) return unknown;
    final a = artist.trim();
    if (a.isEmpty || a == '<unknown>') return unknown;
    return a;
  }
}

/// Artwork bytes per song, shared by every music surface so the same cover
/// isn't decoded from the platform channel on each rebuild. Capped so a long
/// session can't grow it unboundedly — a full clear-on-overflow is enough.
class MusicArtwork {
  MusicArtwork._();

  static final OnAudioQuery _query = OnAudioQuery();
  static final Map<int, Future<Uint8List?>> _cache = {};
  static const int _limit = 300;

  static Future<Uint8List?> bytes(int songId) {
    final cached = _cache[songId];
    if (cached != null) return cached;
    if (_cache.length >= _limit) _cache.clear();

    final future = _query
        .queryArtwork(songId, ArtworkType.AUDIO, size: 800, quality: 100)
        .catchError((_) => null);
    _cache[songId] = future;
    return future;
  }
}

/// Soft colour glows behind the music screens, in the nearest
/// [MusicPalette] (the full player's theme, or the standard look).
class MusicBackdrop extends StatelessWidget {
  const MusicBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final p = MusicPalette.of(context);
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: p.background),
          _glow(const Alignment(-1.2, -1.0), p.glows[0]),
          _glow(const Alignment(1.3, -0.2), p.glows[1]),
          _glow(const Alignment(-1.2, 1.1), p.glows[2]),
        ],
      ),
    );
  }

  /// [color] carries its own opacity.
  Widget _glow(Alignment alignment, Color color) {
    return Align(
      alignment: alignment,
      child: Container(
        width: 380,
        height: 380,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ),
        ),
      ),
    );
  }
}

/// Small native ad pinned under the full player and queue. Falls back to a
/// banner, then a house ad, and disappears for premium users.
class MusicNativeAdBar extends StatelessWidget {
  const MusicNativeAdBar({super.key});

  @override
  Widget build(BuildContext context) {
    return const SafeArea(
      top: false,
      child: HybridAdSlot(
        templateType: TemplateType.small,
        padding: EdgeInsets.fromLTRB(12, 10, 12, 6),
      ),
    );
  }
}

/// Rounded white square button used in the music screens' headers.
class MusicSquareButton extends StatelessWidget {
  const MusicSquareButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 42,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback onTap;
  final double size;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final p = MusicPalette.of(context);
    final button = Material(
      color: p.card,
      borderRadius: BorderRadius.circular(size * 0.32),
      child: InkWell(
        borderRadius: BorderRadius.circular(size * 0.32),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, size: size * 0.5, color: p.ink),
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.32),
        boxShadow: p.cardShadow,
      ),
      child: tooltip == null ? button : Tooltip(message: tooltip!, child: button),
    );
  }
}

/// The little "▮▮▮" equaliser mark in front of the caps labels.
class MusicBarsMark extends StatelessWidget {
  const MusicBarsMark({super.key, required this.color, this.height = 9});

  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final f in const [0.55, 1.0, 0.75])
          Container(
            width: 2.2,
            height: height * f,
            margin: const EdgeInsets.only(right: 1.6),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
      ],
    );
  }
}

/// Song artwork when the file has one, otherwise a coloured tile with a note.
class MusicSongThumb extends StatelessWidget {
  const MusicSongThumb({
    super.key,
    required this.songId,
    this.size = 46,
    this.label,
  });

  final int songId;
  final double size;

  /// Shown instead of the note on the fallback tile (queue position numbers).
  final String? label;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.28);
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: MusicGradients.tile(songId),
        borderRadius: radius,
      ),
      alignment: Alignment.center,
      child: label != null
          ? Text(
              label!,
              style: TextStyle(
                fontFamily: 'Poppins',
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: size * 0.32,
              ),
            )
          : Icon(Icons.music_note_rounded, color: Colors.white, size: size * 0.48),
    );

    // Numbered tiles stay plain tiles: the number is the point there.
    if (label != null || songId <= 0) return fallback;

    return FutureBuilder<Uint8List?>(
      future: MusicArtwork.bytes(songId),
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null || bytes.isEmpty) return fallback;
        return ClipRRect(
          borderRadius: radius,
          child: Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            cacheWidth: (size * 3).round(),
            errorBuilder: (_, __, ___) => fallback,
          ),
        );
      },
    );
  }
}

/// One row of a song list: number, thumb, title, subtitle, trailing.
class MusicSongTile extends StatelessWidget {
  const MusicSongTile({
    super.key,
    required this.songId,
    required this.title,
    required this.subtitle,
    this.number,
    this.trailing,
    this.onTap,
    this.active = false,
    this.thumbLabel,
  });

  final int songId;
  final String title;
  final String subtitle;
  final int? number;

  /// Text on the thumb instead of the artwork (queue positions).
  final String? thumbLabel;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// The song currently playing: pink title and bars instead of its number.
  final bool active;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
        child: Row(
          children: [
            if (number != null)
              SizedBox(
                width: 30,
                child: active
                    ? const MusicBarsMark(color: MusicColors.pink, height: 12)
                    : Text(
                        number!.toString().padLeft(2, '0'),
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          color: MusicColors.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            MusicSongThumb(songId: songId, label: thumbLabel),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      color: active ? MusicColors.pink : MusicColors.ink,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      color: MusicColors.muted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// A spinning vinyl record. Shows the song's cover on the label when it has
/// one, otherwise the Vidnexa label.
class VinylDisc extends StatefulWidget {
  const VinylDisc({
    super.key,
    required this.size,
    required this.playing,
    this.songId,
    this.showLabelText = true,
  });

  final double size;
  final bool playing;
  final int? songId;
  final bool showLabelText;

  @override
  State<VinylDisc> createState() => _VinylDiscState();
}

class _VinylDiscState extends State<VinylDisc>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );

  @override
  void initState() {
    super.initState();
    if (widget.playing) _spin.repeat();
  }

  @override
  void didUpdateWidget(covariant VinylDisc old) {
    super.didUpdateWidget(old);
    if (widget.playing && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!widget.playing && _spin.isAnimating) {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final p = MusicPalette.of(context);
    final labelSize = s * 0.38;

    return SizedBox(
      width: s,
      height: s,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Shadow stays put while the record turns.
          Container(
            width: s,
            height: s,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: p.accent.withValues(alpha: 0.25),
                  blurRadius: s * 0.14,
                  offset: Offset(0, s * 0.05),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: s * 0.06,
                  offset: Offset(0, s * 0.03),
                ),
              ],
            ),
          ),
          RotationTransition(
            turns: _spin,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(size: Size.square(s), painter: _VinylPainter()),
                _label(labelSize),
              ],
            ),
          ),
          // Spindle hole.
          Container(
            width: s * 0.045,
            height: s * 0.045,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.black26, width: 0.6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(double size) {
    final plain = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: MusicPalette.of(context).labelGradient,
      ),
      child: widget.showLabelText && size > 70
          ? Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'VIDNEXA',
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    color: Colors.white,
                    fontSize: size * 0.10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: size * 0.02,
                  ),
                ),
                SizedBox(height: size * 0.22),
                Text(
                  'SIDE A · 33⅓',
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: size * 0.06,
                    fontWeight: FontWeight.w700,
                    letterSpacing: size * 0.01,
                  ),
                ),
              ],
            )
          : null,
    );

    final id = widget.songId;
    if (id == null || id <= 0) return plain;

    return FutureBuilder<Uint8List?>(
      future: MusicArtwork.bytes(id),
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null || bytes.isEmpty) return plain;
        return ClipOval(
          child: Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => plain,
          ),
        );
      },
    );
  }
}

class _VinylPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;

    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFF26262C), Color(0xFF111115), Color(0xFF1D1D23)],
          stops: [0.0, 0.75, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // Grooves.
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.6, r * 0.006);
    var i = 0;
    for (double rr = r * 0.40; rr < r * 0.97; rr += r * 0.022) {
      groove.color = Colors.white.withValues(alpha: i.isEven ? 0.05 : 0.025);
      canvas.drawCircle(c, rr, groove);
      i++;
    }

    // Light catching the grooves; turns with the record.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = SweepGradient(
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.10),
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.07),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.10, 0.22, 0.50, 0.62, 0.74],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// The turntable arm in the full player's top-right corner. Swings onto the
/// record while playing and lifts off when paused.
class Tonearm extends StatelessWidget {
  const Tonearm({super.key, required this.size, required this.playing});

  final double size;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: playing ? 0.30 : 0.06),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeInOutCubic,
      builder: (context, angle, _) => CustomPaint(
        size: Size.square(size),
        painter: _TonearmPainter(
          angle: angle,
          arm: MusicPalette.of(context).arm,
          head: MusicPalette.of(context).accent,
        ),
      ),
    );
  }
}

class _TonearmPainter extends CustomPainter {
  _TonearmPainter({required this.angle, required this.arm, required this.head});

  final double angle;
  final Color arm;
  final Color head;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final pivot = Offset(w * 0.93, w * 0.07);
    final length = w * 0.58;
    final end = pivot + Offset(-math.sin(angle) * length, math.cos(angle) * length);

    canvas.drawLine(
      pivot,
      end,
      Paint()
        ..color = arm
        ..strokeWidth = w * 0.012
        ..strokeCap = StrokeCap.round,
    );

    // Head.
    canvas.save();
    canvas.translate(end.dx, end.dy);
    canvas.rotate(angle + 0.5);
    final headRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: w * 0.045, height: w * 0.075),
      Radius.circular(w * 0.012),
    );
    canvas.drawRRect(headRect, Paint()..color = head);
    canvas.restore();

    // Pivot.
    canvas.drawCircle(
      pivot,
      w * 0.05,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.15)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawCircle(pivot, w * 0.045, Paint()..color = Colors.white);
    canvas.drawCircle(pivot, w * 0.022, Paint()..color = const Color(0xFF2A2A40));
  }

  @override
  bool shouldRepaint(covariant _TonearmPainter old) =>
      old.angle != angle || old.arm != arm || old.head != head;
}

/// Seek-bar track: blue → purple → pink up to the thumb.
class GradientSliderTrack extends SliderTrackShape with BaseSliderTrackShape {
  const GradientSliderTrack({required this.gradient, required this.inactive});

  final Gradient gradient;
  final Color inactive;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final radius = Radius.circular(rect.height / 2);
    final canvas = context.canvas;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, radius),
      Paint()..color = inactive,
    );
    final active = Rect.fromLTRB(
      rect.left,
      rect.top,
      thumbCenter.dx.clamp(rect.left, rect.right),
      rect.bottom,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(active, radius),
      Paint()..shader = gradient.createShader(rect),
    );
  }

  @override
  bool get isRounded => true;
}

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

export 'tv_strings.dart';

// The TV look (design canvas): deep indigo background, lighter purple cards,
// a bright violet for the selected item and yellow progress lines.
const kTvPurple = Color(0xFF7B2DFF);
const kTvBg = Color(0xFF1E0870);
const kTvCard = Color(0xFF3F1FA4);
const kTvChip = Color(0xFF583BB4);
const kTvYellow = Color(0xFFF3B343);
const kTvBgGradient = LinearGradient(
  colors: [Color(0xFF170559), Color(0xFF2A0A93)],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

/// Space kept free at the screen edges (TV overscan).
const double kTvSafe = 48;

/// Text on the design canvas (see [TvCanvas]: sizes are canvas pixels).
const TextStyle kTvTitle = TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 40, fontWeight: FontWeight.w800);
const TextStyle kTvBody = TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 30, fontWeight: FontWeight.w600);
const TextStyle kTvMuted = TextStyle(fontFamily: 'Poppins', color: Colors.white70, fontSize: 24);
const TextStyle kTvBold = TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800);

TextStyle tvStyle(double size, {FontWeight weight = FontWeight.w600, Color color = Colors.white}) =>
    TextStyle(fontFamily: 'Poppins', color: color, fontSize: size, fontWeight: weight);

/// Every TV screen is laid out on the 2000 × 1125 design canvas and scaled
/// to the real screen, so it looks like the design on 720p, 1080p and 4K
/// boxes alike. Focus, scrolling and taps all work through the scale.
class TvCanvas extends StatelessWidget {
  const TvCanvas({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(width: 2000, height: 1125, child: child),
      );
}

/// The indigo gradient every TV screen sits on.
class TvBackground extends StatelessWidget {
  const TvBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      DecoratedBox(decoration: const BoxDecoration(gradient: kTvBgGradient), child: child);
}

/// Anything the remote can reach: on focus a 3 px white border, a soft
/// purple glow and 1.05× scale; OK / Enter / Select activates it.
class TvFocusable extends StatefulWidget {
  const TvFocusable({
    super.key,
    required this.child,
    required this.onTap,
    this.autofocus = false,
    this.radius = 28,
    this.focusNode,
    this.onFocus,
    this.scale = 1.05,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool autofocus;
  final double radius;
  final FocusNode? focusNode;
  final VoidCallback? onFocus;
  final double scale;

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return FocusableActionDetector(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      // Focus, not "focus highlight": the highlight mode starts as touch on
      // Android, which hid the ring on the card focused at start-up.
      onFocusChange: (f) {
        if (!mounted) return;
        setState(() => _focused = f);
        if (f) {
          widget.onFocus?.call();
          // Keep the focused card on screen inside scrolling rows.
          Scrollable.ensureVisible(context, alignment: 0.5, duration: const Duration(milliseconds: 180));
        }
      },
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
          widget.onTap?.call();
          return null;
        }),
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _focused ? widget.scale : 1,
          duration: const Duration(milliseconds: 140),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.radius),
              border: Border.all(color: _focused ? Colors.white : Colors.transparent, width: 6),
              boxShadow: _focused
                  ? [BoxShadow(color: kTvPurple.withValues(alpha: 0.75), blurRadius: 44, spreadRadius: 4)]
                  : const [],
            ),
            child: ClipRRect(borderRadius: BorderRadius.circular(widget.radius - 5), child: widget.child),
          ),
        ),
      ),
    );
  }
}

/// A rounded pill (tabs, buttons, value chips). [selected] = white with dark
/// text, else purple.
class TvPill extends StatelessWidget {
  const TvPill(this.label, {super.key, this.selected = false, this.icon, this.color});
  final String label;
  final bool selected;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? const Color(0xFF2A0A93) : Colors.white;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 16),
      decoration: BoxDecoration(
        color: selected ? Colors.white : (color ?? kTvCard),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, color: fg, size: 32), const SizedBox(width: 10)],
        Text(label, style: tvStyle(30, weight: FontWeight.w700, color: fg)),
      ]),
    );
  }
}

/// Back inside a tab: the open tab may claim it (go up a level) before Back
/// moves focus to the menu. Set by a tab while it has somewhere to go back to.
class TvBack {
  static bool Function()? handler;
}

/// A short message at the bottom of the screen.
void tvToast(BuildContext context, String text) =>
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));

TraversalDirection? _dirOf(LogicalKeyboardKey k) => switch (k) {
      LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
      LogicalKeyboardKey.arrowRight => TraversalDirection.right,
      LogicalKeyboardKey.arrowUp => TraversalDirection.up,
      LogicalKeyboardKey.arrowDown => TraversalDirection.down,
      _ => null,
    };

/// Arrow keys inside a TV content area (a FocusScope):
/// * inside a [TvRow] ◀ ▶ move along the row and never jump to another one;
///   ▲ ▼ go to the nearest row or item above / below, back to the card that
///   row had focused last;
/// * ◀ with nothing further left calls [onLeftEdge] (back to the menu);
/// * nothing ever moves focus out of the area by accident.
KeyEventResult tvAreaKey(FocusScopeNode area, KeyEvent e, {VoidCallback? onLeftEdge}) {
  if (e is KeyUpEvent) return KeyEventResult.ignored;
  final dir = _dirOf(e.logicalKey);
  final p = FocusManager.instance.primaryFocus;
  if (dir == null || p == null || p.context == null) return KeyEventResult.ignored;
  if (dir == TraversalDirection.up || dir == TraversalDirection.down) {
    // Our own search: a row it lands in gives back its remembered card, so
    // ▲ from a list never jumps to (and switches) another tab pill.
    final row = p.nearestScope;
    _vertical(area, row != area ? row : null, p, dir == TraversalDirection.down);
    return KeyEventResult.handled;
  }
  if (p.focusInDirection(dir)) return KeyEventResult.handled;
  if (dir == TraversalDirection.left) onLeftEdge?.call();
  return KeyEventResult.handled;
}

/// Focuses the nearest item above / below [from] inside [area], leaving its
/// own [row] if it is in one; a row it lands in gets its last card back.
bool _vertical(FocusScopeNode area, FocusScopeNode? row, FocusNode from, bool down) {
  final Rect r;
  try {
    r = from.rect;
  } catch (_) {
    return false;
  }
  FocusNode? best;
  var bestScore = double.infinity;
  for (final n in area.traversalDescendants) {
    if (n == from || n is FocusScopeNode || n.context == null) continue;
    if (row != null && row.descendants.contains(n)) continue;
    final Rect nr;
    try {
      nr = n.rect;
    } catch (_) {
      continue; // not laid out (yet)
    }
    final gap = down ? nr.top - r.bottom : r.top - nr.bottom;
    if (gap < -2) continue;
    final score = gap * 3 + (nr.center.dx - r.center.dx).abs();
    if (score < bestScore) {
      bestScore = score;
      best = n;
    }
  }
  if (best == null) return false;
  final scope = best.nearestScope;
  final remembered = scope != null && scope != area ? scope.focusedChild : null;
  (remembered ?? best).requestFocus();
  return true;
}

/// The top-left focusable item inside [scope] (reading order), if any.
FocusNode? tvFirstIn(FocusScopeNode scope, {bool Function(FocusNode)? skip}) {
  FocusNode? best;
  Rect? br;
  for (final n in scope.traversalDescendants) {
    if (n is FocusScopeNode || n.context == null || (skip?.call(n) ?? false)) continue;
    final Rect r;
    try {
      r = n.rect;
    } catch (_) {
      continue;
    }
    if (br == null || r.top < br.top - 4 || ((r.top - br.top).abs() <= 4 && r.left < br.left)) {
      best = n;
      br = r;
    }
  }
  return best;
}

/// A horizontal row of cards with its own focus memory (see [tvAreaKey]).
class TvRow extends StatefulWidget {
  const TvRow({super.key, required this.child});
  final Widget child;

  @override
  State<TvRow> createState() => _TvRowState();
}

class _TvRowState extends State<TvRow> {
  final FocusScopeNode _node = FocusScopeNode(debugLabel: 'tvRow');

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FocusScope(node: _node, child: widget.child);
}

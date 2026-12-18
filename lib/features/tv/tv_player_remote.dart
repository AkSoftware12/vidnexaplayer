import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../VideoPLayer/4kPlayer/Extras/player_prefs.dart';
import '../../VideoPLayer/4kPlayer/Extras/video_extras.dart';
import '../audio_lang/audio_language.dart';
import 'tv_mode.dart';
import 'tv_prefs.dart';
import 'tv_ui.dart';

// The phone's video player, driven by a TV remote. Everything here is
// TV-only: the player calls in only behind `TvMode.isTv`.

/// Rotate, Lock, Screenshot and PiP do nothing useful on a TV. Owner's
/// choice: they stay where they are (a press shows "does not work on a TV");
/// set this to true to hide them on TV instead. Phones are never affected.
const bool kTvHideUnsupportedPlayerButtons = false;

/// Whether Rotate / Lock / Screenshot / PiP are shown on this device.
bool get tvShowPlayerButton => !TvMode.isTv || !kTvHideUnsupportedPlayerButtons;

/// "This does not work on a TV".
void tvNotOnTv(BuildContext context) {
  final lang = Provider.of<LocaleProvider>(context, listen: false).locale.languageCode;
  tvToast(context, TvStrings.t(lang, 'tv_not_on_tv'));
}

/// Subtitles as set in TV Settings (size and colour).
SubtitleViewConfiguration tvSubtitleConfig() {
  final p = TvPrefs.instance;
  return SubtitleViewConfiguration(
    style: TextStyle(
      height: 1.3,
      fontSize: TvPrefs.subSizes[p.subSize.value.clamp(0, TvPrefs.subSizes.length - 1)],
      color: TvPrefs.subColors[p.subColor.value.clamp(0, TvPrefs.subColors.length - 1)],
      fontWeight: FontWeight.w600,
      shadows: const [
        Shadow(blurRadius: 4, color: Colors.black),
        Shadow(blurRadius: 10, color: Colors.black87),
      ],
    ),
  );
}

/// Settings → subtitle language: mpv picks that subtitle track on open.
Future<void> tvApplySubtitleLanguage(NativePlayer p) async {
  await TvPrefs.instance.load();
  final l = audioLanguageFor(TvPrefs.instance.subLang.value);
  if (l == null) return;
  try {
    await p.setProperty('slang', l.codes.join(','));
  } catch (e) {
    debugPrint('slang failed: $e');
  }
}

/// Settings → sleep timer for every video.
void tvStartDefaultSleep(VideoExtras x) {
  final m = TvPrefs.instance.sleep.value;
  if (m > 0 && !x.sleepActive) x.setSleepTimer(Duration(minutes: m));
}

/// ◀ ▶ inside the player's bottom row move along the row only: at either
/// end they stop instead of jumping into the side buttons. ▲ ▼ go on as
/// usual. [onActivity] keeps the controls up.
class TvKeepRow extends StatelessWidget {
  const TvKeepRow({super.key, required this.child, required this.onActivity});
  final Widget child;
  final VoidCallback onActivity;

  @override
  Widget build(BuildContext context) {
    if (!TvMode.isTv) return child;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, e) {
        if (e is KeyUpEvent) return KeyEventResult.ignored;
        final right = e.logicalKey == LogicalKeyboardKey.arrowRight;
        if (!right && e.logicalKey != LogicalKeyboardKey.arrowLeft) return KeyEventResult.ignored;
        final p = FocusManager.instance.primaryFocus;
        if (p == null || p.context == null) return KeyEventResult.ignored;
        onActivity();
        final Rect from;
        try {
          from = p.rect;
        } catch (_) {
          return KeyEventResult.ignored;
        }
        FocusNode? best;
        var bestD = double.infinity;
        for (final n in node.traversalDescendants) {
          if (n == p || n.context == null) continue;
          final Rect r;
          try {
            r = n.rect;
          } catch (_) {
            continue;
          }
          final d = right ? r.center.dx - from.center.dx : from.center.dx - r.center.dx;
          if (d > 1 && d < bestD) {
            bestD = d;
            best = n;
          }
        }
        best?.requestFocus();
        return KeyEventResult.handled;
      },
      child: child,
    );
  }
}

/// The seek bar as one remote stop: ◀ ▶ = back / forward by the seek step
/// (held: faster), ▲ ▼ move on. Phones get the plain [child].
class TvSeekBar extends StatefulWidget {
  const TvSeekBar({super.key, required this.child, required this.onSeek});
  final Widget child;

  /// Seconds to jump; negative = back.
  final void Function(int seconds) onSeek;

  @override
  State<TvSeekBar> createState() => _TvSeekBarState();
}

class _TvSeekBarState extends State<TvSeekBar> {
  int _held = 0;

  @override
  Widget build(BuildContext context) {
    if (!TvMode.isTv) return widget.child;
    return Focus(
      debugLabel: 'tvSeekBar',
      onKeyEvent: (node, e) {
        final k = e.logicalKey;
        final back = k == LogicalKeyboardKey.arrowLeft;
        if (!back && k != LogicalKeyboardKey.arrowRight) return KeyEventResult.ignored;
        if (e is KeyUpEvent) {
          _held = 0;
          return KeyEventResult.handled;
        }
        _held = e is KeyRepeatEvent ? _held + 1 : 0;
        final step = _held > 8 ? 30 : VideoPlayerPrefs.instance.seekSeconds.value;
        widget.onSeek(back ? -step : step);
        return KeyEventResult.handled;
      },
      child: widget.child,
    );
  }
}

/// "Next episode in N s" before a series episode ends (TV Settings → Next
/// episode automatically). OK plays it at once, Back cancels; when the
/// count runs out with the episode, the next one starts.
class TvNextUp extends ChangeNotifier {
  /// Next episode's index while the card is up.
  int? index;
  int secondsLeft = 0;
  bool _cancelled = false;

  /// Whether the next episode should start when this one ends.
  bool get go => !_cancelled && TvPrefs.instance.autoNext.value > 0;

  void reset() {
    _cancelled = false;
    if (index != null) {
      index = null;
      notifyListeners();
    }
  }

  void cancel() {
    _cancelled = true;
    index = null;
    notifyListeners();
  }

  void onPosition(Duration pos, Duration dur, int? next) {
    final n = TvPrefs.instance.autoNext.value;
    final left = dur - pos;
    if (n == 0 || next == null || _cancelled || dur <= Duration.zero || left > Duration(seconds: n)) {
      if (index != null) {
        index = null;
        notifyListeners();
      }
      return;
    }
    final s = (left.inMilliseconds / 1000).ceil().clamp(0, n);
    if (index != next || secondsLeft != s) {
      index = next;
      secondsLeft = s;
      notifyListeners();
    }
  }
}

/// The card for [TvNextUp]; takes focus when it appears.
class TvNextUpCard extends StatefulWidget {
  const TvNextUpCard({super.key, required this.title, required this.seconds, required this.onPlay});
  final String title;
  final int seconds;
  final VoidCallback onPlay;

  @override
  State<TvNextUpCard> createState() => _TvNextUpCardState();
}

class _TvNextUpCardState extends State<TvNextUpCard> {
  final FocusNode _node = FocusNode(debugLabel: 'tvNextUp');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _node.requestFocus();
    });
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    return Material(
      color: Colors.transparent,
      child: SizedBox(
        width: 320,
        child: TvFocusable(
          focusNode: _node,
          radius: 18,
          onTap: widget.onPlay,
          child: Container(
            color: const Color(0xF0230A7A),
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                const Icon(Icons.skip_next_rounded, color: kTvYellow, size: 26),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(TvStrings.t(lang, 'tv_next_in').replaceAll('{s}', '${widget.seconds}'),
                      style: tvStyle(16, weight: FontWeight.w800)),
                ),
              ]),
              const SizedBox(height: 6),
              Text(widget.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: tvStyle(15)),
              const SizedBox(height: 8),
              Text(TvStrings.t(lang, 'tv_next_hint'), style: tvStyle(12, color: Colors.white70)),
            ]),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const kTvPurple = Color(0xFF7C3AED);
const kTvBg = Color(0xFF0E0B16);
const kTvCard = Color(0xFF1C1828);

/// Space kept free at the screen edges (TV overscan).
const double kTvSafe = 48;

class TvStrings {
  static const Map<String, Map<String, String>> _values = {
    'en': {
      'tv_home': 'Home',
      'tv_videos': 'Videos',
      'tv_series': 'Series',
      'tv_music': 'Music',
      'tv_usb': 'USB / Folders',
      'tv_settings': 'Settings',
      'tv_continue': 'Continue watching',
      'tv_recent': 'Recently added',
      'tv_empty': 'Nothing here yet',
      'tv_usb_in': '{name} connected · {n} videos found · Press OK to open',
      'tv_usb_out': 'USB drive removed',
      'tv_storage_tv': 'TV storage',
      'tv_videos_n': '{n} videos',
      'tv_pick_folder': 'Choose a folder on the drive',
      'tv_opt_subs': 'Subtitles',
      'tv_opt_audio': 'Audio language',
      'tv_opt_speed': 'Speed',
      'tv_opt_fit': 'Fit',
      'tv_opt_sleep': 'Sleep',
      'tv_opt_sync': 'Audio sync',
      'tv_skip_intro': 'Skip Intro',
      'tv_next_ep': 'Next episode',
      'tv_language': 'Language',
      'tv_premium': 'Premium',
      'tv_about': 'About',
    },
    'hi': {
      'tv_home': 'Home',
      'tv_videos': 'Videos',
      'tv_series': 'Series',
      'tv_music': 'गाने',
      'tv_usb': 'USB / Folders',
      'tv_settings': 'Settings',
      'tv_continue': 'जारी रखें',
      'tv_recent': 'हाल ही में जोड़ी गई',
      'tv_empty': 'यहाँ अभी कुछ नहीं',
      'tv_usb_in': '{name} लगी है · {n} videos मिलीं · OK से खोलें',
      'tv_usb_out': 'USB / pendrive निकाली गई',
      'tv_storage_tv': 'TV storage',
      'tv_videos_n': '{n} videos',
      'tv_pick_folder': 'Pendrive का folder चुनें',
      'tv_opt_subs': 'Subtitle',
      'tv_opt_audio': 'Audio भाषा',
      'tv_opt_speed': 'Speed',
      'tv_opt_fit': 'Fit',
      'tv_opt_sleep': 'Sleep',
      'tv_opt_sync': 'Audio sync',
      'tv_skip_intro': 'Skip Intro',
      'tv_next_ep': 'अगला episode',
      'tv_language': 'भाषा',
      'tv_premium': 'Premium',
      'tv_about': 'जानकारी',
    },
  };

  static String t(String lang, String key) => _values[lang]?[key] ?? _values['en']![key] ?? key;
  static Iterable<String> get keys => _values['en']!.keys;
  static bool hasHindi(String key) => _values['hi']!.containsKey(key);
}

/// Anything the remote can reach: on focus a 3 px white border, a soft
/// purple glow and 1.05× scale; OK / Enter / Select activates it.
class TvFocusable extends StatefulWidget {
  const TvFocusable({
    super.key,
    required this.child,
    required this.onTap,
    this.autofocus = false,
    this.radius = 16,
    this.focusNode,
    this.onFocus,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool autofocus;
  final double radius;
  final FocusNode? focusNode;
  final VoidCallback? onFocus;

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
      onShowFocusHighlight: (f) {
        setState(() => _focused = f);
        if (f) {
          widget.onFocus?.call();
          // Keep the focused card on screen inside scrolling rows.
          Scrollable.ensureVisible(context,
              alignment: 0.5, duration: const Duration(milliseconds: 180));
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
          scale: _focused ? 1.05 : 1,
          duration: const Duration(milliseconds: 140),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.radius),
              border: Border.all(color: _focused ? Colors.white : Colors.transparent, width: 3),
              boxShadow: _focused
                  ? [BoxShadow(color: kTvPurple.withValues(alpha: 0.55), blurRadius: 22, spreadRadius: 2)]
                  : const [],
            ),
            child: ClipRRect(borderRadius: BorderRadius.circular(widget.radius - 2), child: widget.child),
          ),
        ),
      ),
    );
  }
}

/// TV text sizes: body ≥ 16, titles ≥ 28 (10-foot UI).
const TextStyle kTvTitle = TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800);
const TextStyle kTvBody = TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 18);
const TextStyle kTvMuted = TextStyle(fontFamily: 'Poppins', color: Colors.white60, fontSize: 16);

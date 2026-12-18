import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../Utils/app_palette.dart';

/// Eye Comfort: a warm (yellow-orange) layer over the playing video, for
/// watching at night. Player Controls → "Eye Comfort" turns it on and off;
/// the small panel at the top sets the warmth (0–80 %) and "at night
/// automatically".
///
/// The layer is drawn on screen only, above the picture (so on top of
/// Filters / HDR) and below the subtitles and controls. It never reaches a
/// saved image: Screenshot asks the player for the decoded frame, and Clip /
/// GIF read frames from the file itself, so neither sees anything Flutter
/// draws. Nothing about the video file changes. Separate from the audio
/// "Night mode".
class EyeComfort {
  EyeComfort._();

  static final EyeComfort instance = EyeComfort._();

  static const String _prefWarmth = 'eye_comfort_warmth';
  static const String _prefAutoNight = 'eye_comfort_auto_night';

  /// Warmth range and default, as a fraction (0.4 = 40 %).
  static const double maxWarmth = 0.8;
  static const double defaultWarmth = 0.4;

  /// "Night" for the automatic option: 9 PM to 6 AM.
  static const int nightStartHour = 21;
  static const int nightEndHour = 6;

  /// On for this app session (a manual choice is not carried to the next
  /// launch; the night option covers the "every evening" case).
  final ValueNotifier<bool> on = ValueNotifier<bool>(false);
  final ValueNotifier<double> warmth = ValueNotifier<double>(defaultWarmth);
  final ValueNotifier<bool> autoNight = ValueNotifier<bool>(false);

  /// Whether the warmth panel is showing (it hides itself after a few
  /// seconds without a touch).
  final ValueNotifier<bool> panel = ValueNotifier<bool>(false);

  bool _loaded = false;
  int _players = 0;
  Timer? _boundary;

  /// Turned on by the night option (so morning turns it off again).
  bool _autoOn = false;

  /// Turned off by hand tonight: the night option leaves it off until
  /// morning.
  bool _offTonight = false;

  /// The Player Controls tile: on (and show the panel) / off.
  void toggle() {
    final next = !on.value;
    on.value = next;
    _autoOn = false;
    if (next) {
      panel.value = true;
    } else {
      panel.value = false;
      if (autoNight.value && isNight(DateTime.now())) _offTonight = true;
    }
  }

  void setWarmth(double value) {
    warmth.value = value.clamp(0.0, maxWarmth).toDouble();
  }

  Future<void> saveWarmth() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_prefWarmth, warmth.value);
    } catch (_) {}
  }

  Future<void> setAutoNight(bool value) async {
    autoNight.value = value;
    _offTonight = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefAutoNight, value);
    } catch (_) {}
    _applyNight();
    _scheduleBoundary();
  }

  /// A player screen opened (the tint layer calls this).
  Future<void> attach() async {
    _players++;
    if (!_loaded) {
      _loaded = true;
      try {
        final prefs = await SharedPreferences.getInstance();
        warmth.value = (prefs.getDouble(_prefWarmth) ?? defaultWarmth).clamp(0.0, maxWarmth).toDouble();
        autoNight.value = prefs.getBool(_prefAutoNight) ?? false;
      } catch (_) {}
    }
    _applyNight();
    _scheduleBoundary();
  }

  void detach() {
    if (_players > 0) _players--;
    if (_players == 0) {
      _boundary?.cancel();
      _boundary = null;
      panel.value = false;
    }
  }

  void _applyNight() {
    if (!autoNight.value) return;
    if (isNight(DateTime.now())) {
      if (!on.value && !_offTonight) {
        on.value = true;
        _autoOn = true;
      }
    } else {
      _offTonight = false;
      if (_autoOn) {
        on.value = false;
        _autoOn = false;
      }
    }
  }

  /// One timer to the next 9 PM / 6 AM while a player is open — not a
  /// ticking check.
  void _scheduleBoundary() {
    _boundary?.cancel();
    _boundary = null;
    if (!autoNight.value || _players == 0) return;
    final now = DateTime.now();
    _boundary = Timer(nextBoundary(now).difference(now) + const Duration(seconds: 1), () {
      _applyNight();
      _scheduleBoundary();
    });
  }

  static bool isNight(DateTime t) => t.hour >= nightStartHour || t.hour < nightEndHour;

  /// The next 6 AM or 9 PM after [now].
  static DateTime nextBoundary(DateTime now) {
    final end = DateTime(now.year, now.month, now.day, nightEndHour);
    final start = DateTime(now.year, now.month, now.day, nightStartHour);
    if (now.isBefore(end)) return end;
    if (now.isBefore(start)) return start;
    return DateTime(now.year, now.month, now.day + 1, nightEndHour);
  }

  /// The colour the picture is multiplied by: red kept, green a little and
  /// blue a lot less — what a phone's night light does — so whites turn warm
  /// while blacks stay black.
  static Color tintFor(double warmth) {
    final s = (warmth / maxWarmth).clamp(0.0, 1.0);
    final g = (255 * (1 - 0.18 * s)).round();
    final b = (255 * (1 - 0.62 * s)).round();
    return Color.fromARGB(255, 255, g, b);
  }
}

/// Strings for Eye Comfort. `en` and `hi`; other languages fall back to English.
class EyeComfortStrings {
  EyeComfortStrings._();

  static const Map<String, Map<String, String>> _values = {
    'en': {
      'ec_tile': 'Eye Comfort',
      'ec_on': 'Eye Comfort on',
      'ec_warmth': 'Warmth {n}%',
      'ec_night': 'Automatically at night (9 PM – 6 AM)',
    },
    'hi': {
      'ec_tile': 'Eye Comfort',
      'ec_on': 'Eye Comfort चालू',
      'ec_warmth': 'गर्माहट {n}%',
      'ec_night': 'रात में अपने आप Eye Comfort (रात 9 – सुबह 6)',
    },
  };

  static String t(String lang, String key) =>
      _values[lang]?[key] ?? _values['en']![key] ?? key;

  static Iterable<String> get keys => _values['en']!.keys;
  static bool hasHindi(String key) => _values['hi']!.containsKey(key);
}

/// The warm layer. Goes right above the video in the player's stack; never
/// takes a touch.
class EyeComfortTint extends StatefulWidget {
  const EyeComfortTint({super.key});

  @override
  State<EyeComfortTint> createState() => _EyeComfortTintState();
}

class _EyeComfortTintState extends State<EyeComfortTint> {
  final EyeComfort _c = EyeComfort.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_c.attach());
  }

  @override
  void dispose() {
    _c.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: Listenable.merge([_c.on, _c.warmth]),
        builder: (context, _) {
          final target = _c.on.value ? _c.warmth.value : 0.0;
          return TweenAnimationBuilder<double>(
            tween: Tween<double>(end: target),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
            builder: (context, value, _) {
              // Off: nothing is drawn at all (no blend over the video).
              if (value <= 0.005) return const SizedBox.shrink();
              return SizedBox.expand(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: EyeComfort.tintFor(value),
                    backgroundBlendMode: BlendMode.multiply,
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// The small "Warmth" panel at the top of the player. Put it last in the
/// player's stack so it is above the controls and can be touched.
class EyeComfortPanel extends StatefulWidget {
  const EyeComfortPanel({super.key});

  @override
  State<EyeComfortPanel> createState() => _EyeComfortPanelState();
}

class _EyeComfortPanelState extends State<EyeComfortPanel> {
  final EyeComfort _c = EyeComfort.instance;
  Timer? _hide;

  /// The warm colour of the feature itself (content colour, like the layer).
  static const Color _warm = Color(0xFFFFB347);

  @override
  void initState() {
    super.initState();
    _c.panel.addListener(_onPanel);
    _c.on.addListener(_onPanel);
    if (_c.panel.value) _restartHide();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _c.panel.removeListener(_onPanel);
    _c.on.removeListener(_onPanel);
    super.dispose();
  }

  void _onPanel() {
    if (_c.panel.value) _restartHide();
    if (mounted) setState(() {});
  }

  void _restartHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () => _c.panel.value = false);
  }

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    final lang = Provider.of<LocaleProvider>(context).locale.languageCode;
    final visible = _c.panel.value && _c.on.value;
    final top = MediaQuery.paddingOf(context).top + 64;

    return Positioned(
      top: top,
      left: 16,
      right: 16,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: _card(lang),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(String lang) {
    String t(String k) => EyeComfortStrings.t(lang, k);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
      decoration: BoxDecoration(
        // Glass over the video, like the player's other on-picture badges.
        color: Colors.black.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: ValueListenableBuilder<double>(
        valueListenable: _c.warmth,
        builder: (context, warmth, _) {
          final pct = (warmth * 100).round();
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(Icons.visibility_outlined, color: _warm, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      t('ec_on'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Poppins',
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(
                      t('ec_warmth').replaceAll('{n}', '$pct'),
                      style: const TextStyle(
                        fontFamily: 'Poppins',
                        color: _warm,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: _warm,
                  inactiveTrackColor: Colors.white24,
                  thumbColor: _warm,
                  overlayColor: _warm.withValues(alpha: 0.18),
                  trackHeight: 3,
                ),
                child: Slider(
                  value: pct.toDouble().clamp(0, 80).toDouble(),
                  min: 0,
                  max: 80,
                  divisions: 16,
                  onChanged: (v) {
                    _c.setWarmth(v / 100);
                    _restartHide();
                  },
                  onChangeEnd: (_) => unawaited(_c.saveWarmth()),
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: _c.autoNight,
                builder: (context, night, _) => Row(
                  children: [
                    const Icon(Icons.nights_stay_outlined, color: Colors.white70, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t('ec_night'),
                        maxLines: 2,
                        style: const TextStyle(
                          fontFamily: 'Poppins',
                          color: Colors.white70,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                    Switch(
                      value: night,
                      onChanged: (v) {
                        unawaited(_c.setAutoNight(v));
                        _restartHide();
                      },
                      activeThumbColor: AppPalette.onAccent,
                      activeTrackColor: AppPalette.accent,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

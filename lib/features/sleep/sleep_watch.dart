import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'sleep_detector.dart';
import 'sleep_service.dart';
import 'sleep_ui.dart';

/// Sleep Detect for one video player: listens to the accelerometer only
/// while a video plays, asks "Are you still watching?" after the idle time,
/// and on no answer fades the sound out, pauses (the screen may then turn
/// off) and saves where the viewer fell asleep.
class SleepWatch {
  SleepWatch({required this.player, required this.videoId, required this.casting}) {
    _detector = SleepDetector(SleepService.instance.settings.value);
    SleepService.instance.load().then((_) => _detector.settings = SleepService.instance.settings.value);
    SleepService.instance.settings.addListener(_onSettings);
    _playingSub = player.stream.playing.listen((_) => _sync());
  }

  final Player player;

  /// Gallery id of the current video; null for streams / Vault.
  final String? Function() videoId;
  final bool Function() casting;

  late final SleepDetector _detector;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<double>? _motionSub;
  Timer? _tick;
  DateTime? _askedAt;

  /// 1 → 0 while asking; null when not.
  final ValueNotifier<double?> asking = ValueNotifier(null);

  /// A "you fell asleep at …" offer for the video just opened.
  final ValueNotifier<Duration?> resumeOffer = ValueNotifier(null);

  int get idleMinutes => _detector.settings.idleMinutes;

  void _onSettings() {
    _detector.settings = SleepService.instance.settings.value;
    _sync();
  }

  /// Starts/stops the sensor and the clock with playback.
  void _sync() {
    final now = DateTime.now();
    final on = player.state.playing && !casting() && videoId() != null;
    _detector.setWatching(on, now);
    if (_detector.active(now)) {
      _motionSub ??= SleepService.instance.motion().listen((c) => _detector.motion(c, DateTime.now()));
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    } else {
      _motionSub?.cancel();
      _motionSub = null;
      if (asking.value == null) {
        _tick?.cancel();
        _tick = null;
      }
    }
  }

  void _onTick() {
    final now = DateTime.now();
    if (asking.value != null) {
      if (!_detector.asking) return _closeQuestion(); // moved: that's a "yes"
      final askedAt = _askedAt!;
      if (_detector.timedOut(askedAt, now)) {
        unawaited(_fallAsleep());
      } else {
        asking.value = 1 - now.difference(askedAt).inMilliseconds / kSleepAskFor.inMilliseconds;
      }
      return;
    }
    if (_detector.shouldAsk(now)) {
      _askedAt = now;
      asking.value = 1;
    }
  }

  /// A touch on the player. While the question is up, its own barrier
  /// and buttons take touches, so they are not swallowed here.
  void touch() {
    if (asking.value == null) _detector.activity(DateTime.now());
  }

  /// A key (e.g. volume) or an answer: counts as "yes".
  void activity() {
    _detector.activity(DateTime.now());
    if (asking.value != null) _closeQuestion();
  }

  void _closeQuestion() {
    asking.value = null;
    _askedAt = null;
    _sync();
  }

  void yes() => activity();

  /// "Stop now" or no answer: fade out over ~5 s, pause, remember the spot.
  Future<void> _fallAsleep({bool fade = true}) async {
    final id = videoId();
    final pos = player.state.position;
    asking.value = null;
    _askedAt = null;
    if (fade) {
      final v0 = player.state.volume;
      for (var i = 9; i >= 0; i--) {
        await player.setVolume(v0 * i / 10);
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      await player.pause();
      await player.setVolume(v0);
    } else {
      await player.pause();
    }
    if (id != null) await SleepService.instance.saveSpot(id, sleepSpot(pos));
    _sync();
  }

  void stopNow() => unawaited(_fallAsleep(fade: false));

  /// Call when a new video opens: offers the saved spot, if any.
  Future<void> onVideoOpened() async {
    await SleepService.instance.load();
    final id = videoId();
    resumeOffer.value = id == null ? null : SleepService.instance.spots.value[id]?.position;
  }

  Future<void> acceptResume() async {
    final at = resumeOffer.value;
    resumeOffer.value = null;
    final id = videoId();
    if (id != null) await SleepService.instance.clearSpot(id);
    if (at != null) await player.seek(at);
  }

  Future<void> declineResume() async {
    resumeOffer.value = null;
    final id = videoId();
    if (id != null) await SleepService.instance.clearSpot(id);
    await player.seek(Duration.zero);
  }

  void dispose() {
    SleepService.instance.settings.removeListener(_onSettings);
    _playingSub?.cancel();
    _motionSub?.cancel();
    _tick?.cancel();
    asking.dispose();
    resumeOffer.dispose();
  }
}

/// Wraps the player: any touch counts as activity, and the question / the
/// resume card are drawn on top. No ads are shown with either.
class SleepLayer extends StatelessWidget {
  const SleepLayer({super.key, required this.watch, required this.lang, required this.child});

  final SleepWatch? watch;
  final String lang;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final w = watch;
    if (w == null) return child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => w.touch(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          ValueListenableBuilder<Duration?>(
            valueListenable: w.resumeOffer,
            builder: (_, at, _) => at == null
                ? const SizedBox.shrink()
                : Align(
                    alignment: Alignment.bottomCenter,
                    child: Material(
                      type: MaterialType.transparency,
                      child: SleepResumeCard(
                        lang: lang,
                        at: at,
                        onResume: w.acceptResume,
                        onStart: w.declineResume,
                      ),
                    ),
                  ),
          ),
          ValueListenableBuilder<double?>(
            valueListenable: w.asking,
            builder: (_, left, _) => left == null
                ? const SizedBox.shrink()
                : GestureDetector(
                    // Touching the screen anywhere is a "yes".
                    behavior: HitTestBehavior.opaque,
                    onTap: w.yes,
                    child: ColoredBox(
                    color: Colors.black54,
                    child: Material(
                      type: MaterialType.transparency,
                      child: SleepAskCard(
                        lang: lang,
                        idleMinutes: w.idleMinutes,
                        left: left,
                        onYes: w.yes,
                        onStop: w.stopNow,
                      ),
                    ),
                  ),
                  ),
          ),
        ],
      ),
    );
  }
}

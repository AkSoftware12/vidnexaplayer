/// Sleep Detect: decides when to ask "Are you still watching?". Pure Dart,
/// unit-tested with fake sensor values.
library;

/// Idle times offered, in minutes. Debug builds add 1 minute for testing.
const List<int> kSleepIdleChoices = [15, 20, 30];

/// Movement (m/s², change between accelerometer readings) below this is
/// "lying still". A phone on a pillow next to a sleeper stays well under it;
/// holding it in a hand does not.
const double kStillThreshold = 0.35;

/// How long the question waits for an answer.
const Duration kSleepAskFor = Duration(seconds: 30);

/// The saved "fell asleep here" point is this much before the question.
const Duration kSleepRewind = Duration(minutes: 2);

class SleepSettings {
  const SleepSettings({this.enabled = true, this.nightOnly = true, this.idleMinutes = 20});

  final bool enabled;

  /// Only 10 PM – 6 AM (default) or always.
  final bool nightOnly;
  final int idleMinutes;

  SleepSettings copyWith({bool? enabled, bool? nightOnly, int? idleMinutes}) => SleepSettings(
        enabled: enabled ?? this.enabled,
        nightOnly: nightOnly ?? this.nightOnly,
        idleMinutes: idleMinutes ?? this.idleMinutes,
      );

  Map<String, Object> toJson() => {'e': enabled, 'n': nightOnly, 'i': idleMinutes};

  static SleepSettings fromJson(Object? j) {
    if (j is! Map) return const SleepSettings();
    return SleepSettings(
      enabled: j['e'] as bool? ?? true,
      nightOnly: j['n'] as bool? ?? true,
      idleMinutes: (j['i'] as num?)?.toInt() ?? 20,
    );
  }
}

/// 10 PM – 6 AM.
bool isNightTime(DateTime t) => t.hour >= 22 || t.hour < 6;

/// Watches for stillness. Feed it [motion] readings, [activity] (a touch or
/// a key) and the playing state; [shouldAsk] says when to show the
/// question. One detector per player.
class SleepDetector {
  SleepDetector(this.settings, {DateTime? now}) : _lastActivity = now ?? DateTime.now();

  SleepSettings settings;
  DateTime _lastActivity;
  bool _asking = false;

  /// Video playing (not music, not casting) — only then it counts.
  bool watching = false;

  DateTime get lastActivity => _lastActivity;
  bool get asking => _asking;

  /// One accelerometer reading's change. Movement above the threshold is
  /// activity (and answers the question with "yes").
  void motion(double change, DateTime now) {
    if (change >= kStillThreshold) activity(now);
  }

  /// A touch, a key or real movement.
  void activity(DateTime now) {
    _lastActivity = now;
    _asking = false;
  }

  /// Paused / resumed: a pause is the user's own doing, so the idle clock
  /// starts over when playback starts again.
  void setWatching(bool on, DateTime now) {
    if (on && !watching) _lastActivity = now;
    watching = on;
    if (!on) _asking = false;
  }

  bool active(DateTime now) =>
      settings.enabled && watching && (!settings.nightOnly || isNightTime(now));

  /// True once, when the phone has been still for the idle time.
  bool shouldAsk(DateTime now) {
    if (_asking || !active(now)) return false;
    if (now.difference(_lastActivity) < Duration(minutes: settings.idleMinutes)) return false;
    _asking = true;
    return true;
  }

  /// No answer by then → stop playback.
  bool timedOut(DateTime askedAt, DateTime now) => _asking && now.difference(askedAt) >= kSleepAskFor;
}

/// Where to offer resuming: [kSleepRewind] before [questionAt]'s position,
/// never below zero.
Duration sleepSpot(Duration positionAtQuestion) {
  final p = positionAtQuestion - kSleepRewind;
  return p.isNegative ? Duration.zero : p;
}

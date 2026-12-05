import 'package:flutter_test/flutter_test.dart';
import 'package:videoplayer/features/sleep/sleep_detector.dart';
import 'package:videoplayer/features/sleep/sleep_ui.dart';

void main() {
  final night = DateTime(2026, 12, 5, 23, 0);
  final day = DateTime(2026, 12, 5, 15, 0);

  /// Feeds one reading a second for [minutes] with [change] each.
  void feed(SleepDetector d, DateTime from, int minutes, double change) {
    for (var s = 0; s < minutes * 60; s++) {
      d.motion(change, from.add(Duration(seconds: s)));
    }
  }

  SleepDetector watching(DateTime start, {SleepSettings s = const SleepSettings()}) =>
      SleepDetector(s, now: start)..setWatching(true, start);

  test('perfectly still for 20 min at night → ask once', () {
    final d = watching(night);
    feed(d, night, 20, 0.02);
    expect(d.shouldAsk(night.add(const Duration(minutes: 19, seconds: 59))), isFalse);
    expect(d.shouldAsk(night.add(const Duration(minutes: 20))), isTrue);
    expect(d.shouldAsk(night.add(const Duration(minutes: 21))), isFalse, reason: 'only once');
  });

  test('light movement (holding the phone) keeps resetting', () {
    final d = watching(night);
    for (var m = 0; m < 40; m++) {
      d.motion(0.6, night.add(Duration(minutes: m)));
    }
    expect(d.shouldAsk(night.add(const Duration(minutes: 40))), isFalse);
  });

  test('sensor noise below the threshold still counts as still', () {
    final d = watching(night);
    feed(d, night, 20, kStillThreshold - 0.01);
    expect(d.shouldAsk(night.add(const Duration(minutes: 20))), isTrue);
  });

  test('a touch resets the idle time', () {
    final d = watching(night);
    d.activity(night.add(const Duration(minutes: 15)));
    expect(d.shouldAsk(night.add(const Duration(minutes: 20))), isFalse);
    expect(d.shouldAsk(night.add(const Duration(minutes: 35))), isTrue);
  });

  test('on the charger lying flat: same as still (no special case needed)', () {
    final d = watching(night);
    feed(d, night, 20, 0.0);
    expect(d.shouldAsk(night.add(const Duration(minutes: 20))), isTrue);
  });

  test('daytime: nothing with "night only", asks with "always"', () {
    final d1 = watching(day);
    expect(d1.shouldAsk(day.add(const Duration(minutes: 30))), isFalse);
    final d2 = watching(day, s: const SleepSettings(nightOnly: false));
    expect(d2.shouldAsk(day.add(const Duration(minutes: 20))), isTrue);
  });

  test('night window is 10 PM – 6 AM', () {
    expect(isNightTime(DateTime(2026, 1, 1, 22)), isTrue);
    expect(isNightTime(DateTime(2026, 1, 1, 5, 59)), isTrue);
    expect(isNightTime(DateTime(2026, 1, 1, 6)), isFalse);
    expect(isNightTime(DateTime(2026, 1, 1, 21, 59)), isFalse);
  });

  test('paused / not watching (music, cast): never asks; resume restarts the clock', () {
    final d = watching(night)..setWatching(false, night);
    expect(d.shouldAsk(night.add(const Duration(minutes: 60))), isFalse);
    d.setWatching(true, night.add(const Duration(minutes: 60)));
    expect(d.shouldAsk(night.add(const Duration(minutes: 70))), isFalse);
    expect(d.shouldAsk(night.add(const Duration(minutes: 80))), isTrue);
  });

  test('turned off: never asks', () {
    final d = watching(night, s: const SleepSettings(enabled: false));
    expect(d.shouldAsk(night.add(const Duration(hours: 2))), isFalse);
  });

  test('moving the phone answers the question', () {
    final d = watching(night);
    final asked = night.add(const Duration(minutes: 20));
    expect(d.shouldAsk(asked), isTrue);
    d.motion(1.2, asked.add(const Duration(seconds: 5)));
    expect(d.asking, isFalse);
    expect(d.timedOut(asked, asked.add(const Duration(seconds: 40))), isFalse);
  });

  test('no answer for 30 s → time out', () {
    final d = watching(night);
    final asked = night.add(const Duration(minutes: 20));
    d.shouldAsk(asked);
    expect(d.timedOut(asked, asked.add(const Duration(seconds: 29))), isFalse);
    expect(d.timedOut(asked, asked.add(kSleepAskFor)), isTrue);
  });

  test('15 / 30 minute settings', () {
    final d15 = watching(night, s: const SleepSettings(idleMinutes: 15));
    expect(d15.shouldAsk(night.add(const Duration(minutes: 15))), isTrue);
    final d30 = watching(night, s: const SleepSettings(idleMinutes: 30));
    expect(d30.shouldAsk(night.add(const Duration(minutes: 20))), isFalse);
  });

  test('sleep spot is 2 minutes before the question, not below 0', () {
    expect(sleepSpot(const Duration(hours: 1, minutes: 14, seconds: 40)),
        const Duration(hours: 1, minutes: 12, seconds: 40));
    expect(sleepSpot(const Duration(seconds: 50)), Duration.zero);
    expect(sleepTime(const Duration(hours: 1, minutes: 12, seconds: 40)), '1:12:40');
  });

  test('settings round-trip and every string has Hindi', () {
    final s = SleepSettings.fromJson(const SleepSettings(nightOnly: false, idleMinutes: 30).toJson());
    expect(s.nightOnly, isFalse);
    expect(s.idleMinutes, 30);
    expect(SleepSettings.fromJson(null).enabled, isTrue);
    expect(SleepStrings.keys.where((k) => !SleepStrings.hasHindi(k)), isEmpty);
  });
}

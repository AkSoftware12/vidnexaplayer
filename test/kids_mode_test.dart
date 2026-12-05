import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:videoplayer/ads/ad_config.dart';
import 'package:videoplayer/features/kids/kids_clock.dart';
import 'package:videoplayer/features/kids/kids_mode.dart';
import 'package:videoplayer/features/kids/kids_strings.dart';
import 'package:videoplayer/features/recap/recap_log.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('daily time', () {
    final day = DateTime(2026, 12, 5, 18);

    test('counts down from the limit', () {
      final u = KidsUsage(day: kidsDayKey(day)).addSeconds(22 * 60);
      expect(u.remainingSeconds(60), 38 * 60);
      expect(u.timeUp(60), isFalse);
    });

    test('time is up at the limit, never negative', () {
      final u = KidsUsage(day: kidsDayKey(day)).addSeconds(31 * 60);
      expect(u.remainingSeconds(30), 0);
      expect(u.timeUp(30), isTrue);
    });

    test('no limit never runs out', () {
      final u = KidsUsage(day: kidsDayKey(day)).addSeconds(10 * 3600);
      expect(u.remainingSeconds(0), isNull);
      expect(u.timeUp(0), isFalse);
      expect(u.fractionUsed(0), 0);
    });

    test('a parent\'s +15 min adds to today', () {
      final u = KidsUsage(day: kidsDayKey(day)).addSeconds(30 * 60).addBonus(kKidsBonusMinutes);
      expect(u.timeUp(30), isFalse);
      expect(u.remainingSeconds(30), 15 * 60);
    });

    test('resets at midnight, not before', () {
      final u = KidsUsage(day: kidsDayKey(DateTime(2026, 12, 5, 23, 59))).addSeconds(3600).addBonus(15);
      expect(identical(u.forDay(DateTime(2026, 12, 5, 23, 59, 59)), u), isTrue);
      final next = u.forDay(DateTime(2026, 12, 6, 0, 0, 1));
      expect(next.usedSeconds, 0);
      expect(next.bonusMinutes, 0);
      expect(next.day, '2026-12-06');
    });

    test('remembered across restarts (JSON), stale day is dropped', () {
      final u = const KidsUsage(day: '2026-12-05', usedSeconds: 900);
      final back = KidsUsage.fromJson(u.toJson(), DateTime(2026, 12, 5, 20));
      expect(back.usedSeconds, 900);
      final tomorrow = KidsUsage.fromJson(u.toJson(), DateTime(2026, 12, 6, 8));
      expect(tomorrow.usedSeconds, 0);
      expect(KidsUsage.fromJson(null, DateTime(2026, 12, 6)).usedSeconds, 0);
    });
  });

  group('PIN', () {
    test('exactly 4 digits', () {
      expect(isValidKidsPin('1234'), isTrue);
      expect(isValidKidsPin('123'), isFalse);
      expect(isValidKidsPin('12345'), isFalse);
      expect(isValidKidsPin('12a4'), isFalse);
    });

    test('salted hash: same PIN + salt matches, other salt does not', () {
      final h = hashKidsPin('2580', 'salt-a');
      expect(hashKidsPin('2580', 'salt-a'), h);
      expect(hashKidsPin('2580', 'salt-b'), isNot(h));
      expect(hashKidsPin('2581', 'salt-a'), isNot(h));
      expect(h.contains('2580'), isFalse);
    });

    test('set and verify through the store', () async {
      SharedPreferences.setMockInitialValues({});
      await KidsMode.instance.setPin('4321');
      expect(await KidsMode.instance.verifyPin('4321'), isTrue);
      expect(await KidsMode.instance.verifyPin('1234'), isFalse);
      expect(KidsMode.instance.hasPin, isTrue);
    });
  });

  test('volume never above the cap', () {
    expect(capVolume(0.9, capOn: true, cap: 0.6), 0.6);
    expect(capVolume(0.4, capOn: true, cap: 0.6), 0.4);
    expect(capVolume(0.9, capOn: false, cap: 0.6), 0.9);
  });

  group('ads and privacy', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      Ads.config.isPremium = false;
    });

    test('Kids Mode blocks every ad (adsAllowed = false) and Recap logging', () async {
      expect(Ads.config.adsAllowed, isTrue);
      await KidsMode.instance.start();
      expect(Ads.config.adsAllowed, isFalse);
      expect(RecapLog.suppressed, isTrue);
      await KidsMode.instance.exit();
      expect(Ads.config.adsAllowed, isTrue);
      expect(RecapLog.suppressed, isFalse);
    });

    test('still active after a restart (stored flag)', () async {
      await KidsMode.instance.start();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('kids_active_v1'), isTrue);
      await KidsMode.instance.exit();
      expect(prefs.getBool('kids_active_v1'), isFalse);
    });
  });

  test('settings round-trip', () {
    const s = KidsSettings(folders: ['1', '2'], limitMinutes: 30, volumeCap: 0.5, screenPinning: true);
    final back = KidsSettings.fromJson(s.toJson());
    expect(back.folders, ['1', '2']);
    expect(back.limitMinutes, 30);
    expect(back.volumeCap, 0.5);
    expect(back.screenPinning, isTrue);
    expect(KidsSettings.fromJson(null).volumeCap, 0.6);
  });

  test('every Kids string has Hindi; left time reads well', () {
    expect(KidsStrings.keys.where((k) => !KidsStrings.hasHindi(k)), isEmpty);
    expect(KidsStrings.left('hi', 38 * 60), '38 मिनट');
    expect(KidsStrings.left('en', 90 * 60), '1 h 30 min');
  });
}

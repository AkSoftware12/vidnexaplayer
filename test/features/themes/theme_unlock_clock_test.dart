import 'package:flutter_test/flutter_test.dart';
import 'package:videoplayer/ads/rewarded_unlock.dart';

const h = 3600 * 1000;

void main() {
  group('24-hour theme unlock cannot be stretched by the phone clock', () {
    test('same boot: real elapsed time counts, wall clock ignored', () {
      // Unlocked at elapsed 1h; 5h later the user set the date back 3 days.
      final used = RewardedUnlock.usedMs(
        anchorBoot: 7, anchorElapsed: 1 * h, anchorUsed: 0, anchorWall: 100 * h,
        boot: 7, elapsed: 6 * h, wall: 100 * h - 72 * h,
      );
      expect(used, 5 * h);
    });

    test('reboot: downtime by wall clock, never negative', () {
      // 3h used before; rebooted; wall at boot is 2h after the last check;
      // phone up for 1h now.
      final used = RewardedUnlock.usedMs(
        anchorBoot: 7, anchorElapsed: 9 * h, anchorUsed: 3 * h, anchorWall: 50 * h,
        boot: 8, elapsed: 1 * h, wall: 53 * h,
      );
      expect(used, 3 * h + 2 * h + 1 * h);
    });

    test('reboot with the clock set back: the gap counts as 0', () {
      final used = RewardedUnlock.usedMs(
        anchorBoot: 7, anchorElapsed: 9 * h, anchorUsed: 3 * h, anchorWall: 50 * h,
        boot: 8, elapsed: 1 * h, wall: 10 * h,
      );
      expect(used, 4 * h);
    });

    test('no native clock: only forward wall-clock steps count', () {
      expect(
        RewardedUnlock.usedMs(
          anchorBoot: -1, anchorElapsed: -1, anchorUsed: 2 * h, anchorWall: 50 * h,
          boot: null, elapsed: null, wall: 40 * h,
        ),
        2 * h,
      );
      expect(
        RewardedUnlock.usedMs(
          anchorBoot: -1, anchorElapsed: -1, anchorUsed: 2 * h, anchorWall: 50 * h,
          boot: null, elapsed: null, wall: 53 * h,
        ),
        5 * h,
      );
    });

    test('theme keys get 24 hours, other features keep their windows', () {
      expect(RewardedUnlock.windowFor('app_theme_royal_gold'), const Duration(hours: 24));
      expect(RewardedUnlock.windowFor('music_theme_midnight'), const Duration(hours: 24));
      expect(RewardedUnlock.windowFor(RewardedUnlock.enhance4k), RewardedUnlock.window);
      expect(RewardedUnlock.windowFor(RewardedUnlock.hdr), RewardedUnlock.hdrWindow);
    });
  });
}

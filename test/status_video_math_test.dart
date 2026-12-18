import 'package:flutter_test/flutter_test.dart';
import 'package:videoplayer/features/status_video/status_video_math.dart';
import 'package:videoplayer/features/status_video/status_video_strings.dart';

void main() {
  test('a choice that fits is kept', () {
    expect(fitPerPhotoMs(5, 5000), 5000);
    expect(fitPerPhotoMs(10, 3000), 3000);
  });

  test('too long: the longest choice that fits', () {
    expect(fitPerPhotoMs(8, 5000), 3000); // 40 s → 24 s
    expect(fitPerPhotoMs(12, 3000), 2000); // 36 s → 24 s
  });

  test('more than 15 photos: an even split, never over 30 s', () {
    expect(fitPerPhotoMs(20, 2000), 1500);
    expect(fitPerPhotoMs(16, 2000), 1800);
    for (var n = 2; n <= kStatusMaxPhotos; n++) {
      for (final s in kStatusSecondsChoices) {
        expect(statusTotalMs(n, fitPerPhotoMs(n, s * 1000)), lessThanOrEqualTo(kStatusMaxMs));
      }
    }
  });

  test('labels', () {
    expect(secondsLabel(3000), '3');
    expect(secondsLabel(1500), '1.5');
  });

  test('every Status video string has Hindi', () {
    for (final k in StatusVideoStrings.keys) {
      expect(StatusVideoStrings.hasHindi(k), isTrue, reason: k);
    }
  });
}

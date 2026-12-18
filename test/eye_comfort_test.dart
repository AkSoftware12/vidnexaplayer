import 'package:flutter_test/flutter_test.dart';
import 'package:videoplayer/features/eye_comfort/eye_comfort.dart';

void main() {
  test('night is 9 PM to 6 AM', () {
    expect(EyeComfort.isNight(DateTime(2026, 12, 17, 21)), isTrue);
    expect(EyeComfort.isNight(DateTime(2026, 12, 17, 2, 30)), isTrue);
    expect(EyeComfort.isNight(DateTime(2026, 12, 17, 6)), isFalse);
    expect(EyeComfort.isNight(DateTime(2026, 12, 17, 20, 59)), isFalse);
  });

  test('next boundary', () {
    expect(EyeComfort.nextBoundary(DateTime(2026, 12, 17, 3)), DateTime(2026, 12, 17, 6));
    expect(EyeComfort.nextBoundary(DateTime(2026, 12, 17, 12)), DateTime(2026, 12, 17, 21));
    expect(EyeComfort.nextBoundary(DateTime(2026, 12, 31, 22)), DateTime(2027, 1, 1, 6));
  });

  test('warmer means less blue, red untouched', () {
    int blue(int argb) => argb & 0xFF;
    int red(int argb) => (argb >> 16) & 0xFF;
    final none = EyeComfort.tintFor(0).toARGB32();
    final mid = EyeComfort.tintFor(0.4).toARGB32();
    final max = EyeComfort.tintFor(0.8).toARGB32();
    expect(none, 0xFFFFFFFF);
    expect(blue(mid), greaterThan(blue(max)));
    expect(red(max), 255);
  });

  test('every Eye Comfort string has Hindi', () {
    for (final k in EyeComfortStrings.keys) {
      expect(EyeComfortStrings.hasHindi(k), isTrue, reason: k);
    }
  });
}

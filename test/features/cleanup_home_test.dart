import 'package:flutter_test/flutter_test.dart';
import 'package:videoplayer/features/cleanup/clean_strings.dart';
import 'package:videoplayer/features/cleanup/home_media_extras.dart';

void main() {
  test('Themes square shows NEW for 14 days from first sight', () {
    final since = DateTime(2026, 12, 1, 10);
    expect(ThemesTileNew.isNewAt(since, since), isTrue);
    expect(ThemesTileNew.isNewAt(since, since.add(const Duration(days: 13, hours: 23))), isTrue);
    expect(ThemesTileNew.isNewAt(since, since.add(const Duration(days: 14))), isFalse);
  });

  test('Clean Up badge threshold is 500 MB', () {
    expect(CleanUpSizeBadge.minBytes, 500 * 1024 * 1024);
  });

  test('every Clean Up / Duplicate finder string has Hindi', () {
    for (final key in CleanStrings.keys) {
      expect(CleanStrings.hasHindi(key), isTrue, reason: key);
    }
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:videoplayer/features/home_widgets/home_widget_strings.dart';

void main() {
  test('every home-widget string has a Hindi value', () {
    for (final key in HomeWidgetStrings.keys) {
      expect(HomeWidgetStrings.hasHindi(key), isTrue, reason: key);
    }
  });

  test('time left reads naturally', () {
    expect(HomeWidgetStrings.timeLeft('en', const Duration(minutes: 48)), '48 min left');
    expect(HomeWidgetStrings.timeLeft('en', const Duration(hours: 1, minutes: 12)), '1 h 12 min left');
    expect(HomeWidgetStrings.timeLeft('hi', const Duration(minutes: 5)), '5 मिनट बाक़ी');
    expect(HomeWidgetStrings.timeLeft('en', const Duration(seconds: 20)), 'under 1 min left');
  });

  test('the Android side gets every key it reads', () {
    final map = HomeWidgetStrings.forNative('hi');
    expect(map['continue'], 'जारी रखें');
    expect(map['open_videos'], 'Videos खोलें');
    expect(map.length, 14);
  });
}

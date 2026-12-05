import 'package:flutter_test/flutter_test.dart';
import 'package:videoplayer/features/wallpaper/wallpaper_page.dart';
import 'package:videoplayer/features/wallpaper/wallpaper_range.dart';

Duration s(num x) => Duration(milliseconds: (x * 1000).round());

void main() {
  test('default is 10 s from where the video was', () {
    expect(initialRange(s(120), from: s(30)), WallRange(s(30), s(10)));
    expect(initialRange(s(120)), WallRange(Duration.zero, s(10)));
  });

  test('near the end the frame slides back inside the video', () {
    expect(initialRange(s(60), from: s(58)), WallRange(s(50), s(10)));
  });

  test('a video shorter than 10 s uses all of it; shorter than 5 s too', () {
    expect(initialRange(s(7)), WallRange(Duration.zero, s(7)));
    expect(initialRange(s(3)), WallRange(Duration.zero, s(3)));
  });

  test('length stays within 5–30 s', () {
    expect(clampRange(WallRange(s(10), s(2)), s(100)).length, s(5));
    expect(clampRange(WallRange(s(10), s(45)), s(100)).length, s(30));
  });

  test('moving the frame', () {
    final r = WallRange(s(10), s(10));
    expect(moveRange(r, 0.1, s(100)), WallRange(s(20), s(10)));
    expect(moveRange(r, -0.5, s(100)).start, Duration.zero);
    expect(moveRange(r, 0.99, s(100)), WallRange(s(90), s(10)));
  });

  test('resizing the frame', () {
    final r = WallRange(s(10), s(10));
    expect(resizeRange(r, 0.05, s(100)).length, s(15));
    expect(resizeRange(r, 0.5, s(100)).length, s(30));
    expect(resizeRange(r, -0.5, s(100)).length, s(5));
    // Can't grow past the end: the start moves back instead.
    expect(resizeRange(WallRange(s(85), s(10)), 0.2, s(100)), WallRange(s(70), s(30)));
  });

  test('empty video', () {
    expect(clampRange(WallRange(s(1), s(10)), Duration.zero).length, Duration.zero);
    expect(WallStrings.keys.where((k) => !WallStrings.hasHindi(k)), isEmpty);
  });
}

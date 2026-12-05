import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:videoplayer/features/intro/intro_match.dart';
import 'package:videoplayer/features/intro/intro_ui.dart';

List<int> noise(Random r, int frames) => List.generate(frames, (_) => r.nextInt(1 << 32));

/// [src] with [bits] random bits flipped in every frame.
List<int> blur(Random r, List<int> src, int bits) => [
      for (final v in src)
        () {
          var x = v;
          for (var i = 0; i < bits; i++) {
            x ^= 1 << r.nextInt(32);
          }
          return x;
        }(),
    ];

void main() {
  final r = Random(42);
  final intro = noise(r, 60 * kFramesPerSecond); // a 60-second theme

  test('same intro at different times in two episodes', () {
    final ep1 = [...noise(r, 30 * 10), ...intro, ...noise(r, 200 * 10)]; // intro at 0:30
    final ep2 = [...noise(r, 95 * 10), ...blur(r, intro, 3), ...noise(r, 140 * 10)]; // at 1:35
    final got = findIntro(ep1, ep2)!;
    expect(got.start.inSeconds, closeTo(30, 1));
    expect(got.end.inSeconds, closeTo(90, 1));
    expect(got.score, greaterThan(0.9));
    final back = findIntro(ep2, ep1)!;
    expect(back.start.inSeconds, closeTo(95, 1));
  });

  test('slightly different intro (other dialogue over the music) still found', () {
    final ep1 = [...noise(r, 20 * 10), ...intro, ...noise(r, 100 * 10)];
    // Every frame a little off, and a 0.5 s burst of something else.
    final varied = blur(r, intro, 5)..setRange(200, 205, noise(r, 5));
    final ep2 = [...noise(r, 20 * 10), ...varied, ...noise(r, 100 * 10)];
    final got = findIntro(ep1, ep2)!;
    expect(got.start.inSeconds, closeTo(20, 1));
    expect(got.length, greaterThan(55 * 10));
  });

  test('very different "intro" is not trusted', () {
    final ep1 = [...noise(r, 20 * 10), ...intro, ...noise(r, 100 * 10)];
    final ep2 = [...noise(r, 20 * 10), ...blur(r, intro, 14), ...noise(r, 100 * 10)];
    expect(findIntro(ep1, ep2), isNull);
  });

  test('no shared intro → nothing', () {
    expect(findIntro(noise(r, 3000), noise(r, 3000)), isNull);
  });

  test('a shared jingle shorter than 15 s is ignored', () {
    final jingle = noise(r, 8 * 10);
    final ep1 = [...noise(r, 300), ...jingle, ...noise(r, 1000)];
    final ep2 = [...noise(r, 500), ...jingle, ...noise(r, 1000)];
    expect(findIntro(ep1, ep2), isNull);
  });

  test('longer than 3 minutes is capped', () {
    final long = noise(r, 240 * 10);
    final got = findIntro([...long, ...noise(r, 100)], [...long, ...noise(r, 100)])!;
    expect(got.length, kMaxIntroFrames);
  });

  test('best of the neighbours wins; empty input is safe', () {
    final ep = [...noise(r, 300), ...intro, ...noise(r, 600)];
    final good = [...noise(r, 100), ...intro, ...noise(r, 600)];
    final bad = noise(r, 1500);
    expect(introFromNeighbours(ep, [bad, good])!.start.inSeconds, closeTo(30, 1));
    expect(introFromNeighbours(ep, const []), isNull);
    expect(findIntro(const [], good), isNull);
  });

  test('inside-intro check and JSON', () {
    const range = IntroRange(300, 900, 0.95);
    expect(inIntro(range, const Duration(seconds: 31)), isTrue);
    expect(inIntro(range, const Duration(seconds: 89, milliseconds: 500)), isFalse);
    expect(inIntro(range, const Duration(seconds: 10)), isFalse);
    final back = IntroRange.fromJson(range.toJson());
    expect(back.end, const Duration(seconds: 90));
    expect(popCount32(0xFFFFFFFF), 32);
    expect(popCount32(0x80000001), 2);
    expect(IntroStrings.keys.where((k) => !IntroStrings.hasHindi(k)), isEmpty);
  });
}

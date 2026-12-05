/// Skip Intro: finds the stretch of audio two episodes share. Pure Dart,
/// unit-tested with fake fingerprints.
library;

/// One fingerprint value per 100 ms of audio.
const int kFramesPerSecond = 10;

/// An intro is 15 s – 3 min.
const int kMinIntroFrames = 15 * kFramesPerSecond;
const int kMaxIntroFrames = 180 * kFramesPerSecond;

/// Two 32-bit frames "match" when at most this many bits differ.
const int kMaxBitDiff = 8;

/// A run may contain this many non-matching frames in a row (noise, a
/// different line of dialogue over the music) without breaking.
const int kMaxGap = 8;

/// Below this share of matching frames inside the run, it is not trusted.
/// Better no button than a wrong skip.
const double kMinScore = 0.72;

class IntroRange {
  const IntroRange(this.startFrame, this.endFrame, this.score);

  final int startFrame;
  final int endFrame;
  final double score;

  Duration get start => Duration(milliseconds: startFrame * 1000 ~/ kFramesPerSecond);
  Duration get end => Duration(milliseconds: endFrame * 1000 ~/ kFramesPerSecond);
  int get length => endFrame - startFrame;

  Map<String, num> toJson() => {'s': startFrame, 'e': endFrame, 'q': score};
  static IntroRange fromJson(Map j) =>
      IntroRange((j['s'] as num).toInt(), (j['e'] as num).toInt(), (j['q'] as num).toDouble());

  @override
  String toString() => 'IntroRange($start–$end, ${score.toStringAsFixed(2)})';
}

int popCount32(int x) {
  var v = x & 0xFFFFFFFF;
  v = v - ((v >> 1) & 0x55555555);
  v = (v & 0x33333333) + ((v >> 2) & 0x33333333);
  return (((v + (v >> 4)) & 0x0F0F0F0F) * 0x01010101 & 0xFFFFFFFF) >> 24;
}

/// The intro of episode [a], found by comparing it with episode [b] at
/// every time offset. Null when nothing long and similar enough is shared.
IntroRange? findIntro(List<int> a, List<int> b) {
  if (a.length < kMinIntroFrames || b.length < kMinIntroFrames) return null;
  IntroRange? best;
  for (var off = -(b.length - kMinIntroFrames); off <= a.length - kMinIntroFrames; off++) {
    // a[i] lines up with b[i - off].
    final from = off > 0 ? off : 0;
    final to = (b.length + off) < a.length ? b.length + off : a.length;
    var runStart = -1, lastMatch = -1, matches = 0, gap = 0;

    void close() {
      if (runStart < 0) return;
      final len = lastMatch + 1 - runStart;
      if (len >= kMinIntroFrames) {
        final capped = len > kMaxIntroFrames ? kMaxIntroFrames : len;
        final score = matches / len;
        if (score >= kMinScore && (best == null || capped > best!.length ||
            (capped == best!.length && score > best!.score))) {
          best = IntroRange(runStart, runStart + capped, score);
        }
      }
      runStart = -1;
      matches = 0;
      gap = 0;
    }

    for (var i = from; i < to; i++) {
      final same = popCount32(a[i] ^ b[i - off]) <= kMaxBitDiff;
      if (same) {
        if (runStart < 0) runStart = i;
        lastMatch = i;
        matches++;
        gap = 0;
      } else if (runStart >= 0) {
        gap++;
        if (gap > kMaxGap) close();
      }
    }
    close();
  }
  return best;
}

/// The intro of [episode] from its neighbours: the longest trusted match
/// against any of them (prev/next episodes of the same series).
IntroRange? introFromNeighbours(List<int> episode, List<List<int>> neighbours) {
  IntroRange? best;
  for (final n in neighbours) {
    final r = findIntro(episode, n);
    if (r != null && (best == null || r.length > best.length)) best = r;
  }
  return best;
}

/// Whether [position] is inside the intro (with a second of slack at the
/// end, so the button doesn't flash on and off at the edge).
bool inIntro(IntroRange r, Duration position) =>
    position >= r.start && position < r.end - const Duration(seconds: 1);

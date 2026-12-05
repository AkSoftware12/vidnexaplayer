/// Live Wallpaper: choosing the part of the video. Pure Dart, unit-tested.
library;

const Duration kWallMin = Duration(seconds: 5);
const Duration kWallMax = Duration(seconds: 30);
const Duration kWallDefault = Duration(seconds: 10);

/// Where the wallpaper should go. Android's own picker decides in the end;
/// on many phones it offers "Home screen" / "Home and lock screen" itself.
enum WallTarget { home, lock, both }

class WallRange {
  const WallRange(this.start, this.length);

  final Duration start;
  final Duration length;
  Duration get end => start + length;

  @override
  bool operator ==(Object other) => other is WallRange && other.start == start && other.length == length;
  @override
  int get hashCode => Object.hash(start, length);
  @override
  String toString() => 'WallRange($start, $length)';
}

/// The first range for a video: [kWallDefault] long (or the whole video if
/// shorter), starting at [from] when it fits.
WallRange initialRange(Duration total, {Duration from = Duration.zero}) {
  final len = total < kWallDefault ? total : kWallDefault;
  return clampRange(WallRange(from, len), total);
}

/// Keeps the length within 5–30 s (or the whole video when it is shorter
/// than 5 s) and the range inside the video.
WallRange clampRange(WallRange r, Duration total) {
  if (total <= Duration.zero) return const WallRange(Duration.zero, Duration.zero);
  var len = r.length;
  if (len < kWallMin) len = kWallMin;
  if (len > kWallMax) len = kWallMax;
  if (len > total) len = total;
  var start = r.start.isNegative ? Duration.zero : r.start;
  if (start + len > total) start = total - len;
  return WallRange(start, len);
}

/// Dragging the yellow frame by [delta] (a fraction of the strip's width).
WallRange moveRange(WallRange r, double delta, Duration total) =>
    clampRange(WallRange(r.start + total * delta, r.length), total);

/// Dragging the frame's right edge by [delta] (fraction of the strip).
WallRange resizeRange(WallRange r, double delta, Duration total) =>
    clampRange(WallRange(r.start, r.length + total * delta), total);

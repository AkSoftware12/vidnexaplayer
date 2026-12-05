/// Monthly Recap maths: pure Dart, unit-tested with fake sessions.
library;

import '../../VideoPLayer/clean_title.dart';

enum RecapKind { video, music }

/// One stretch of watching or listening to one item.
class RecapSession {
  const RecapSession({
    required this.startMs,
    required this.mediaId,
    required this.title,
    required this.kind,
    required this.seconds,
    this.longestRunSeconds = 0,
    this.series,
    this.artist,
    this.folder,
  });

  /// Start time, milliseconds since epoch (UTC instant).
  final int startMs;
  final String mediaId;
  final String title;
  final RecapKind kind;

  /// Seconds actually played (pauses not counted).
  final int seconds;

  /// Longest stretch played without a pause, in seconds.
  final int longestRunSeconds;

  /// Series name (Series Mode) for videos, artist for songs.
  final String? series;
  final String? artist;

  /// Folder the video is in; hidden folders are left out of the recap.
  final String? folder;
}

class RecapTop {
  const RecapTop(this.name, this.seconds, {this.mediaId});
  final String name;
  final int seconds;

  /// For a thumbnail of the top video (only when the user turns them on).
  final String? mediaId;
}

class MonthlyRecap {
  const MonthlyRecap({
    required this.year,
    required this.month,
    required this.totalSeconds,
    required this.videoCount,
    required this.songCount,
    required this.topVideo,
    required this.topSong,
    required this.topArtist,
    required this.favouriteHour,
    required this.favouriteWeekday,
    required this.longestRunSeconds,
  });

  final int year;
  final int month;
  final int totalSeconds;
  final int videoCount;
  final int songCount;
  final RecapTop? topVideo;
  final RecapTop? topSong;
  final RecapTop? topArtist;

  /// 0..23, local time; null with no sessions.
  final int? favouriteHour;

  /// DateTime.monday (1) .. DateTime.sunday (7); null with no sessions.
  final int? favouriteWeekday;
  final int longestRunSeconds;

  double get hours => totalSeconds / 3600;

  /// The Home card only shows from one hour of watching up.
  bool get worthShowing => totalSeconds >= 3600;

  bool get isEmpty => totalSeconds == 0;
}

/// Offset from UTC for an instant (the phone's zone by default, so a
/// session at 23:30 on the 31st stays in that month).
typedef OffsetOf = Duration Function(int ms);

Duration _phoneOffset(int ms) => DateTime.fromMillisecondsSinceEpoch(ms).timeZoneOffset;

/// Local wall-clock time of [ms] as a UTC DateTime holding local fields.
DateTime localTime(int ms, [OffsetOf offsetOf = _phoneOffset]) =>
    DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).add(offsetOf(ms));

/// Recap for [year]/[month] (local time). Sessions in [hiddenFolders] are
/// left out. A session belongs to the month it started in.
MonthlyRecap computeRecap(
  Iterable<RecapSession> all,
  int year,
  int month, {
  Set<String> hiddenFolders = const {},
  OffsetOf offsetOf = _phoneOffset,
}) {
  final sessions = all.where((s) {
    if (s.seconds <= 0) return false;
    if (s.folder != null && hiddenFolders.contains(s.folder)) return false;
    final t = localTime(s.startMs, offsetOf);
    return t.year == year && t.month == month;
  }).toList();

  var total = 0, longest = 0;
  final videos = <String>{}, songs = <String>{};
  final byVideo = <String, int>{}, videoIds = <String, String>{};
  final bySong = <String, int>{}, byArtist = <String, int>{};
  final byHour = List<int>.filled(24, 0), byDay = List<int>.filled(8, 0);

  for (final s in sessions) {
    total += s.seconds;
    final run = s.longestRunSeconds > 0 ? s.longestRunSeconds : s.seconds;
    if (run > longest) longest = run;
    final t = localTime(s.startMs, offsetOf);
    byHour[t.hour] += s.seconds;
    byDay[t.weekday] += s.seconds;
    if (s.kind == RecapKind.video) {
      videos.add(s.mediaId);
      final name = (s.series?.trim().isNotEmpty ?? false) ? s.series!.trim() : s.title;
      byVideo[name] = (byVideo[name] ?? 0) + s.seconds;
      videoIds.putIfAbsent(name, () => s.mediaId);
    } else {
      songs.add(s.mediaId);
      bySong[s.title] = (bySong[s.title] ?? 0) + s.seconds;
      final a = s.artist?.trim();
      if (a != null && a.isNotEmpty && a != '<unknown>') {
        byArtist[a] = (byArtist[a] ?? 0) + s.seconds;
      }
    }
  }

  RecapTop? top(Map<String, int> m, {Map<String, String>? ids}) {
    if (m.isEmpty) return null;
    // Highest time; ties go to the name first in alphabetical order, so the
    // result does not depend on session order.
    final e = m.entries.reduce((a, b) =>
        b.value > a.value || (b.value == a.value && b.key.compareTo(a.key) < 0) ? b : a);
    return RecapTop(e.key, e.value, mediaId: ids?[e.key]);
  }

  int? argMax(List<int> xs, int from) {
    int? best;
    for (var i = from; i < xs.length; i++) {
      if (xs[i] > 0 && (best == null || xs[i] > xs[best])) best = i;
    }
    return best;
  }

  return MonthlyRecap(
    year: year,
    month: month,
    totalSeconds: total,
    videoCount: videos.length,
    songCount: songs.length,
    topVideo: top(byVideo, ids: videoIds),
    topSong: top(bySong),
    topArtist: top(byArtist),
    favouriteHour: argMax(byHour, 0),
    favouriteWeekday: argMax(byDay, 1),
    longestRunSeconds: longest,
  );
}

/// The month before [now]'s month, as (year, month).
(int, int) previousMonth(DateTime now) =>
    now.month == 1 ? (now.year - 1, 12) : (now.year, now.month - 1);

/// The Home card shows on days 1–7 of a month, for the month before.
bool isRecapWeek(DateTime now) => now.day <= 7;

/// Records older than 13 months are deleted.
DateTime pruneBefore(DateTime now) => DateTime(now.year - 1, now.month - 1, now.day);

/// Android's MediaStore BUCKET_ID for a folder path: Java's
/// `String.hashCode()` of the lower-cased path. photo_manager uses it as
/// the album id, which is what "Hide folder" stores.
String bucketIdOf(String folderPath) {
  var h = 0;
  for (final c in folderPath.toLowerCase().codeUnits) {
    h = (31 * h + c) & 0xFFFFFFFF;
  }
  if (h >= 0x80000000) h -= 0x100000000;
  return '$h';
}

/// "Mirzapur" from "Mirzapur.S02E04.1080p.WEB-DL.mkv"; null when the name
/// has no episode code (then it is not a series episode).
String? seriesNameOf(String fileTitle) {
  final m = RegExp(r'^(.+?)\s+S\d{2}E\d{2,3}').firstMatch(cleanTitle(fileTitle));
  final name = m?.group(1)?.replaceAll(RegExp(r'\s*\(\d{4}\)$'), '').trim();
  return (name == null || name.isEmpty) ? null : name;
}

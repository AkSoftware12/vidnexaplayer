import 'package:flutter_test/flutter_test.dart';
import 'package:videoplayer/features/recap/recap_stats.dart';
import 'package:videoplayer/features/recap/recap_strings.dart';

/// India: UTC+5:30, no daylight saving.
Duration ist(int _) => const Duration(hours: 5, minutes: 30);
Duration utc(int _) => Duration.zero;

/// A session starting at the given IST wall-clock time.
RecapSession at(
  int y,
  int mo,
  int d,
  int h,
  int mi, {
  String id = 'v1',
  String title = 'Video',
  RecapKind kind = RecapKind.video,
  int secs = 600,
  int run = 0,
  String? series,
  String? artist,
  String? folder,
}) {
  final utcMs = DateTime.utc(y, mo, d, h, mi).subtract(const Duration(hours: 5, minutes: 30)).millisecondsSinceEpoch;
  return RecapSession(
    startMs: utcMs,
    mediaId: id,
    title: title,
    kind: kind,
    seconds: secs,
    longestRunSeconds: run,
    series: series,
    artist: artist,
    folder: folder,
  );
}

void main() {
  group('totals', () {
    test('adds seconds, counts distinct videos and songs', () {
      final r = computeRecap([
        at(2026, 11, 2, 21, 0, id: 'a', secs: 1800),
        at(2026, 11, 3, 21, 0, id: 'a', secs: 1200),
        at(2026, 11, 4, 21, 0, id: 'b', secs: 600),
        at(2026, 11, 5, 8, 0, id: 's1', kind: RecapKind.music, title: 'Kesariya', secs: 240),
        at(2026, 11, 5, 8, 5, id: 's2', kind: RecapKind.music, title: 'Chaleya', secs: 180),
      ], 2026, 11, offsetOf: ist);
      expect(r.totalSeconds, 1800 + 1200 + 600 + 240 + 180);
      expect(r.videoCount, 2);
      expect(r.songCount, 2);
    });

    test('an empty month', () {
      final r = computeRecap(const [], 2026, 11, offsetOf: ist);
      expect(r.isEmpty, isTrue);
      expect(r.topVideo, isNull);
      expect(r.favouriteHour, isNull);
      expect(r.favouriteWeekday, isNull);
      expect(r.worthShowing, isFalse);
    });

    test('Home card needs at least one hour', () {
      expect(computeRecap([at(2026, 11, 2, 21, 0, secs: 3599)], 2026, 11, offsetOf: ist).worthShowing, isFalse);
      expect(computeRecap([at(2026, 11, 2, 21, 0, secs: 3600)], 2026, 11, offsetOf: ist).worthShowing, isTrue);
    });
  });

  group('month boundaries and time zone', () {
    test('23:50 IST on the 30th of Nov is November, though it is still Nov in UTC too', () {
      final s = at(2026, 11, 30, 23, 50);
      expect(computeRecap([s], 2026, 11, offsetOf: ist).totalSeconds, 600);
      expect(computeRecap([s], 2026, 12, offsetOf: ist).totalSeconds, 0);
    });

    test('00:10 IST on 1 Dec is December in India but November in UTC', () {
      final s = at(2026, 12, 1, 0, 10);
      expect(computeRecap([s], 2026, 12, offsetOf: ist).totalSeconds, 600);
      expect(computeRecap([s], 2026, 11, offsetOf: ist).totalSeconds, 0);
      expect(computeRecap([s], 2026, 11, offsetOf: utc).totalSeconds, 600);
    });

    test('a session crossing midnight belongs to the month it started in', () {
      final s = at(2026, 11, 30, 23, 30, secs: 7200);
      expect(computeRecap([s], 2026, 11, offsetOf: ist).totalSeconds, 7200);
      expect(computeRecap([s], 2026, 12, offsetOf: ist).totalSeconds, 0);
    });

    test('December → January rolls the year', () {
      final s = at(2027, 1, 1, 0, 5);
      expect(computeRecap([s], 2027, 1, offsetOf: ist).totalSeconds, 600);
      expect(computeRecap([s], 2026, 12, offsetOf: ist).totalSeconds, 0);
      expect(previousMonth(DateTime(2027, 1, 3)), (2026, 12));
      expect(previousMonth(DateTime(2026, 12, 3)), (2026, 11));
    });

    test('favourite hour uses local time', () {
      final r = computeRecap([at(2026, 11, 2, 22, 15, secs: 3000)], 2026, 11, offsetOf: ist);
      expect(r.favouriteHour, 22);
    });
  });

  group('tops', () {
    test('top video is the series with the most time across episodes', () {
      final r = computeRecap([
        at(2026, 11, 2, 21, 0, id: 'e1', title: 'Mirzapur S01E01', series: 'Mirzapur', secs: 1500),
        at(2026, 11, 3, 21, 0, id: 'e2', title: 'Mirzapur S01E02', series: 'Mirzapur', secs: 1500),
        at(2026, 11, 4, 21, 0, id: 'm', title: 'Jawan', secs: 2500),
      ], 2026, 11, offsetOf: ist);
      expect(r.topVideo!.name, 'Mirzapur');
      expect(r.topVideo!.seconds, 3000);
      expect(r.topVideo!.mediaId, 'e1');
    });

    test('top song and artist', () {
      final r = computeRecap([
        at(2026, 11, 2, 8, 0, id: 's1', kind: RecapKind.music, title: 'Kesariya', artist: 'Arijit Singh', secs: 300),
        at(2026, 11, 3, 8, 0, id: 's1', kind: RecapKind.music, title: 'Kesariya', artist: 'Arijit Singh', secs: 300),
        at(2026, 11, 3, 9, 0, id: 's2', kind: RecapKind.music, title: 'Chaleya', artist: 'Anirudh', secs: 500),
        at(2026, 11, 3, 9, 9, id: 's3', kind: RecapKind.music, title: 'Tum Hi Ho', artist: 'Arijit Singh', secs: 100),
      ], 2026, 11, offsetOf: ist);
      expect(r.topSong!.name, 'Kesariya');
      expect(r.topArtist!.name, 'Arijit Singh');
      expect(r.topArtist!.seconds, 700);
    });

    test('"<unknown>" artist is ignored', () {
      final r = computeRecap([
        at(2026, 11, 2, 8, 0, id: 's', kind: RecapKind.music, title: 'X', artist: '<unknown>'),
      ], 2026, 11, offsetOf: ist);
      expect(r.topArtist, isNull);
    });

    test('ties are decided by name, not by order', () {
      final a = at(2026, 11, 2, 8, 0, id: 'b', title: 'Beta', secs: 100);
      final b = at(2026, 11, 2, 9, 0, id: 'a', title: 'Alpha', secs: 100);
      expect(computeRecap([a, b], 2026, 11, offsetOf: ist).topVideo!.name, 'Alpha');
      expect(computeRecap([b, a], 2026, 11, offsetOf: ist).topVideo!.name, 'Alpha');
    });

    test('favourite day and longest run', () {
      // 1 Nov 2026 is a Sunday.
      final r = computeRecap([
        at(2026, 11, 1, 20, 0, secs: 4000, run: 3500),
        at(2026, 11, 2, 20, 0, secs: 1000, run: 1000),
        at(2026, 11, 8, 20, 0, secs: 500),
      ], 2026, 11, offsetOf: ist);
      expect(r.favouriteWeekday, DateTime.sunday);
      expect(r.longestRunSeconds, 3500);
    });
  });

  group('privacy', () {
    test('sessions in hidden folders are left out', () {
      final hidden = bucketIdOf('/storage/emulated/0/Movies/Private');
      final r = computeRecap([
        at(2026, 11, 2, 21, 0, id: 'p', title: 'Secret', secs: 5000, folder: hidden),
        at(2026, 11, 2, 22, 0, id: 'o', title: 'Open', secs: 100, folder: bucketIdOf('/storage/emulated/0/Movies')),
      ], 2026, 11, offsetOf: ist, hiddenFolders: {hidden});
      expect(r.totalSeconds, 100);
      expect(r.topVideo!.name, 'Open');
    });

    test('bucket id matches Android String.hashCode of the lower-cased path', () {
      // "/storage/emulated/0/dcim/camera".hashCode() in Java.
      expect(bucketIdOf('/storage/emulated/0/DCIM/Camera'), '-1739773001');
      expect(bucketIdOf('a'), '97');
    });
  });

  test('series name from a file title', () {
    expect(seriesNameOf('Mirzapur.S02E04.1080p.WEB-DL.mkv'), 'Mirzapur');
    expect(seriesNameOf('Scam.1992.S01E01.Hindi.720p.mkv'), 'Scam');
    expect(seriesNameOf('Jawan.2023.1080p.mkv'), isNull);
  });

  test('records older than 13 months are pruned', () {
    expect(pruneBefore(DateTime(2026, 12, 5)), DateTime(2025, 11, 5));
  });

  test('Home card only in days 1–7', () {
    expect(isRecapWeek(DateTime(2026, 12, 7)), isTrue);
    expect(isRecapWeek(DateTime(2026, 12, 8)), isFalse);
  });

  group('strings', () {
    test('Hindi time of day', () {
      expect(RecapStrings.hourLabel('hi', 22), 'रात 10 बजे');
      expect(RecapStrings.hourLabel('hi', 9), 'सुबह 9 बजे');
      expect(RecapStrings.hourLabel('hi', 0), 'रात 12 बजे');
      expect(RecapStrings.hourLabel('en', 22), '10 PM');
    });

    test('every recap string has Hindi', () {
      expect(RecapStrings.keys.where((k) => !RecapStrings.hasHindi(k)), isEmpty);
    });
  });
}

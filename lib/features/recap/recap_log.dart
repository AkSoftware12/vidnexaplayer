import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'recap_stats.dart';

/// Local log of play sessions for the Monthly Recap. Everything stays on
/// the phone; nothing here is ever uploaded.
///
/// A row is written when playback starts and updated every 30 seconds and
/// on pause / stop, so closing the app loses at most half a minute.
class RecapLog {
  RecapLog._();

  /// Kids Mode (and anything else private) turns logging off.
  static bool suppressed = false;

  static final RecapTracker video = RecapTracker._(RecapKind.video);
  static final RecapTracker music = RecapTracker._(RecapKind.music);

  static Future<Database>? _opening;

  static Future<Database> _open() => _opening ??= () async {
        final dir = await getDatabasesPath();
        final db = await openDatabase(
          p.join(dir, 'recap.db'),
          version: 1,
          onCreate: (db, _) async {
            await db.execute('''
              CREATE TABLE sessions(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                start INTEGER NOT NULL,
                media TEXT NOT NULL,
                title TEXT NOT NULL,
                kind INTEGER NOT NULL,
                secs INTEGER NOT NULL,
                run INTEGER NOT NULL,
                series TEXT,
                artist TEXT,
                folder TEXT
              )''');
            await db.execute('CREATE INDEX sessions_start ON sessions(start)');
          },
        );
        // 13 months is all the Recap list shows.
        await db.delete('sessions',
            where: 'start < ?', whereArgs: [pruneBefore(DateTime.now()).millisecondsSinceEpoch]);
        return db;
      }();

  static Future<int?> _insert(Map<String, Object?> row) async {
    try {
      return await (await _open()).insert('sessions', row);
    } catch (e) {
      debugPrint('RecapLog insert failed: $e');
      return null;
    }
  }

  static Future<void> _update(int id, int secs, int run) async {
    try {
      await (await _open()).update('sessions', {'secs': secs, 'run': run},
          where: 'id = ?', whereArgs: [id]);
    } catch (e) {
      debugPrint('RecapLog update failed: $e');
    }
  }

  /// Sessions that started in [from]..[to] (both local midnight bounds are
  /// widened by a day; [computeRecap] then picks the exact month).
  static Future<List<RecapSession>> sessionsBetween(DateTime from, DateTime to) async {
    try {
      final rows = await (await _open()).query(
        'sessions',
        where: 'start >= ? AND start < ? AND secs > 0',
        whereArgs: [
          from.subtract(const Duration(days: 1)).millisecondsSinceEpoch,
          to.add(const Duration(days: 1)).millisecondsSinceEpoch,
        ],
      );
      return rows.map(_fromRow).toList();
    } catch (e) {
      debugPrint('RecapLog query failed: $e');
      return const [];
    }
  }

  /// Sessions of one month.
  static Future<List<RecapSession>> month(int year, int month) =>
      sessionsBetween(DateTime(year, month), DateTime(year, month + 1));

  static RecapSession _fromRow(Map<String, Object?> r) => RecapSession(
        startMs: r['start'] as int,
        mediaId: r['media'] as String,
        title: r['title'] as String,
        kind: (r['kind'] as int) == 1 ? RecapKind.music : RecapKind.video,
        seconds: r['secs'] as int,
        longestRunSeconds: r['run'] as int,
        series: r['series'] as String?,
        artist: r['artist'] as String?,
        folder: r['folder'] as String?,
      );

  /// Debug builds only: fake sessions for the last and this month, so the
  /// Recap can be tried without watching for an hour.
  static Future<void> addFakeData() async {
    if (!kReleaseMode) {
      final now = DateTime.now();
      final (y, m) = previousMonth(now);
      final rows = <Map<String, Object?>>[];
      final titles = ['Mirzapur', 'Panchayat', 'Kota Factory', 'Family Trip Goa'];
      final songs = [('Kesariya', 'Arijit Singh'), ('Tum Hi Ho', 'Arijit Singh'), ('Chaleya', 'Anirudh')];
      for (var d = 1; d <= 26; d += 1) {
        final t = DateTime(y, m, d, d.isEven ? 22 : 21, 10);
        final v = titles[d % titles.length];
        rows.add({
          'start': t.millisecondsSinceEpoch, 'media': 'fake_v$d', 'title': '$v E$d',
          'kind': 0, 'secs': 1500 + d * 40, 'run': 1200 + d * 30,
          'series': d % titles.length < 3 ? v : null, 'artist': null, 'folder': null,
        });
        final s = songs[d % songs.length];
        rows.add({
          'start': t.add(const Duration(hours: 1)).millisecondsSinceEpoch, 'media': 'fake_s${d % 3}',
          'title': s.$1, 'kind': 1, 'secs': 600, 'run': 600, 'series': null, 'artist': s.$2, 'folder': null,
        });
      }
      final db = await _open();
      final batch = db.batch();
      for (final r in rows) {
        batch.insert('sessions', r);
      }
      await batch.commit(noResult: true);
    }
  }

  /// Debug builds only: remove the fake rows again.
  static Future<void> clearFakeData() async {
    if (!kReleaseMode) {
      await (await _open()).delete('sessions', where: "media LIKE 'fake_%'");
    }
  }
}

/// Follows one player: [play] / [pause] as its state changes, [stop] when
/// the item changes or the player closes.
class RecapTracker {
  RecapTracker._(this.kind);

  final RecapKind kind;

  String? _media;
  Map<String, Object?>? _meta;
  int? _rowId;
  Future<int?>? _inserting;
  int _secs = 0; // finished play runs
  int _run = 0; // longest run so far
  DateTime? _playingSince;
  Timer? _tick;

  /// Starts or resumes counting [mediaId]. A different id closes the
  /// previous session first.
  void play(String mediaId, {required String title, String? series, String? artist, String? folder}) {
    if (RecapLog.suppressed) {
      stop();
      return;
    }
    if (_media != mediaId) {
      stop();
      _media = mediaId;
      _meta = {
        'start': DateTime.now().millisecondsSinceEpoch,
        'media': mediaId,
        'title': title,
        'kind': kind == RecapKind.music ? 1 : 0,
        'series': series,
        'artist': artist,
        'folder': folder,
      };
    }
    _playingSince ??= DateTime.now();
    _tick ??= Timer.periodic(const Duration(seconds: 30), (_) => _save());
  }

  void pause() {
    final since = _playingSince;
    if (since == null) return;
    final run = DateTime.now().difference(since).inSeconds;
    _secs += run;
    if (run > _run) _run = run;
    _playingSince = null;
    _tick?.cancel();
    _tick = null;
    _save();
  }

  /// Ends the session (item changed, player closed).
  void stop() {
    pause();
    _media = null;
    _meta = null;
    _rowId = null;
    _inserting = null;
    _secs = 0;
    _run = 0;
  }

  /// Writes the row (first time once 10 s were played) or updates it.
  void _save() {
    final meta = _meta;
    if (meta == null) return;
    final live = _playingSince == null ? 0 : DateTime.now().difference(_playingSince!).inSeconds;
    final secs = _secs + live;
    final run = live > _run ? live : _run;
    if (secs < 10) return;
    final id = _rowId;
    if (id != null) {
      RecapLog._update(id, secs, run);
      return;
    }
    final pending = _inserting;
    if (pending != null) {
      pending.then((rid) {
        if (rid != null) RecapLog._update(rid, secs, run);
      });
      return;
    }
    final f = RecapLog._insert({...meta, 'secs': secs, 'run': run});
    _inserting = f;
    f.then((rid) {
      if (identical(_inserting, f)) _rowId = rid;
    });
  }
}

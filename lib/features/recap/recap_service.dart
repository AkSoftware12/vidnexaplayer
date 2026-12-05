import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../Analytics/screen_analytics.dart';
import '../../Home/HomeScreen/hidden_folders.dart';
import 'recap_log.dart';
import 'recap_stats.dart';

/// Loads recaps from [RecapLog] and remembers the Home card's "Later".
/// Only two events go to Firebase — `recap_viewed` and `recap_shared` —
/// with the month and nothing about what was watched.
class RecapService {
  RecapService._();

  static const _dismissPrefix = 'recap_later_';
  static const thumbsKey = 'recap_show_thumbs';

  static Future<MonthlyRecap> load(int year, int month) async {
    await HiddenFolders.load();
    final sessions = await RecapLog.month(year, month);
    return computeRecap(sessions, year, month, hiddenFolders: HiddenFolders.ids.value);
  }

  /// The last 12 months, newest first, without empty ones.
  static Future<List<MonthlyRecap>> lastTwelve({DateTime? now}) async {
    final n = now ?? DateTime.now();
    final out = <MonthlyRecap>[];
    for (var i = 0; i < 12; i++) {
      final d = DateTime(n.year, n.month - i);
      final r = await load(d.year, d.month);
      if (!r.isEmpty) out.add(r);
    }
    return out;
  }

  /// The recap the Home card offers now, or null: days 1–7 only, last
  /// month, an hour or more, not put off with "Later".
  static Future<MonthlyRecap?> homeCard({DateTime? now}) async {
    final n = now ?? DateTime.now();
    if (!isRecapWeek(n)) return null;
    final (y, m) = previousMonth(n);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('$_dismissPrefix$y-$m') ?? false) return null;
    } catch (_) {}
    final r = await load(y, m);
    return r.worthShowing ? r : null;
  }

  static Future<void> dismiss(int year, int month) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('$_dismissPrefix$year-$month', true);
    } catch (_) {}
  }

  static void logViewed(MonthlyRecap r) => _event('recap_viewed', r);
  static void logShared(MonthlyRecap r) => _event('recap_shared', r);

  static void _event(String name, MonthlyRecap r) {
    unawaited(safeLogAnalytics(() => FirebaseAnalytics.instance.logEvent(
          name: name,
          parameters: {'month': '${r.year}-${r.month.toString().padLeft(2, '0')}'},
        )));
  }
}

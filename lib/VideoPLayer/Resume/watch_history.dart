import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// When each local video was last opened in the player and how far it was
/// ever watched (0..1).
///
/// [PlaybackPositionStore] forgets a video once it is finished — right for a
/// resume prompt, but Smart Cleanup ("watched fully, not opened in 7 days")
/// and Series ("✔ watched") need to remember exactly that. Keyed by
/// `AssetEntity.id`, one JSON map under one preferences key, capped.
class WatchHistory {
  WatchHistory._();

  static const String _key = 'video_watch_history_v1';
  static const String _sinceKey = 'video_watch_history_since';
  static const int _maxEntries = 3000;

  /// A video counts as watched from this fraction on.
  static const double watchedFraction = 0.9;

  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Map<String, dynamic>? _cache;
  static Future<void>? _loading;
  static DateTime? _since;
  static Timer? _flushTimer;

  /// When this install started keeping the history. "Never opened" only
  /// means something once the history is old enough to have seen them.
  static DateTime get trackingSince => _since ?? DateTime.now();

  static Future<void> ensureLoaded() {
    if (_cache != null) return Future<void>.value();
    return _loading ??= _read().then((_) {
      _loading = null;
      revision.value++;
    });
  }

  static Future<void> _read() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final sinceMs = prefs.getInt(_sinceKey);
      if (sinceMs == null) {
        final now = DateTime.now();
        await prefs.setInt(_sinceKey, now.millisecondsSinceEpoch);
        _since = now;
      } else {
        _since = DateTime.fromMillisecondsSinceEpoch(sinceMs);
      }
      final raw = prefs.getString(_key);
      final decoded = raw == null || raw.isEmpty ? null : jsonDecode(raw);
      _cache = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (_) {
      _cache = <String, dynamic>{};
    }
  }

  static Map<String, dynamic>? _entry(String id) {
    final e = _cache?[id];
    return e is Map<String, dynamic> ? e : null;
  }

  /// Last time [id] was opened in the player, or null.
  static DateTime? lastOpened(String id) {
    final ms = _entry(id)?['o'];
    return ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  }

  /// Furthest fraction of [id] ever reached, or null if never opened.
  static double? maxProgress(String id) {
    final m = _entry(id)?['m'];
    return m is int ? m / 1000.0 : null;
  }

  static bool isWatched(String id) => (maxProgress(id) ?? 0) >= watchedFraction;

  static Future<void> markOpened(String id) async {
    if (id.trim().isEmpty) return;
    await ensureLoaded();
    final data = _cache!;
    final e = Map<String, dynamic>.from(_entry(id) ?? const {});
    e['o'] = DateTime.now().millisecondsSinceEpoch;
    e['m'] ??= 0;
    data[id] = e;
    _prune(data);
    await _flush();
  }

  /// Called from the position ticker; written to disk at most every few
  /// seconds, and only when the furthest point grew.
  static void updateProgress(String id, Duration position, Duration duration) {
    if (id.trim().isEmpty || duration <= Duration.zero) return;
    final data = _cache;
    if (data == null) return;
    final e = _entry(id);
    if (e == null) return; // markOpened runs first
    final m = (position.inMilliseconds * 1000 ~/ duration.inMilliseconds).clamp(0, 1000);
    final old = e['m'] is int ? e['m'] as int : 0;
    if (m <= old) return;
    final crossed = old < watchedFraction * 1000 && m >= watchedFraction * 1000;
    e['m'] = m;
    if (crossed) {
      unawaited(_flush());
    } else {
      _flushTimer ??= Timer(const Duration(seconds: 8), () {
        _flushTimer = null;
        unawaited(_flush());
      });
    }
  }

  static Future<void> markFinished(String id) async {
    if (id.trim().isEmpty) return;
    await ensureLoaded();
    final e = Map<String, dynamic>.from(_entry(id) ?? const {});
    e['o'] ??= DateTime.now().millisecondsSinceEpoch;
    e['m'] = 1000;
    _cache![id] = e;
    await _flush();
  }

  static void _prune(Map<String, dynamic> data) {
    if (data.length <= _maxEntries) return;
    final entries = data.entries.toList()
      ..sort((a, b) {
        final at = a.value is Map ? (a.value['o'] as int? ?? 0) : 0;
        final bt = b.value is Map ? (b.value['o'] as int? ?? 0) : 0;
        return bt.compareTo(at);
      });
    data
      ..clear()
      ..addEntries(entries.take(_maxEntries));
  }

  static Future<void> _flush() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    revision.value++;
    final data = _cache;
    if (data == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(data));
    } catch (_) {
      // Non-fatal: a lost history entry only weakens a suggestion.
    }
  }
}

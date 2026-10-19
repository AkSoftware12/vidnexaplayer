import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:on_audio_query_forked/on_audio_query.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The device's song list plus the little bits of state the Music tab keeps
/// about it: favourites and per-song play counts.
///
/// One instance for the whole app, so the Library tab, its quick-access
/// collections and the players all read the same list — scanning MediaStore
/// once instead of every time a view is rebuilt.
class MusicLibraryStore {
  MusicLibraryStore._();
  static final MusicLibraryStore instance = MusicLibraryStore._();

  static const String _favKey = 'music_favourites';
  static const String _countsKey = 'music_play_counts';

  final OnAudioQuery _query = OnAudioQuery();

  /// `null` while the first scan is running.
  final ValueNotifier<List<SongModel>?> songs = ValueNotifier(null);
  final ValueNotifier<Set<int>> favourites = ValueNotifier(<int>{});
  final ValueNotifier<Map<int, int>> playCounts = ValueNotifier(<int, int>{});

  Future<void>? _prefsLoad;
  Future<void>? _songsLoad;

  /// Scans the device once; later calls reuse that scan unless [force].
  Future<void> ensureSongs({bool force = false}) {
    if (force || _songsLoad == null) _songsLoad = _loadSongs();
    return _songsLoad!;
  }

  Future<void> _loadSongs() async {
    try {
      final list = await _query.querySongs(
        sortType: null,
        orderType: OrderType.ASC_OR_SMALLER,
        uriType: UriType.EXTERNAL,
        ignoreCase: true,
      );
      songs.value = list;
    } catch (_) {
      songs.value = const [];
      // Let the next visit try again instead of caching the failure.
      _songsLoad = null;
    }
  }

  Future<void> ensurePrefs() => _prefsLoad ??= _loadPrefs();

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      favourites.value = (prefs.getStringList(_favKey) ?? const [])
          .map(int.tryParse)
          .whereType<int>()
          .toSet();

      final raw = prefs.getString(_countsKey);
      if (raw != null) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        playCounts.value = {
          for (final e in decoded.entries)
            if (int.tryParse(e.key) != null) int.parse(e.key): (e.value as num).toInt(),
        };
      }
    } catch (_) {
      // Corrupt prefs just mean starting from empty.
    }
  }

  bool isFavourite(int id) => favourites.value.contains(id);

  Future<void> toggleFavourite(int id) async {
    await ensurePrefs();
    final next = Set<int>.from(favourites.value);
    if (!next.remove(id)) next.add(id);
    favourites.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_favKey, next.map((e) => '$e').toList());
    } catch (_) {}
  }

  Future<void> recordPlay(int id) async {
    await ensurePrefs();
    final next = Map<int, int>.from(playCounts.value);
    next[id] = (next[id] ?? 0) + 1;
    playCounts.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _countsKey,
        jsonEncode({for (final e in next.entries) '${e.key}': e.value}),
      );
    } catch (_) {}
  }

  // ---------------- Quick-access collections ----------------

  List<SongModel> favouriteSongs(List<SongModel> all) {
    final fav = favourites.value;
    return all.where((s) => fav.contains(s.id)).toList();
  }

  List<SongModel> mostPlayed(List<SongModel> all, {int limit = 50}) {
    final counts = playCounts.value;
    final played = all.where((s) => (counts[s.id] ?? 0) > 0).toList()
      ..sort((a, b) => (counts[b.id] ?? 0).compareTo(counts[a.id] ?? 0));
    return played.take(limit).toList();
  }

  List<SongModel> recentlyAdded(List<SongModel> all, {int limit = 50}) {
    final sorted = List<SongModel>.from(all)
      ..sort((a, b) => (b.dateAdded ?? 0).compareTo(a.dateAdded ?? 0));
    return sorted.take(limit).toList();
  }

  /// WhatsApp keeps received audio and voice notes under its own media
  /// folders; MediaStore indexes the ones not hidden by a `.nomedia`.
  List<SongModel> whatsappAudio(List<SongModel> all) =>
      all.where((s) => s.data.toLowerCase().contains('whatsapp')).toList();
}

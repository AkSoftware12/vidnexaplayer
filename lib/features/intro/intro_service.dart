import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../series/series_repository.dart';
import 'intro_match.dart';

/// Finds intros of Series Mode episodes, on the phone, in the background:
/// one episode at a time, only while charging or above 30% battery. Results
/// are cached per file (size + date), so a changed file is done again.
class IntroService {
  IntroService._();
  static final IntroService instance = IntroService._();

  static const _channel = MethodChannel('com.vidnexa.videoplayer/intro');
  static const _kResults = 'intro_results_v1';
  static const _kAutoSkip = 'intro_auto_skip';

  /// Seconds of audio fingerprinted from the start of each episode.
  static const int scanSeconds = 300;

  /// "Skip intros automatically" (Settings → Player), default off.
  final ValueNotifier<bool> autoSkip = ValueNotifier(false);

  /// Bumped when a result arrives, so an open player can pick it up.
  final ValueNotifier<int> revision = ValueNotifier(0);

  Map<String, Map<String, dynamic>> _results = {};
  Future<void>? _loading;
  final List<SeriesEpisode> _queue = [];
  bool _running = false;

  Future<void> load() => _loading ??= () async {
        try {
          final p = await SharedPreferences.getInstance();
          autoSkip.value = p.getBool(_kAutoSkip) ?? false;
          final raw = p.getString(_kResults);
          if (raw != null) {
            _results = (jsonDecode(raw) as Map).map((k, v) => MapEntry(k as String, Map<String, dynamic>.from(v as Map)));
          }
        } catch (e) {
          debugPrint('IntroService load failed: $e');
        }
      }();

  Future<void> setAutoSkip(bool on) async {
    autoSkip.value = on;
    try {
      (await SharedPreferences.getInstance()).setBool(_kAutoSkip, on);
    } catch (_) {}
  }

  /// The intro of [assetId], if one was found with confidence.
  IntroRange? introOf(String assetId) {
    final r = _results[assetId]?['r'];
    return r is Map ? IntroRange.fromJson(r) : null;
  }

  /// A Series Mode episode was opened: do it and its neighbours first,
  /// then the rest of the series, in the background.
  Future<void> onEpisodeOpened(String assetId) async {
    await load();
    final repo = SeriesRepository.instance;
    await repo.load();
    final series = repo.seriesOf(assetId);
    if (series == null) return;
    final eps = series.episodes;
    final i = eps.indexWhere((e) => e.id == assetId);
    final order = [
      if (i >= 0) eps[i],
      if (i > 0) eps[i - 1],
      if (i >= 0 && i + 1 < eps.length) eps[i + 1],
      ...eps,
    ];
    // Urgent ones go to the front.
    _queue
      ..removeWhere((e) => order.any((o) => o.id == e.id))
      ..insertAll(0, order.toSet().toList());
    unawaited(_drain());
  }

  Future<void> _drain() async {
    if (_running) return;
    _running = true;
    try {
      while (_queue.isNotEmpty) {
        if (!await _batteryOk()) break; // try again on the next episode open
        final ep = _queue.removeAt(0);
        await _process(ep);
      }
    } finally {
      _running = false;
    }
  }

  Future<bool> _batteryOk() async {
    try {
      final b = await _channel.invokeMapMethod<String, dynamic>('battery');
      return (b?['charging'] as bool? ?? false) || ((b?['level'] as num?) ?? 100) > 30;
    } catch (_) {
      return false;
    }
  }

  Future<void> _process(SeriesEpisode ep) async {
    final sig = await _signature(ep.asset);
    if (sig == null || _results[ep.id]?['sig'] == sig) return;
    final series = SeriesRepository.instance.seriesOf(ep.id);
    if (series == null) return;
    final eps = series.episodes;
    final i = eps.indexWhere((e) => e.id == ep.id);
    final neighbours = [if (i > 0) eps[i - 1], if (i + 1 < eps.length) eps[i + 1]];
    if (neighbours.isEmpty) return;

    final mine = await _fingerprint(ep.asset);
    if (mine == null) return;
    final others = <List<int>>[];
    for (final n in neighbours) {
      final f = await _fingerprint(n.asset);
      if (f != null) others.add(f);
    }
    final range = await Isolate.run(() => introFromNeighbours(mine, others));
    _results[ep.id] = {'sig': sig, 'r': range?.toJson()};
    revision.value++;
    try {
      (await SharedPreferences.getInstance()).setString(_kResults, jsonEncode(_results));
    } catch (_) {}
  }

  Future<String?> _signature(AssetEntity a) async {
    final f = await a.originFile;
    if (f == null) return null;
    final st = await f.stat();
    return '${st.size}:${st.modified.millisecondsSinceEpoch}';
  }

  /// Fingerprint from the file cache, or decoded natively and cached.
  Future<List<int>?> _fingerprint(AssetEntity a) async {
    try {
      final sig = await _signature(a);
      if (sig == null) return null;
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/intro');
      final cache = File('${dir.path}/${a.id}_${sig.replaceAll(':', '_')}.fp');
      if (await cache.exists()) {
        // Copied into a fresh (aligned) buffer before viewing as 32-bit ints.
        return Uint8List.fromList(await cache.readAsBytes()).buffer.asInt32List();
      }
      final file = await a.originFile;
      if (file == null) return null;
      final fp = await _channel.invokeMethod<Int32List>('fingerprint', {'path': file.path, 'seconds': scanSeconds});
      if (fp == null) return null;
      await dir.create(recursive: true);
      // Old fingerprints of this episode (file changed) go.
      await for (final old in dir.list()) {
        if (old.path.contains('/${a.id}_')) await old.delete();
      }
      await cache.writeAsBytes(fp.buffer.asUint8List(), flush: true);
      return fp;
    } catch (e) {
      debugPrint('Intro fingerprint failed: $e');
      return null;
    }
  }
}

import 'package:videoplayer/Utils/pm_filter.dart';
import 'package:flutter/foundation.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../VideoPLayer/Resume/playback_position_store.dart';
import '../../VideoPLayer/Resume/watch_history.dart';
import 'episode_parser.dart';

enum EpisodeStatus { none, partial, watched }

class SeriesEpisode {
  const SeriesEpisode(this.asset, this.info);
  final AssetEntity asset;
  final EpisodeInfo info;

  String get id => asset.id;

  EpisodeStatus get status {
    if (WatchHistory.isWatched(id)) return EpisodeStatus.watched;
    if (PlaybackPositionStore.positionOf(id) != null) return EpisodeStatus.partial;
    return EpisodeStatus.none;
  }
}

class Series {
  Series(this.key, this.name, this.episodes);

  final String key;
  final String name;

  /// Sorted by season, then episode.
  final List<SeriesEpisode> episodes;

  List<int> get seasons => episodes.map((e) => e.info.season).toSet().toList()..sort();

  int get watchedCount => episodes.where((e) => e.status == EpisodeStatus.watched).length;

  List<SeriesEpisode> inSeason(int season) =>
      episodes.where((e) => e.info.season == season).toList();

  bool seasonWatched(int season) =>
      inSeason(season).every((e) => e.status == EpisodeStatus.watched);

  /// The most recently opened episode, or null if none was ever opened.
  SeriesEpisode? get lastOpened {
    SeriesEpisode? best;
    DateTime? bestAt;
    for (final e in episodes) {
      final at = WatchHistory.lastOpened(e.id);
      if (at != null && (bestAt == null || at.isAfter(bestAt))) {
        best = e;
        bestAt = at;
      }
    }
    return best;
  }

  /// What "Continue" plays: the last opened episode if it is unfinished, the
  /// one after it if it was finished, otherwise the first episode. Null once
  /// the last episode is watched.
  SeriesEpisode? get continueEpisode {
    final last = lastOpened;
    if (last == null) return episodes.first;
    if (last.status != EpisodeStatus.watched) return last;
    final i = episodes.indexOf(last);
    for (var j = i + 1; j < episodes.length; j++) {
      if (episodes[j].status != EpisodeStatus.watched) return episodes[j];
    }
    return null;
  }

  /// Whether anything of this series was opened in the app.
  bool get started => lastOpened != null;
}

/// Groups every video on the phone into series by file name. Built once per
/// session (on first use) and on pull-to-refresh; names only, so even a big
/// library is a quick pass.
class SeriesRepository {
  SeriesRepository._();
  static final SeriesRepository instance = SeriesRepository._();

  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  List<Series>? _series;
  Map<String, Series> _byAsset = const {};
  Future<List<Series>>? _loading;

  List<Series>? get cached => _series;

  /// The series [assetId] belongs to, from the last load.
  Series? seriesOf(String assetId) => _byAsset[assetId];

  SeriesEpisode? episodeOf(String assetId) {
    final s = _byAsset[assetId];
    if (s == null) return null;
    for (final e in s.episodes) {
      if (e.id == assetId) return e;
    }
    return null;
  }

  Future<List<Series>> load({bool force = false}) {
    if (!force && _series != null) return Future.value(_series!);
    return _loading ??= _build().whenComplete(() => _loading = null);
  }

  Future<List<Series>> _build() async {
    await Future.wait([
      WatchHistory.ensureLoaded(),
      PlaybackPositionStore.ensureLoaded(),
    ]);
    final List<AssetEntity> all = [];
    try {
      final ps = await PhotoManager.getPermissionState(
        requestOption: const PermissionRequestOption(
          androidPermission: AndroidPermission(type: RequestType.video, mediaLocation: false),
        ),
      );
      if (ps.hasAccess) {
        final paths = await PhotoManager.getAssetPathList(type: RequestType.video, onlyAll: true, filterOption: await PmFilter.option());
        if (paths.isNotEmpty) {
          final album = paths.first;
          final count = await album.assetCountAsync;
          const page = 500;
          for (var p = 0; p * page < count; p++) {
            all.addAll(await album.getAssetListPaged(page: p, size: page));
          }
        }
      }
    } catch (e) {
      debugPrint('Series scan failed: $e');
    }

    final groups = <String, List<SeriesEpisode>>{};
    final names = <String, String>{};
    for (final a in all) {
      final title = a.title ?? '';
      if (title.isEmpty) continue;
      final folder = _folderName(a.relativePath);
      final info = EpisodeParser.parse(title, folder: folder);
      if (info == null) continue;
      groups.putIfAbsent(info.key, () => []).add(SeriesEpisode(a, info));
      names.putIfAbsent(info.key, () => info.series);
    }

    final out = <Series>[];
    final byAsset = <String, Series>{};
    groups.forEach((key, eps) {
      eps.sort((a, b) => a.info.order.compareTo(b.info.order));
      // The same episode twice (two qualities): keep the first.
      final unique = <SeriesEpisode>[];
      final seen = <int>{};
      for (final e in eps) {
        if (seen.add(e.info.order)) unique.add(e);
      }
      if (unique.length < 2) return;
      final s = Series(key, names[key]!, unique);
      out.add(s);
      for (final e in unique) {
        byAsset[e.id] = s;
      }
    });
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _series = out;
    _byAsset = byAsset;
    revision.value++;
    return out;
  }

  static String? _folderName(String? relativePath) {
    if (relativePath == null) return null;
    final parts = relativePath.split('/').where((p) => p.trim().isNotEmpty).toList();
    if (parts.isEmpty) return null;
    final last = parts.last;
    // A season folder ("Season 2") says nothing about the name; go one up.
    if (RegExp(r'^(season|s)\s*\d+$', caseSensitive: false).hasMatch(last) && parts.length > 1) {
      return parts[parts.length - 2];
    }
    return last;
  }
}

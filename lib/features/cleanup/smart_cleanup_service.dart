import 'package:videoplayer/Utils/pm_filter.dart';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../VideoPLayer/Resume/playback_position_store.dart';
import '../../VideoPLayer/Resume/watch_history.dart';
import '../gallery/presentation/services/gallery_favourites.dart';

/// The four kinds of video Smart Cleanup suggests. A video is in one group
/// only, the first that fits in this order.
enum CleanupGroup { watched, neverOpened, large, whatsapp }

class CleanupItem {
  const CleanupItem(this.asset, this.size, this.group);
  final AssetEntity asset;
  final int size;
  final CleanupGroup group;

  String get id => asset.id;
}

class CleanupResult {
  const CleanupResult(this.items, this.at);

  final List<CleanupItem> items;
  final DateTime at;

  int get totalBytes => items.fold(0, (s, i) => s + i.size);
  int get count => items.length;

  List<CleanupItem> inGroup(CleanupGroup g) => items.where((i) => i.group == g).toList()
    ..sort((a, b) => b.size.compareTo(a.size));

  int get groupCount => CleanupGroup.values.where((g) => items.any((i) => i.group == g)).length;
}

/// Finds videos that are probably safe to remove. It only ever SUGGESTS:
/// nothing is deleted unless the user selects it and confirms, and then it
/// goes to the system Recycle Bin (Android 11+), from where it can be put
/// back for 30 days.
///
/// Never suggested: favourites, videos with bookmarks, Private Vault files
/// (they are not in MediaStore at all), anything added in the last 7 days,
/// and videos the user marked "never suggest".
class SmartCleanupService {
  SmartCleanupService._();
  static final SmartCleanupService instance = SmartCleanupService._();

  static const MethodChannel _sizes = MethodChannel('com.vidnexa.videoplayer/media_size');
  static const String _neverKey = 'cleanup_never_suggest';

  /// Home shows its card only above this much.
  static const int homeCardThreshold = 1024 * 1024 * 1024;

  static const Duration newGrace = Duration(days: 7);
  static const Duration watchedIdle = Duration(days: 7);
  static const Duration oldAge = Duration(days: 30);
  static const Duration neverOpenedAge = Duration(days: 90);

  /// "Never opened" needs a history long enough to have seen them opened.
  static const Duration minTracking = Duration(days: 14);
  static const int largeBytes = 1024 * 1024 * 1024;

  final ValueNotifier<CleanupResult?> result = ValueNotifier<CleanupResult?>(null);
  Future<CleanupResult>? _scanning;
  Set<String>? _never;

  Future<Set<String>> _neverSuggest() async {
    if (_never != null) return _never!;
    try {
      final p = await SharedPreferences.getInstance();
      _never = (p.getStringList(_neverKey) ?? const []).toSet();
    } catch (_) {
      _never = <String>{};
    }
    return _never!;
  }

  Future<void> neverSuggest(String id) async {
    final set = await _neverSuggest();
    set.add(id);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(_neverKey, set.toList());
    } catch (_) {}
    final r = result.value;
    if (r != null) {
      result.value = CleanupResult(r.items.where((i) => i.id != id).toList(), r.at);
    }
  }

  /// Cached for an hour unless [force].
  Future<CleanupResult> scan({bool force = false}) {
    final r = result.value;
    if (!force && r != null && DateTime.now().difference(r.at) < const Duration(hours: 1)) {
      return Future.value(r);
    }
    return _scanning ??= _scan().whenComplete(() => _scanning = null);
  }

  Future<CleanupResult> _scan() async {
    final now = DateTime.now();
    final items = <CleanupItem>[];
    try {
      final ps = await PhotoManager.getPermissionState(
        requestOption: const PermissionRequestOption(
          androidPermission: AndroidPermission(type: RequestType.video, mediaLocation: false),
        ),
      );
      if (!ps.hasAccess) return _publish(CleanupResult(const [], now));

      await Future.wait([
        WatchHistory.ensureLoaded(),
        PlaybackPositionStore.ensureLoaded(),
        GalleryFavourites.instance.ensureLoaded(),
      ]);
      final never = await _neverSuggest();
      final prefs = await SharedPreferences.getInstance();
      final recent = (prefs.getStringList('recently_played_videos') ?? const []).toSet();
      final favourites = GalleryFavourites.instance.ids.value;

      Map<String, int> sizes = const {};
      if (Platform.isAndroid) {
        try {
          final raw = await _sizes.invokeMapMethod<String, dynamic>('videoSizes');
          sizes = {for (final e in (raw ?? const {}).entries) e.key: (e.value as num).toInt()};
        } catch (e) {
          debugPrint('videoSizes failed: $e');
        }
      }

      final paths = await PhotoManager.getAssetPathList(type: RequestType.video, onlyAll: true, filterOption: await PmFilter.option());
      if (paths.isEmpty) return _publish(CleanupResult(const [], now));
      final album = paths.first;
      final count = await album.assetCountAsync;
      final trackedLongEnough = now.difference(WatchHistory.trackingSince) >= minTracking;

      const page = 500;
      for (var p = 0; p * page < count; p++) {
        final assets = await album.getAssetListPaged(page: p, size: page);
        for (final a in assets) {
          final id = a.id;
          if (never.contains(id) || favourites.contains(id)) continue;
          final added = a.createDateTime;
          if (now.difference(added) < newGrace) continue;
          if (prefs.containsKey('video_bookmarks_$id')) continue;

          final size = sizes[id] ?? 0;
          final opened = WatchHistory.lastOpened(id);
          final idleFor = opened == null ? null : now.difference(opened);
          final group = _groupOf(
            asset: a,
            size: size,
            idleFor: idleFor,
            watched: WatchHistory.isWatched(id),
            everOpened: opened != null ||
                recent.contains(id) ||
                PlaybackPositionStore.positionOf(id) != null,
            age: now.difference(added),
            trackedLongEnough: trackedLongEnough,
          );
          if (group != null && size > 0) items.add(CleanupItem(a, size, group));
        }
      }
    } catch (e) {
      debugPrint('Smart cleanup scan failed: $e');
    }
    return _publish(CleanupResult(items, now));
  }

  CleanupGroup? _groupOf({
    required AssetEntity asset,
    required int size,
    required Duration? idleFor,
    required bool watched,
    required bool everOpened,
    required Duration age,
    required bool trackedLongEnough,
  }) {
    final notRecentlyOpened = idleFor == null || idleFor >= oldAge;
    if (watched && idleFor != null && idleFor >= watchedIdle) return CleanupGroup.watched;
    if (!everOpened && trackedLongEnough && age >= neverOpenedAge) return CleanupGroup.neverOpened;
    if (size >= largeBytes && notRecentlyOpened) return CleanupGroup.large;
    final path = (asset.relativePath ?? '').toLowerCase();
    if (path.contains('whatsapp') && age >= oldAge && notRecentlyOpened) return CleanupGroup.whatsapp;
    return null;
  }

  CleanupResult _publish(CleanupResult r) {
    result.value = r;
    return r;
  }

  /// Whether this phone has a system Recycle Bin (Android 11+).
  Future<bool> hasRecycleBin() async {
    if (!Platform.isAndroid) return false;
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      return info.version.sdkInt >= 30;
    } catch (_) {
      return false;
    }
  }

  /// Moves [items] to the Recycle Bin (Android 11+, the system asks the user
  /// to confirm) or deletes them (older Android, after our own confirm).
  /// Returns the ids that were removed.
  Future<List<String>> remove(List<CleanupItem> items, {required bool recycleBin}) async {
    if (items.isEmpty) return const [];
    List<String> done;
    try {
      done = recycleBin
          ? await PhotoManager.editor.android.moveToTrash(items.map((i) => i.asset).toList())
          : await PhotoManager.editor.deleteWithIds(items.map((i) => i.id).toList());
    } catch (e) {
      debugPrint('Cleanup remove failed: $e');
      done = const [];
    }
    if (done.isNotEmpty) {
      final gone = done.toSet();
      final r = result.value;
      if (r != null) {
        result.value = CleanupResult(r.items.where((i) => !gone.contains(i.id)).toList(), r.at);
      }
    }
    return done;
  }
}

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../Home/HomeScreen/hidden_folders.dart';
import '../../Utils/asset_file.dart';
import '../../VideoPLayer/Resume/playback_position_store.dart';
import '../../VideoPLayer/Resume/watch_history.dart';
import '../../VideoPLayer/clean_title.dart';
import '../series/episode_parser.dart';
import 'tv_prefs.dart';

/// One video, song or photo the TV can show: from MediaStore, or found on a
/// USB drive by walking it (TVs often never index USB drives into MediaStore).
class TvMedia {
  const TvMedia({
    required this.id,
    required this.path,
    required this.uri,
    required this.title,
    required this.duration,
    required this.size,
    required this.modified,
    required this.audio,
    required this.artist,
    required this.root,
    required this.dir,
    required this.dirPath,
    this.image = false,
    this.album,
  });

  /// MediaStore id for indexed files (so resume points carry over from the
  /// old TV screens), `file:<path>` for files found on a drive.
  final String id;
  final String path;

  /// content:// uri, or the plain path for USB files. media_kit plays both.
  final String uri;
  final String title;
  final Duration duration;
  final int size;
  final int modified;
  final bool audio;
  final bool image;
  final String? artist;
  final String? album;

  /// Mount root of the drive this file is on, when known.
  final String? root;
  final String dir;
  final String dirPath;

  /// File name without its extension.
  String get name => title.replaceFirst(RegExp(r'\.[^.]+$'), '');

  /// The short, readable name the phone's player shows ("Jailer 2 (2026)").
  String get display => audio ? name : cleanTitle(title);

  bool get video => !audio && !image;

  static TvMedia fromMap(Map m) => TvMedia(
        id: m['id'] as String? ?? '',
        path: m['path'] as String? ?? '',
        uri: m['uri'] as String? ?? '',
        title: m['title'] as String? ?? '',
        duration: Duration(milliseconds: (m['durationMs'] as num?)?.toInt() ?? 0),
        size: (m['size'] as num?)?.toInt() ?? 0,
        modified: (m['modified'] as num?)?.toInt() ?? 0,
        audio: m['audio'] as bool? ?? false,
        image: m['image'] as bool? ?? false,
        artist: m['artist'] as String?,
        album: m['album'] as String?,
        root: m['root'] as String?,
        dir: m['dir'] as String? ?? '',
        dirPath: m['dirPath'] as String? ?? '',
      );
}

/// A mounted drive (or the TV's own storage).
class TvRoot {
  const TvRoot(this.path, this.label, this.removable);
  final String path;
  final String label;
  final bool removable;
}

/// A folder of media on one drive.
class TvMediaFolder {
  const TvMediaFolder(this.path, this.name, this.items);
  final String path;
  final String name;
  final List<TvMedia> items;
}

/// A show: two or more episodes found by [EpisodeParser].
class TvSeries {
  const TvSeries(this.name, this.episodes);
  final String name;
  final List<TvMedia> episodes;
}

/// MediaStore's BUCKET_ID for a folder: Java's `String.hashCode()` of the
/// lower-cased path. Lets the TV use the phone's Hidden folders (album ids).
String tvBucketId(String dirPath) {
  var h = 0;
  for (final c in dirPath.toLowerCase().codeUnits) {
    h = (31 * h + c) & 0xFFFFFFFF;
  }
  if (h >= 0x80000000) h -= 0x100000000;
  return '$h';
}

/// The TV's single media source, shared by every tab: Home, Videos, Series,
/// Photos, Music and USB / Folders all read from here, so a pendrive shows
/// up everywhere at once. Re-scanned when a drive is plugged in or out.
class TvLibrary extends ChangeNotifier {
  TvLibrary._() {
    HiddenFolders.ids.addListener(_changed);
    TvPrefs.instance.locked.addListener(_changed);
  }
  static final TvLibrary instance = TvLibrary._();

  static const _m = MethodChannel('com.vidnexa.videoplayer/tv');

  List<TvMedia> _items = const [];
  List<TvRoot> _roots = const [];
  bool _loading = false;
  bool _loadedOnce = false;
  Future<void>? _running;
  bool _again = false;
  Timer? _rescan;
  List<TvSeries>? _series;
  final Map<String, String> _bucketIds = {};

  void _changed() {
    _series = null;
    notifyListeners();
  }

  /// Something that decides what is shown changed (PIN given, folder hidden).
  void touch() => _changed();

  /// Everything, hidden and locked folders included (Settings lists them).
  List<TvMedia> get items => _items;
  List<TvRoot> get roots => _roots;
  List<TvRoot> get drives => [for (final r in _roots) if (r.removable) r];

  /// True while a scan runs and nothing has been found yet, so screens show
  /// a spinner instead of "nothing here".
  bool get loading => _loading && _items.isEmpty;

  /// True once the first scan has finished (empty states only after this).
  bool get loadedOnce => _loadedOnce;

  /// Not in a folder hidden on the phone or the TV, nor in a PIN-locked one
  /// (until the PIN was given this session).
  bool shown(TvMedia m) {
    if (HiddenFolders.isHidden(_bucketIds[m.dirPath] ??= tvBucketId(m.dirPath))) return false;
    final p = TvPrefs.instance;
    return p.unlocked || !p.locked.value.contains(m.dirPath);
  }

  List<TvMedia> get videos => [for (final m in _items) if (m.video && shown(m)) m];
  List<TvMedia> get songs => [for (final m in _items) if (m.audio && shown(m)) m];

  /// Photos found by walking the drives (MediaStore photos come from the
  /// phone's Gallery code instead).
  List<TvMedia> get drivePhotos => [for (final m in _items) if (m.image && shown(m)) m];

  /// Newest first.
  List<TvMedia> get recentVideos => videos..sort((a, b) => b.modified.compareTo(a.modified));

  /// Half-watched videos, last opened first.
  List<TvMedia> get inProgress {
    final list = [for (final m in videos) if (PlaybackPositionStore.positionOf(m.id) != null) m];
    DateTime at(TvMedia m) => WatchHistory.lastOpened(m.id) ?? DateTime.fromMillisecondsSinceEpoch(m.modified);
    list.sort((a, b) => at(b).compareTo(at(a)));
    return list;
  }

  /// Starts the first scan (once).
  void ensureLoaded() {
    if (!_loadedOnce && _running == null) unawaited(refresh());
  }

  /// A drive was plugged in or out (the TV Home forwards TvStorage's
  /// events: the native side has one event sink, so only one Dart listener
  /// may hold it). Scans now and once more a little later, for drives that
  /// are slow to become readable.
  void onStorageChanged() {
    _rescan?.cancel();
    unawaited(refresh());
    _rescan = Timer(const Duration(seconds: 8), () => unawaited(refresh()));
  }

  /// Re-reads everything. Concurrent calls collapse into one extra pass.
  Future<void> refresh() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    _running = _scan().whenComplete(() {
      _running = null;
      if (_again) {
        _again = false;
        unawaited(refresh());
      }
    });
    return _running!;
  }

  Future<void> _scan() async {
    _loading = true;
    notifyListeners();
    try {
      final raw = await _m.invokeMapMethod<String, Object?>('library');
      final roots = (raw?['roots'] as List?) ?? const [];
      final items = (raw?['items'] as List?) ?? const [];
      _roots = [
        for (final r in roots.whereType<Map>())
          TvRoot(r['path'] as String? ?? '', r['label'] as String? ?? '', r['removable'] as bool? ?? false),
      ];
      _items = [
        for (final m in items.whereType<Map>()) TvMedia.fromMap(m),
      ].where((m) => m.uri.isNotEmpty).toList(growable: false);
    } catch (e) {
      debugPrint('[tv] library scan failed: $e');
    } finally {
      _loading = false;
      _loadedOnce = true;
      _series = null;
      notifyListeners();
    }
  }

  /// Folders on [root] (null = files whose drive is unknown) holding shown
  /// media of any kind, by name.
  List<TvMediaFolder> foldersOn(String? root, {bool videosOnly = false}) {
    final byDir = <String, List<TvMedia>>{};
    for (final m in _items) {
      if (m.root != root || !shown(m) || (videosOnly && !m.video)) continue;
      byDir.putIfAbsent(m.dirPath, () => []).add(m);
    }
    return _folders(byDir);
  }

  /// Every video folder, hidden and locked ones too (Settings pickers).
  List<TvMediaFolder> get allVideoFolders {
    final byDir = <String, List<TvMedia>>{};
    for (final m in _items) {
      if (m.video) byDir.putIfAbsent(m.dirPath, () => []).add(m);
    }
    return _folders(byDir);
  }

  static List<TvMediaFolder> _folders(Map<String, List<TvMedia>> byDir) => [
        for (final e in byDir.entries)
          TvMediaFolder(e.key, e.value.first.dir.isEmpty ? '—' : e.value.first.dir,
              e.value..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()))),
      ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  int videoCountOn(String? root) => videos.where((m) => m.root == root).length;

  /// Videos on all connected pendrives.
  int get driveVideoCount => videos.where((m) => drives.any((d) => d.path == m.root)).length;

  /// Shows grouped from every video (USB included), reusing the phone's
  /// [EpisodeParser]. Same rules as SeriesRepository: two+ episodes, one
  /// file per episode.
  List<TvSeries> get series => _series ??= _buildSeries();

  List<TvSeries> _buildSeries() {
    final groups = <String, List<(EpisodeInfo, TvMedia)>>{};
    final names = <String, String>{};
    for (final m in videos) {
      if (m.title.isEmpty) continue;
      final info = EpisodeParser.parse(m.title, folder: _showFolder(m.dirPath));
      if (info == null) continue;
      groups.putIfAbsent(info.key, () => []).add((info, m));
      names.putIfAbsent(info.key, () => info.series);
    }
    final out = <TvSeries>[];
    groups.forEach((key, eps) {
      eps.sort((a, b) => a.$1.order.compareTo(b.$1.order));
      final seen = <int>{};
      final unique = [for (final e in eps) if (seen.add(e.$1.order)) e.$2];
      if (unique.length >= 2) out.add(TvSeries(names[key]!, unique));
    });
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  /// The show [m] is an episode of, if any.
  TvSeries? seriesOf(TvMedia m) {
    for (final s in series) {
      if (s.episodes.any((e) => e.id == m.id)) return s;
    }
    return null;
  }

  static String? _showFolder(String dirPath) {
    final parts = dirPath.split('/').where((p) => p.trim().isNotEmpty).toList();
    if (parts.isEmpty) return null;
    final last = parts.last;
    // A season folder ("Season 2") says nothing about the name; go one up.
    if (RegExp(r'^(season|s)\s*\d+$', caseSensitive: false).hasMatch(last) && parts.length > 1) {
      return parts[parts.length - 2];
    }
    return last;
  }

  // ------------------------------------------------------------ thumbnails

  static final LinkedHashMap<String, Uint8List> _thumbs = LinkedHashMap();
  static final Map<String, Future<Uint8List?>> _pending = {};
  static const int _maxThumbs = 200;

  /// Drops the cached previews (Settings → clear thumbnail cache).
  static void clearThumbs() => _thumbs.clear();

  /// Cached JPEG preview for [m]; null when there isn't one. Gallery videos
  /// use the same photo_manager thumbnail as the phone's Videos screen; USB
  /// files (and anything that fails there) come from the native side.
  static Future<Uint8List?> thumb(TvMedia m, {int width = 480, int height = 270}) {
    final key = '${m.id}@$width';
    final hit = _thumbs.remove(key);
    if (hit != null) {
      _thumbs[key] = hit;
      return Future.value(hit);
    }
    return _pending[key] ??= () async {
      Uint8List? b;
      if (m.video && !m.id.startsWith(usbAssetPrefix) && int.tryParse(m.id) != null) {
        try {
          b = await videoAssetFor(id: m.id, title: m.title)
              .thumbnailDataWithSize(ThumbnailSize(width, height), quality: 80);
        } catch (_) {}
      }
      if (b == null || b.isEmpty) {
        try {
          b = await _m.invokeMethod<Uint8List>('thumb', {
            'uri': m.uri,
            'path': m.path,
            'audio': m.audio,
            'width': width,
            'height': height,
          });
        } catch (e) {
          debugPrint('[tv] thumb failed for ${m.path}: $e');
        }
      }
      if (b != null && b.isNotEmpty) {
        _thumbs[key] = b;
        if (_thumbs.length > _maxThumbs) _thumbs.remove(_thumbs.keys.first);
        return b;
      }
      return null;
    }()
        .whenComplete(() => _pending.remove(key));
  }
}

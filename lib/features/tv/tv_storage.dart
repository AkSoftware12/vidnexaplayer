import 'dart:async';

import 'package:flutter/services.dart';

class TvVolume {
  const TvVolume({required this.volume, required this.name, required this.removable, required this.count});
  final String volume;
  final String name;
  final bool removable;
  final int count;

  static TvVolume fromMap(Map m) => TvVolume(
        volume: m['volume'] as String? ?? '',
        name: m['name'] as String? ?? '',
        removable: m['removable'] as bool? ?? false,
        count: (m['count'] as num?)?.toInt() ?? 0,
      );
}

class TvFolder {
  const TvFolder(this.bucket, this.name, this.count);
  final String bucket;
  final String name;
  final int count;
}

class TvVideo {
  const TvVideo(this.id, this.title, this.uri, this.duration);
  final String id;
  final String title;

  /// content:// uri; media_kit plays it directly.
  final String uri;
  final Duration duration;
}

/// TV storage + USB drives through MediaStore, and pendrive in/out events.
class TvStorage {
  TvStorage._();
  static final TvStorage instance = TvStorage._();

  static const _m = MethodChannel('com.vidnexa.videoplayer/tv');
  static const _e = EventChannel('com.vidnexa.videoplayer/tv/storage');

  Future<List<TvVolume>> volumes() async {
    try {
      final l = await _m.invokeListMethod<Map>('volumes') ?? const [];
      return l.map(TvVolume.fromMap).where((v) => v.volume.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<TvFolder>> folders(String volume) async {
    try {
      final l = await _m.invokeListMethod<Map>('folders', {'volume': volume}) ?? const [];
      return [for (final m in l) TvFolder(m['bucket'] as String, m['name'] as String? ?? '—', (m['count'] as num).toInt())];
    } catch (_) {
      return const [];
    }
  }

  Future<List<TvVideo>> videos(String volume, {String? bucket}) async {
    try {
      final l = await _m.invokeListMethod<Map>('videos', {'volume': volume, 'bucket': bucket}) ?? const [];
      return [
        for (final m in l)
          TvVideo(m['id'] as String, m['title'] as String? ?? '', m['uri'] as String,
              Duration(milliseconds: (m['durationMs'] as num?)?.toInt() ?? 0)),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// A drive was plugged in: the newest removable volume with its count.
  /// Null when one was removed (or nothing removable is there).
  Stream<TvVolume?> changes() => _e.receiveBroadcastStream().asyncMap((e) async {
        final ev = (e as Map)['event'];
        if (ev != 'mounted') return null;
        // Give MediaStore a moment to scan the new drive.
        await Future<void>.delayed(const Duration(seconds: 3));
        final vs = (await volumes()).where((v) => v.removable).toList();
        return vs.isEmpty ? null : vs.last;
      });
}

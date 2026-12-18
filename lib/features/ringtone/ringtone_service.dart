import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which default sound a cut is meant for; also sets the preset length.
enum RingtoneKind { ringtone, notification, alarm }

extension RingtoneKindX on RingtoneKind {
  Duration get presetLength => switch (this) {
        RingtoneKind.ringtone => const Duration(seconds: 30),
        RingtoneKind.notification => const Duration(seconds: 5),
        RingtoneKind.alarm => const Duration(seconds: 60),
      };

  String get channelName => name;
}

class Waveform {
  const Waveform(this.duration, this.peaks);
  final Duration duration;
  final Float64List peaks;
}

class SavedRingtone {
  const SavedRingtone({
    required this.name,
    required this.uri,
    required this.path,
    required this.length,
    required this.bytes,
    required this.savedAt,
  });

  final String name;

  /// content:// uri in MediaStore — what the system default is set to.
  final String uri;

  /// Absolute file path (for preview and Share).
  final String path;
  final Duration length;
  final int bytes;
  final DateTime savedAt;

  Map<String, dynamic> toJson() => {
        'n': name,
        'u': uri,
        'p': path,
        'ms': length.inMilliseconds,
        'b': bytes,
        't': savedAt.millisecondsSinceEpoch,
      };

  static SavedRingtone fromJson(Map<String, dynamic> j) => SavedRingtone(
        name: j['n'] as String? ?? '',
        uri: j['u'] as String? ?? '',
        path: j['p'] as String? ?? '',
        length: Duration(milliseconds: j['ms'] as int? ?? 0),
        bytes: j['b'] as int? ?? 0,
        savedAt: DateTime.fromMillisecondsSinceEpoch(j['t'] as int? ?? 0),
      );
}

/// Dart side of `RingtonePlugin.kt`, plus the "My ringtones" list.
class RingtoneService {
  RingtoneService._();
  static final RingtoneService instance = RingtoneService._();

  static const MethodChannel _ch = MethodChannel('com.vidnexa.videoplayer/ringtone');
  static const String _listKey = 'ringtones_saved_v1';

  final ValueNotifier<List<SavedRingtone>> saved = ValueNotifier(const []);
  bool _loaded = false;

  Future<Waveform> waveform(String path, {int buckets = 600}) async {
    final map = await _ch.invokeMapMethod<String, dynamic>('waveform', {
      'path': path,
      'buckets': buckets,
    });
    final peaks = map?['peaks'];
    return Waveform(
      Duration(milliseconds: (map?['durationMs'] as num?)?.toInt() ?? 0),
      peaks is Float64List
          ? peaks
          : Float64List.fromList(((peaks as List?) ?? const []).map((e) => (e as num).toDouble()).toList()),
    );
  }

  Future<String> cut({
    required String path,
    required String out,
    required Duration start,
    required Duration end,
    Duration fadeIn = Duration.zero,
    Duration fadeOut = Duration.zero,
    double gainDb = 0,
  }) async {
    final r = await _ch.invokeMethod<String>('cut', {
      'path': path,
      'out': out,
      'startMs': start.inMilliseconds,
      'endMs': end.inMilliseconds,
      'fadeInMs': fadeIn.inMilliseconds,
      'fadeOutMs': fadeOut.inMilliseconds,
      'gainDb': gainDb,
    });
    return r ?? out;
  }

  Future<SavedRingtone> save(String tempPath, String name, Duration length, int bytes) async {
    final map = await _ch.invokeMapMethod<String, dynamic>('save', {'path': tempPath, 'name': name});
    final item = SavedRingtone(
      name: map?['name'] as String? ?? name,
      uri: map?['uri'] as String? ?? '',
      path: map?['path'] as String? ?? tempPath,
      length: length,
      bytes: bytes,
      savedAt: DateTime.now(),
    );
    await load();
    saved.value = [item, ...saved.value];
    await _persist();
    return item;
  }

  Future<bool> canWriteSettings() async =>
      await _ch.invokeMethod<bool>('canWriteSettings') ?? false;

  /// Opens the system "Modify system settings" screen. Throws when the
  /// device has no such screen (common on Android TV), so callers show
  /// their failure message instead of waiting for a return that never comes.
  Future<void> requestWriteSettings() async {
    final opened = await _ch.invokeMethod<bool>('requestWriteSettings');
    if (opened == false) {
      throw PlatformException(code: 'no_settings_screen');
    }
  }

  /// False when "Modify system settings" is not granted.
  Future<bool> setAs(SavedRingtone r, RingtoneKind kind) async =>
      await _ch.invokeMethod<bool>('setAs', {'uri': r.uri, 'kind': kind.channelName}) ?? false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_listKey);
      if (raw == null) return;
      final list = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
      final all = list.map(SavedRingtone.fromJson).toList();
      // Drop the ones deleted outside the app.
      final kept = <SavedRingtone>[];
      for (final r in all) {
        try {
          if (await _ch.invokeMethod<bool>('exists', {'uri': r.uri}) ?? false) kept.add(r);
        } catch (_) {
          kept.add(r);
        }
      }
      saved.value = kept;
      if (kept.length != all.length) await _persist();
    } catch (_) {}
  }

  Future<void> forget(SavedRingtone r) async {
    saved.value = saved.value.where((x) => x.uri != r.uri).toList();
    await _persist();
  }

  Future<void> _persist() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_listKey, jsonEncode(saved.value.map((e) => e.toJson()).toList()));
    } catch (_) {}
  }
}

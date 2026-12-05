import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the sound is going now.
class AudioRoute {
  const AudioRoute({required this.kind, required this.productName});

  /// bluetooth / ble / wired / usb / speaker
  final String kind;
  final String productName;

  bool get isSpeaker => kind == 'speaker';

  /// Remembered per kind + product name (no Bluetooth permission needed).
  String get key => isSpeaker ? 'speaker' : '$kind:${productName.trim().toLowerCase()}';

  static AudioRoute fromMap(Object? m) {
    if (m is! Map) return speaker;
    return AudioRoute(kind: (m['kind'] as String?) ?? 'speaker', productName: (m['name'] as String?) ?? '');
  }

  static const speaker = AudioRoute(kind: 'speaker', productName: '');
}

class RememberedDevice {
  const RememberedDevice({required this.name, required this.delayMs});
  final String name;
  final int delayMs;

  Map<String, Object> toJson() => {'n': name, 'd': delayMs};
  static RememberedDevice fromJson(Map j) =>
      RememberedDevice(name: (j['n'] as String?) ?? '', delayMs: (j['d'] as num?)?.toInt() ?? 0);
}

/// Names that say nothing ("", the model, "Bluetooth") get "Bluetooth
/// device N" instead, numbered by how many such devices are already known.
String displayNameFor(AudioRoute r, Map<String, RememberedDevice> known) {
  final n = r.productName.trim();
  final generic = n.isEmpty || n.toLowerCase() == 'bluetooth' || n.toLowerCase() == r.kind;
  if (!generic) return n;
  final existing = known[r.key];
  if (existing != null) return existing.name;
  final count = known.keys.where((k) => k.startsWith('${r.kind}:')).length;
  return r.kind == 'wired' ? 'Wired headphones' : 'Bluetooth device ${count + 1}';
}

/// Delay to apply for [r]: its remembered value, else 0 (also for the
/// speaker unless the user set one).
int delayFor(AudioRoute r, Map<String, RememberedDevice> known) => known[r.key]?.delayMs ?? 0;

/// Per-earphone audio delay: remembers the Audio sync value for each
/// output device and applies it when that device connects.
class BtDelayService {
  BtDelayService._();
  static final BtDelayService instance = BtDelayService._();

  static const _kStore = 'bt_audio_delay_v1';
  static const _kOn = 'bt_audio_delay_on';
  static const _events = EventChannel('com.vidnexa.videoplayer/audio_route');

  final ValueNotifier<bool> enabled = ValueNotifier(true);
  final ValueNotifier<Map<String, RememberedDevice>> devices = ValueNotifier(const {});
  final ValueNotifier<AudioRoute> route = ValueNotifier(AudioRoute.speaker);

  StreamSubscription<dynamic>? _sub;
  Future<void>? _loading;

  Future<void> load() => _loading ??= () async {
        try {
          final p = await SharedPreferences.getInstance();
          enabled.value = p.getBool(_kOn) ?? true;
          final raw = p.getString(_kStore);
          final m = raw == null ? const {} : jsonDecode(raw) as Map;
          devices.value = {
            for (final e in m.entries)
              if (e.value is Map) e.key as String: RememberedDevice.fromJson(e.value as Map),
          };
        } catch (e) {
          debugPrint('BtDelay load failed: $e');
        }
        _sub ??= _events.receiveBroadcastStream().listen(
              (e) => route.value = AudioRoute.fromMap(e),
              onError: (_) {},
            );
      }();

  Future<void> setEnabled(bool on) async {
    enabled.value = on;
    try {
      (await SharedPreferences.getInstance()).setBool(_kOn, on);
    } catch (_) {}
  }

  /// The user set Audio sync while [r] was connected: remember it.
  Future<void> remember(AudioRoute r, int ms) async {
    if (!enabled.value) return;
    final name = displayNameFor(r, devices.value);
    await _save({...devices.value, r.key: RememberedDevice(name: name, delayMs: ms)});
  }

  Future<void> rename(String key, String name) async {
    final d = devices.value[key];
    if (d == null || name.trim().isEmpty) return;
    await _save({...devices.value, key: RememberedDevice(name: name.trim(), delayMs: d.delayMs)});
  }

  Future<void> reset(String key) async {
    final d = devices.value[key];
    if (d == null) return;
    await _save({...devices.value, key: RememberedDevice(name: d.name, delayMs: 0)});
  }

  Future<void> forget(String key) async => _save(Map.of(devices.value)..remove(key));

  Future<void> _save(Map<String, RememberedDevice> m) async {
    devices.value = m;
    try {
      (await SharedPreferences.getInstance())
          .setString(_kStore, jsonEncode({for (final e in m.entries) e.key: e.value.toJson()}));
    } catch (_) {}
  }
}

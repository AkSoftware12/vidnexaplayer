import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AirGesture { wave, doubleWave, hold, flip }

enum AirAction { playPause, next, previous, back10, forward10, pause, none }

class AirGestureSettings {
  const AirGestureSettings({
    this.enabled = false,
    this.wave = AirAction.playPause,
    this.doubleWave = AirAction.next,
    this.hold = AirAction.back10,
    this.flip = AirAction.pause,
    this.resumeOnFlipBack = true,
    this.haptics = true,
  });

  final bool enabled;
  final AirAction wave;
  final AirAction doubleWave;
  final AirAction hold;
  final AirAction flip;
  final bool resumeOnFlipBack;
  final bool haptics;

  AirAction actionFor(AirGesture g) => switch (g) {
        AirGesture.wave => wave,
        AirGesture.doubleWave => doubleWave,
        AirGesture.hold => hold,
        AirGesture.flip => flip,
      };

  AirGestureSettings copyWith({
    bool? enabled,
    AirAction? wave,
    AirAction? doubleWave,
    AirAction? hold,
    AirAction? flip,
    bool? resumeOnFlipBack,
    bool? haptics,
  }) =>
      AirGestureSettings(
        enabled: enabled ?? this.enabled,
        wave: wave ?? this.wave,
        doubleWave: doubleWave ?? this.doubleWave,
        hold: hold ?? this.hold,
        flip: flip ?? this.flip,
        resumeOnFlipBack: resumeOnFlipBack ?? this.resumeOnFlipBack,
        haptics: haptics ?? this.haptics,
      );

  AirGestureSettings withAction(AirGesture g, AirAction a) => switch (g) {
        AirGesture.wave => copyWith(wave: a),
        AirGesture.doubleWave => copyWith(doubleWave: a),
        AirGesture.hold => copyWith(hold: a),
        AirGesture.flip => copyWith(flip: a),
      };

  Map<String, dynamic> toJson() => {
        'e': enabled,
        'w': wave.name,
        'd': doubleWave.name,
        'h': hold.name,
        'f': flip.name,
        'r': resumeOnFlipBack,
        'v': haptics,
      };

  static AirAction _a(Object? v, AirAction fallback) =>
      AirAction.values.firstWhere((a) => a.name == v, orElse: () => fallback);

  static AirGestureSettings fromJson(Map<String, dynamic> j) {
    const d = AirGestureSettings();
    return AirGestureSettings(
      enabled: j['e'] as bool? ?? d.enabled,
      wave: _a(j['w'], d.wave),
      doubleWave: _a(j['d'], d.doubleWave),
      hold: _a(j['h'], d.hold),
      flip: _a(j['f'], d.flip),
      resumeOnFlipBack: j['r'] as bool? ?? d.resumeOnFlipBack,
      haptics: j['v'] as bool? ?? d.haptics,
    );
  }
}

/// What a screen does for each action. Only the open player screen is
/// attached, so a gesture never reaches a screen that is not on top.
class AirGestureHandler {
  const AirGestureHandler({required this.onAction, required this.onResume});
  final Future<void> Function(AirAction action) onAction;

  /// Phone turned face up again after a flip-pause.
  final Future<void> Function() onResume;
}

class AirFeedback {
  const AirFeedback(this.gesture, this.action, this.at);
  final AirGesture gesture;
  final AirAction action;
  final DateTime at;
}

class AirCaps {
  const AirCaps({required this.proximity, required this.accelerometer});
  final bool proximity;
  final bool accelerometer;
}

/// Air Gesture: control the player by waving over the earpiece or laying the
/// phone face down. Off by default. Sensors run only while it is on, a
/// player screen is attached and the app is in the foreground.
///
/// Pocket / bag safety: a cover longer than [_coveredFor] is "in a pocket"
/// and fires nothing (not even on release), and a cover that is already
/// there when listening starts is ignored.
class AirGestureService with WidgetsBindingObserver {
  AirGestureService._() {
    WidgetsBinding.instance.addObserver(this);
  }
  static final AirGestureService instance = AirGestureService._();

  static const MethodChannel _methods = MethodChannel('com.vidnexa.videoplayer/air_gesture');
  static const EventChannel _events = EventChannel('com.vidnexa.videoplayer/air_gesture/events');
  static const String _prefsKey = 'air_gesture_settings_v1';

  static const Duration _waveMax = Duration(milliseconds: 1000);
  static const Duration _doubleGap = Duration(milliseconds: 700);
  static const Duration _holdMin = Duration(milliseconds: 1800);
  static const Duration _coveredFor = Duration(milliseconds: 5000);

  final ValueNotifier<AirGestureSettings> settings = ValueNotifier(const AirGestureSettings());
  final ValueNotifier<AirFeedback?> feedback = ValueNotifier(null);

  /// True while the sensors are being listened to.
  final ValueNotifier<bool> active = ValueNotifier(false);

  bool _loaded = false;
  AirCaps? _caps;
  final List<AirGestureHandler> _handlers = [];
  StreamSubscription<dynamic>? _sub;
  bool _foreground = true;

  bool _seenFar = false;
  DateTime? _nearSince;
  Timer? _waveTimer;
  bool _faceDown = false;
  bool _pausedByFlip = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_prefsKey);
      if (raw != null) settings.value = AirGestureSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {}
    _sync();
  }

  Future<void> update(AirGestureSettings s) async {
    settings.value = s;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_prefsKey, jsonEncode(s.toJson()));
    } catch (_) {}
    _sync();
  }

  Future<AirCaps> capabilities() async {
    final c = _caps;
    if (c != null) return c;
    try {
      final m = await _methods.invokeMapMethod<String, dynamic>('capabilities');
      return _caps = AirCaps(
        proximity: m?['proximity'] == true,
        accelerometer: m?['accelerometer'] == true,
      );
    } catch (_) {
      return _caps = const AirCaps(proximity: false, accelerometer: false);
    }
  }

  /// The top-most attached handler gets the gestures. Returns a detach.
  VoidCallback attach(AirGestureHandler h) {
    _handlers.add(h);
    load();
    _sync();
    return () {
      _handlers.remove(h);
      _sync();
    };
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  void _sync() {
    final want = settings.value.enabled && _handlers.isNotEmpty && _foreground;
    if (want && _sub == null) {
      _seenFar = false;
      _nearSince = null;
      _faceDown = false;
      _sub = _events.receiveBroadcastStream().listen(_onEvent, onError: (Object e) {
        debugPrint('air gesture sensor error: $e');
      });
      active.value = true;
    } else if (!want && _sub != null) {
      _sub?.cancel();
      _sub = null;
      _waveTimer?.cancel();
      _waveTimer = null;
      active.value = false;
    }
  }

  void _onEvent(dynamic e) {
    if (e is! Map) return;
    final now = DateTime.now();
    switch (e['type']) {
      case 'proximity':
        final near = e['near'] == true;
        if (!near) {
          final since = _nearSince;
          _nearSince = null;
          final wasFar = _seenFar;
          _seenFar = true;
          if (since == null || !wasFar || _faceDown) return;
          final held = now.difference(since);
          if (held >= _coveredFor) return; // pocket / bag / face on the phone
          if (held >= _holdMin) {
            _waveTimer?.cancel();
            _waveTimer = null;
            _fire(AirGesture.hold);
          } else if (held <= _waveMax) {
            if (_waveTimer != null) {
              _waveTimer!.cancel();
              _waveTimer = null;
              _fire(AirGesture.doubleWave);
            } else {
              _waveTimer = Timer(_doubleGap, () {
                _waveTimer = null;
                _fire(AirGesture.wave);
              });
            }
          }
        } else {
          // Only a far → near change starts a gesture.
          if (_seenFar) _nearSince = now;
        }
      case 'flip':
        final down = e['faceDown'] == true;
        _faceDown = down;
        if (down) {
          _nearSince = null;
          _waveTimer?.cancel();
          _waveTimer = null;
          final a = settings.value.flip;
          if (a != AirAction.none) {
            _pausedByFlip = a == AirAction.pause || a == AirAction.playPause;
            _fire(AirGesture.flip);
          }
        } else if (_pausedByFlip) {
          _pausedByFlip = false;
          _seenFar = false; // the table under it may still read "near"
          if (settings.value.resumeOnFlipBack && _handlers.isNotEmpty) {
            unawaited(_handlers.last.onResume());
            if (settings.value.haptics) HapticFeedback.lightImpact();
          }
        }
    }
  }

  void _fire(AirGesture g) {
    if (_handlers.isEmpty) return;
    final action = settings.value.actionFor(g);
    if (action == AirAction.none) return;
    if (settings.value.haptics) HapticFeedback.mediumImpact();
    feedback.value = AirFeedback(g, action, DateTime.now());
    unawaited(_handlers.last.onAction(action));
  }
}

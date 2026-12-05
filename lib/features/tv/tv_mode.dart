import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android TV / Google TV detection. Everything TV-only checks [isTv];
/// on a phone it is false and nothing changes.
class TvMode {
  TvMode._();

  static const _channel = MethodChannel('com.vidnexa.videoplayer/tv');

  static bool _isTv = false;

  /// True on a TV (UI_MODE_TYPE_TELEVISION or FEATURE_LEANBACK).
  static bool get isTv => _isTv;

  @visibleForTesting
  static set debugIsTv(bool v) => _isTv = v;

  static Future<void>? _init;

  /// Asked once at start-up, before ads are configured.
  static Future<void> init() => _init ??= () async {
        try {
          _isTv = await _channel.invokeMethod<bool>('isTv') ?? false;
        } catch (_) {
          _isTv = false;
        }
      }();
}

/// Phone features that are hidden on a TV: they need a touch screen,
/// sensors, a camera / mic, or make no sense on a television.
enum PhoneFeature {
  airGesture,
  ringtoneCutter,
  statusSaver,
  statusSplitter,
  liveWallpaper,
  kidsScreenPinning,
  recapShare,
  screenshot,
  cleanupDeleteOnUsb,
  sleepDetect,
  pip,
  rotate,
  lock,
  swipeGestures,
}

/// Whether [f] is shown on this device.
bool featureAvailable(PhoneFeature f, {bool? tv}) => !(tv ?? TvMode.isTv);

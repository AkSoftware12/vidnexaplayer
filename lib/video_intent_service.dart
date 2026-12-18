import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'LocalMusic/AUDIOCONTROLLER/global_audio_controller.dart';
import 'VideoPLayer/4kPlayer/4k_player.dart';
import 'ads/fullscreen_ads.dart';
import 'app_globals.dart';
import 'features/kids/kids_mode.dart';
import 'features/home_widgets/home_widget_bridge.dart';

/// Media handed to the app by another app via "Open with", plus the
/// mimeType/display-name the native side resolved for it.
class PendingIntentMedia {
  final String uri;
  final String? mimeType;
  final String? name;

  const PendingIntentMedia({required this.uri, this.mimeType, this.name});

  /// Audio must land in the mini player on Home, not the full-screen video
  /// player — everything else (including an unknown/null mimeType) is
  /// treated as video, matching the old plain-video-only behaviour.
  bool get isAudio => mimeType?.startsWith('audio/') ?? false;

  static PendingIntentMedia? fromChannel(dynamic raw) {
    if (raw == null) return null;
    if (raw is String) {
      // Defensive: an older native build (pre-mimeType) sent a plain string.
      if (raw.trim().isEmpty) return null;
      return PendingIntentMedia(uri: raw.trim());
    }
    if (raw is Map) {
      final uri = (raw['uri'] as String?)?.trim();
      if (uri == null || uri.isEmpty) return null;
      return PendingIntentMedia(
        uri: uri,
        mimeType: raw['mimeType'] as String?,
        name: raw['name'] as String?,
      );
    }
    return null;
  }
}

/// Bridge to the native "Open with" intent handled by `MainActivity`.
class VideoIntentService {
  VideoIntentService._();

  static const MethodChannel _channel = MethodChannel('open_video_channel');

  static bool _listening = false;

  /// Media the app was launched with, waiting to be opened.
  ///
  /// `main.dart` fetches it at start-up and parks it here; the splash screen
  /// consumes it *after* it has put the home screen on the stack, so backing
  /// out of the player lands on Home rather than on a dead splash route.
  static PendingIntentMedia? _pending;

  /// `true` when media from an external intent is waiting to be shown.
  /// Never while Kids Mode is on: "Open with" must not open the full player.
  static bool get hasPendingVideo => _pending != null && !KidsMode.instance.active.value;

  /// Returns the pending media exactly once.
  static PendingIntentMedia? consumePendingVideo() {
    final media = _pending;
    _pending = null;
    return KidsMode.instance.active.value ? null : media;
  }

  /// Last uri actually opened, so a genuine cold boot can't double-open one
  /// video: the native side now always attempts a proactive "newVideoIntent"
  /// push (see MainActivity.handleIntent) *and* leaves the uri available for
  /// `fetchLaunchUri()`'s poll-based fallback, so both mechanisms can end up
  /// firing for the same uri in a narrow boot-timing race. Every actual
  /// navigation goes through this gate first.
  static String? _lastOpenedUri;

  /// Whether this run opened media from another app ("Open with"). The
  /// launch Premium popup stays away from such a launch.
  static bool get openedExternalMedia => _lastOpenedUri != null;

  /// Returns `true` the first time this uri is claimed, `false` on any
  /// repeat — call this immediately before actually navigating to the
  /// player, from every code path that can deliver a launch uri.
  static bool claimForOpening(String uri) {
    if (uri == _lastOpenedUri) return false;
    _lastOpenedUri = uri;
    return true;
  }

  /// `true` once `SplashScreen` has pushed Home onto the navigator stack.
  ///
  /// Before that, `SplashScreen`'s own `pushReplacement(Home)` — which fires
  /// a few seconds later regardless of anything else — replaces whatever is
  /// CURRENTLY ON TOP of the navigator, not specifically the splash route.
  /// If the proactive push below had already put the video player on top by
  /// then, that pushReplacement silently swapped it out for Home a few
  /// seconds into playback. Gating the direct push on this flag routes a
  /// video arriving before boot completes through `_pending` instead, so it
  /// rides splash's own already-correctly-sequenced flow.
  static bool _bootComplete = false;

  /// Call once, right after Home is pushed (see `SplashScreen.checkLoginStatus`).
  static void markBootComplete() {
    _bootComplete = true;
    // Home-screen widgets: start feeding them, and open what a widget tap
    // asked for now that Home is on the stack.
    HomeWidgetBridge.instance.onBootComplete();
  }

  /// Asks the native side for the launch uri (`content://…` or `file://…`) and
  /// stores it. Returns `true` when there is something to open.
  ///
  /// The native side returns the raw uri (plus mimeType/name) — media_kit can
  /// open content uris directly, so nothing is copied into the cache directory.
  static Future<bool> fetchLaunchUri() => _launchFetch ??= _fetchLaunchUri();

  static Future<bool>? _launchFetch;

  /// Waits for [fetchLaunchUri] to answer, so the splash knows whether this
  /// launch came from "Open with" before it decides on an App Open ad. The
  /// fetch is started from `MyApp.initState` and not awaited there.
  static Future<void> launchUriSettled() async {
    final fetch = _launchFetch;
    if (fetch == null) return;
    try {
      await fetch.timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  static Future<bool> _fetchLaunchUri() async {
    try {
      final raw = await _channel.invokeMethod('getVideoPath');
      debugPrint('VidnexaIntent: fetchLaunchUri got raw=$raw');
      final media = PendingIntentMedia.fromChannel(raw);
      if (media == null) return false;
      _pending = media;
      return true;
    } on MissingPluginException {
      // Channel not registered (e.g. a platform without our MainActivity).
      debugPrint('VidnexaIntent: fetchLaunchUri MissingPluginException');
      return false;
    } catch (e) {
      debugPrint('VideoIntentService.fetchLaunchUri failed: $e');
      return false;
    }
  }

  /// Starts listening for "Open with" intents that arrive while the app is
  /// already running.
  ///
  /// `fetchLaunchUri()` only covers a cold start — Dart asks for the launch
  /// uri exactly once, from `MyApp.initState`. If the app is already alive
  /// (backgrounded, or sitting on some other screen) and the user opens
  /// another video from the file manager, Android hands the new intent to
  /// `MainActivity.onNewIntent` instead of starting a fresh process, and
  /// nothing polled for it again — the tap silently did nothing. The native
  /// side now proactively calls "newVideoIntent" on this same channel for
  /// exactly that case, and we push the player directly here.
  static void startListening() {
    if (_listening) return;
    _listening = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method != 'newVideoIntent') return;

      final media = PendingIntentMedia.fromChannel(call.arguments);
      if (media == null) return;

      // The app is coming to the front to play this file, not because the
      // user returned to it: no App Open on top of the video.
      AppOpenManager.instance.suppressForExternalOpen();

      if (!_bootComplete) {
        // Home isn't up yet — defer to `_pending` so this rides the same
        // sequenced path as `fetchLaunchUri()` instead of racing ahead of
        // it and getting wiped out by splash's own delayed pushReplacement.
        _pending = media;
        return;
      }

      if (!claimForOpening(media.uri)) return;
      if (KidsMode.instance.active.value) return; // child can't open other files

      final navigator = navigatorKey.currentState;
      if (navigator == null) return;

      if (media.isAudio) {
        await GlobalAudioController().playExternalUri(
          media.uri,
          title: media.name,
        );
        // Reveal Home (with the mini player) instead of stacking on top of
        // whatever screen the user happened to be on.
        navigator.popUntil((route) => route.isFirst);
        return;
      }

      unawaited(
        navigator.push(
          MaterialPageRoute(
            settings: const RouteSettings(name: 'VideoPlayerScreen'),
            builder: (_) => FullScreenVideoPlayerFixed(
              videos: const [],
              initialIndex: 0,
              // media_kit opens content:// and file:// uris directly.
              initialUrl: media.uri,
              openedFromOtherApp: true,
            ),
          ),
        ),
      );
    });
  }
}

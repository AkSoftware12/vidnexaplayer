import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;

import '../LocalMusic/AudioServiceInit/audio_service_init.dart';
import '../VideoPLayer/live_video_players.dart';

/// Answers MainActivity's question, asked when the app is closed (swiped from
/// Recents or exited): may the Flutter engine be released?
///
/// audio_service keeps the engine and isolate alive after the Activity is gone
/// so music can keep playing. Without music that only means the next open
/// lands straight on the old Home screen — no splash, no App Open, `main()`
/// never runs again. So the engine is let go unless a music session exists;
/// with one (playing, or paused with its notification up) it stays, or the
/// notification's controls would be talking to a dead isolate.
class EngineRelease {
  EngineRelease._();

  static const _channel = MethodChannel('vidnexa/engine');

  static AppLifecycleListener? _lifecycle;

  static void register() {
    // When the engine detaches from its view (Activity destroyed), no video
    // should still be producing frames into its texture: pause them all now
    // so their ImageReaders go quiet before anything else is torn down.
    _lifecycle ??= AppLifecycleListener(onDetach: LiveVideoPlayers.pauseAll);

    _channel.setMethodCallHandler((call) async {
      if (call.method != 'canReleaseEngine') return null;
      // A video closed just before the app was: its player is only waiting
      // out disposePlayerSafely's grace period. Wait for it rather than
      // keeping the whole engine (which made the next open skip the splash).
      if (LiveVideoPlayers.onlyReleasing) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
      }
      // A live video texture would keep feeding frames into the released
      // engine and crash with "FlutterJNI is not attached to native". Keep
      // the engine (silenced) instead; it is released on a later close.
      if (LiveVideoPlayers.alive.isNotEmpty) {
        LiveVideoPlayers.pauseAll();
        return false;
      }
      if (!AudioServiceInit.isReady) return true;
      final state = AudioServiceInit.handler.playbackState.value;
      return !state.playing && state.processingState == AudioProcessingState.idle;
    });
  }
}

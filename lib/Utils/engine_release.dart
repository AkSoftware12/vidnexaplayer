import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';

import '../LocalMusic/AudioServiceInit/audio_service_init.dart';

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

  static void register() {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'canReleaseEngine') return null;
      if (!AudioServiceInit.isReady) return true;
      final state = AudioServiceInit.handler.playbackState.value;
      return !state.playing && state.processingState == AudioProcessingState.idle;
    });
  }
}

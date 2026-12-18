import 'dart:async';

import 'package:media_kit/media_kit.dart';

import 'safe_player_dispose.dart';

/// Every media_kit [Player] that renders video, so the app can tell whether a
/// video texture is still alive.
///
/// Why: a video Player draws through a Flutter SurfaceProducer (an
/// ImageReader). If MainActivity releases the cached engine while one is still
/// alive, mpv keeps pushing frames, `onImage` calls `scheduleFrame` on the
/// detached engine, and the process dies with
/// "FlutterJNI is not attached to native" (Crashlytics d0cacc63).
///
/// Players are pruned by their own disposed flag, so no dispose path needs to
/// unregister: anything that already let its player go simply drops out.
class LiveVideoPlayers {
  LiveVideoPlayers._();

  static final Set<Player> _players = <Player>{};

  /// Players handed to [disposePlayerSafely]: paused, off screen, and gone
  /// within its grace period.
  static final Set<Player> _releasing = <Player>{};

  /// Called by [disposePlayerSafely] when it starts letting [player] go.
  static void markReleasing(Player player) {
    if (_players.contains(player)) _releasing.add(player);
  }

  /// True while every live player is only waiting out its dispose grace
  /// period — none is on screen any more.
  static bool get onlyReleasing {
    final live = alive;
    return live.isNotEmpty && live.every(_releasing.contains);
  }

  /// Call right after creating a video Player.
  static Player track(Player player) {
    _players.add(player);
    return player;
  }

  /// Players that have not been disposed yet.
  static List<Player> get alive {
    _players.removeWhere(isPlayerDisposed);
    _releasing.removeWhere((p) => !_players.contains(p));
    return _players.toList();
  }

  /// Silences every live video, for when the Activity goes away but the
  /// engine has to stay.
  static void pauseAll() {
    for (final p in alive) {
      try {
        unawaited(p.pause().catchError((Object _) {}));
      } catch (_) {}
    }
  }
}

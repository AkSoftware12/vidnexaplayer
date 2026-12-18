import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Localizations;
import 'package:fluttertoast/fluttertoast.dart';
import 'package:just_audio/just_audio.dart';
import '../../app_globals.dart';
import '../../NotifyListeners/LanguageProvider/music_strings.dart';
import 'package:on_audio_query_forked/on_audio_query.dart';
import 'package:path_provider/path_provider.dart';

import '../AudioServiceInit/audio_service_init.dart';
import '../BackgroundAudioHandler/background_audio_handler.dart';
import '../MusicLibrary/music_library_store.dart';
import '../../features/playback/playback_coordinator.dart';
import '../../features/recap/recap_log.dart';

class GlobalAudioController {
  static final GlobalAudioController _instance =
  GlobalAudioController._internal();
  factory GlobalAudioController() => _instance;

  // Streams are bound lazily on first use. Binding them in the constructor
  // reached for `AudioServiceInit.handler` — a `late final` — so merely
  // touching this singleton before AudioService finished initialising threw
  // a LateInitializationError.
  GlobalAudioController._internal();

  bool _bound = false;

  void _ensureBound() {
    if (_bound) return;
    if (!AudioServiceInit.isReady) return;
    _bound = true;
    _bindStreams();
  }

  final OnAudioQuery _audioQuery = OnAudioQuery();

  BackgroundAudioHandler get handler {
    final h = AudioServiceInit.handler;
    _ensureBound();
    return h;
  }

  AudioPlayer get player => handler.player;

  final ValueNotifier<List<SongModel>> currentSongs =
  ValueNotifier<List<SongModel>>([]);
  final ValueNotifier<int> currentIndex = ValueNotifier<int>(0);
  final ValueNotifier<bool> hasPlayedOnce = ValueNotifier(false);

  /// ✅ Remaining timer countdown for badge
  final ValueNotifier<Duration?> sleepRemaining =
  ValueNotifier<Duration?>(null);

  StreamSubscription<int?>? _indexSub;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<List<MediaItem>>? _queueSub;
  StreamSubscription<dynamic>? _customSub;
  StreamSubscription<PlaybackState>? _pbSub;
  StreamSubscription<MediaItem?>? _itemSub;
  StreamSubscription<PositionDiscontinuity>? _advanceSub;

  /// Where the current queue came from ("All songs", "Favourites", …), shown
  /// as "Playing from" on the full player. Empty when the caller didn't say.
  final ValueNotifier<String> queueSource = ValueNotifier<String>('');

  /// When off, playback pauses at the end of each track instead of moving on.
  final ValueNotifier<bool> autoplay = ValueNotifier<bool>(true);

  String? _lastCountedId;

  void _bindStreams() {
    // Play counts feed the Library's "Most played".
    _itemSub = handler.mediaItem.listen((item) {
      // Monthly Recap: a new track while playing is a new session.
      if (item != null && player.playing) _recapMusic(item);
      final id = item?.id;
      if (id == null || id == _lastCountedId) return;
      _lastCountedId = id;
      final songId = int.tryParse(id);
      if (songId != null) {
        unawaited(MusicLibraryStore.instance.recordPlay(songId));
      }
    });

    _advanceSub = player.positionDiscontinuityStream.listen((d) {
      if (d.reason != PositionDiscontinuityReason.autoAdvance) return;
      if (autoplay.value || player.loopMode == LoopMode.one) return;
      unawaited(handler.pause());
    });

    _indexSub = player.currentIndexStream.listen((i) {
      if (i != null) currentIndex.value = i;
    });

    // ✅ MORE RELIABLE index sync (device/notification changes)
    _pbSub = handler.playbackState.listen((ps) {
      final idx = ps.queueIndex;
      if (idx != null) currentIndex.value = idx;
    });

    // ✅ fixed show/hide logic
    _stateSub = player.playerStateStream.listen((state) {
      // Music and video are separate engines with no shared audio focus, so
      // starting music has to pause a video explicitly. Listening on the
      // player's own stream (rather than the UI button) means this also covers
      // playback started from the notification or a headset button.
      if (state.playing) {
        unawaited(PlaybackCoordinator.instance.onMusicPlaying());
      }
      final item = handler.mediaItem.value;
      if (state.playing && item != null && state.processingState != ProcessingState.completed) {
        _recapMusic(item);
      } else {
        RecapLog.music.pause();
      }

      final hasQueue = handler.queue.value.isNotEmpty;

      if (state.processingState == ProcessingState.ready && hasQueue) {
        hasPlayedOnce.value = true;
      }

      if (state.processingState == ProcessingState.idle || !hasQueue) {
        hasPlayedOnce.value = false;
      }
    });

    _queueSub = handler.queue.listen((q) {
      if (q.isEmpty) hasPlayedOnce.value = false;
    });

    /// ✅ listen countdown events from handler
    _customSub = handler.customEvent.listen((event) {
      if (event is Map && event["type"] == "sleep_timer") {
        final ms = (event["remaining_ms"] as int?) ?? 0;
        sleepRemaining.value =
        ms <= 0 ? null : Duration(milliseconds: ms);
      }
    });
  }

  void _recapMusic(MediaItem item) {
    RecapLog.music.play(item.id, title: item.title, artist: item.artist);
  }

  // ---------------- Player controls (device-safe) ----------------
  void play() => handler.play();
  void pause() => handler.pause();
  void next() => handler.skipToNext();
  void previous() => handler.skipToPrevious();

  Future<void> closeMiniPlayer() async {
    await handler.stop();
    hasPlayedOnce.value = false;
  }

  // ---------------- Sleep timer bridge ----------------
  Future<void> setSleepTimer(Duration? d) async {
    if (d == null || d == Duration.zero) {
      await cancelSleepTimer();
      return;
    }
    await handler.customAction('setSleepTimer', {'ms': d.inMilliseconds});
  }

  Future<void> cancelSleepTimer() async {
    await handler.customAction('cancelSleepTimer');
  }

  // ---------------- Artwork cache (file:// for notification) ----------------
  Future<Uri?> _cacheArtworkToFile({required int songId}) async {
    try {
      final Uint8List? bytes = await _audioQuery.queryArtwork(
        songId,
        ArtworkType.AUDIO,
        size: 800,
        quality: 100,
      );
      if (bytes == null || bytes.isEmpty) return null;

      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/art_$songId.jpg');

      // ✅ always overwrite (avoid wrong/stale image)
      await file.writeAsBytes(bytes, flush: true);

      return Uri.file(file.path);
    } catch (_) {
      return null;
    }
  }

  // ---------------- Play a single external "Open with" audio file ----------------
  /// Plays an arbitrary `content://`/`file://` audio uri handed to the app by
  /// another app (file manager, WhatsApp, etc.) via "Open with". Unlike
  /// [playSongs] this has no [SongModel] from the device library to work
  /// with, so it builds a single-item queue directly and clears
  /// [currentSongs] — the full-player artwork carousel falls back to a plain
  /// music-note icon for it instead of crashing on a fake id.
  ///
  /// Returns false when the file can't be played (corrupt, unsupported codec,
  /// revoked content:// permission): just_audio throws a PlatformException
  /// "Source error" for those, which used to go uncaught.
  Future<bool> playExternalUri(String uriString, {String? title}) async {
    final uri = Uri.tryParse(uriString);
    if (uri == null) return false;

    final item = MediaItem(
      id: uriString,
      title: (title == null || title.trim().isEmpty) ? 'Audio' : title.trim(),
      artist: 'Unknown',
    );

    currentSongs.value = [];
    currentIndex.value = 0;

    try {
      await handler.setPlaylist(
        items: [item],
        sources: [AudioSource.uri(uri, tag: item)],
        initialIndex: 0,
        autoplay: true,
      );
    } catch (e) {
      debugPrint('[audio] external uri not playable: $e');
      await _stopAfterLoadFailure();
      _toastUnplayable();
      return false;
    }

    hasPlayedOnce.value = true;
    return true;
  }

  /// Plays a list of files or content uris as one queue, starting at
  /// [index] — the TV's songs, which include files found on USB drives and
  /// so have no library id. Returns false when the queue can't be loaded.
  Future<bool> playUris(
    List<({String uri, String title, String? artist})> tracks,
    int index, {
    String source = '',
  }) async {
    final items = <MediaItem>[];
    final sources = <AudioSource>[];
    for (final t in tracks) {
      final uri = t.uri.startsWith('/') ? Uri.file(t.uri) : Uri.tryParse(t.uri);
      if (uri == null) continue;
      final item = MediaItem(id: t.uri, title: t.title, artist: t.artist ?? 'Unknown');
      items.add(item);
      sources.add(AudioSource.uri(uri, tag: item));
    }
    if (items.isEmpty) return false;

    currentSongs.value = [];
    currentIndex.value = index.clamp(0, items.length - 1);
    queueSource.value = source;

    try {
      await handler.setPlaylist(
        items: items,
        sources: sources,
        initialIndex: currentIndex.value,
        autoplay: true,
      );
    } catch (e) {
      debugPrint('[audio] uri queue not playable: $e');
      await _stopAfterLoadFailure();
      _toastUnplayable();
      return false;
    }
    hasPlayedOnce.value = true;
    return true;
  }

  /// Clears the half-loaded queue after a source fails to load, so the mini
  /// player doesn't keep showing a track that will never play.
  Future<void> _stopAfterLoadFailure() async {
    try {
      await handler.stop();
    } catch (_) {}
  }

  /// "This file can't be played" — a toast, because the callers (Open with,
  /// splash, the file picker) may have no Scaffold on screen yet.
  void _toastUnplayable() {
    try {
      final ctx = navigatorKey.currentContext;
      final lang = ctx == null
          ? 'en'
          : (Localizations.maybeLocaleOf(ctx)?.languageCode ?? 'en');
      Fluttertoast.showToast(msg: MusicStrings.t(lang, 'music_file_unplayable'));
    } catch (e) {
      debugPrint('[audio] unplayable toast failed: $e');
    }
  }

  // ---------------- Play playlist ----------------
  /// How many artworks around the current track are pre-cached.
  ///
  /// The old code did `Future.wait(songs.map(_cacheArtworkToFile))` over the
  /// ENTIRE list — on a 2000-song library that is 2000 concurrent 800px artwork
  /// queries plus 2000 temp files, i.e. a guaranteed ANR / OOM.
  static const int _artworkPrefetchRadius = 3;

  Future<void> playSongs(List<SongModel> songs, int index,
      {String source = ''}) async {
    if (songs.isEmpty) return;
    queueSource.value = source;

    final mediaItems = <MediaItem>[];
    final sources = <AudioSource>[];
    final playable = <SongModel>[];

    for (final song in songs) {
      final raw = song.uri;
      if (raw == null || raw.trim().isEmpty) continue;

      // `Uri.parse(song.uri!)` threw on both null and malformed uris.
      final uri = Uri.tryParse(raw);
      if (uri == null) continue;

      final item = MediaItem(
        id: song.id.toString(),
        title: song.title,
        artist: song.artist ?? 'Unknown',
        album: song.album,
        duration: song.duration == null
            ? null
            : Duration(milliseconds: song.duration!),
      );

      playable.add(song);
      mediaItems.add(item);
      sources.add(AudioSource.uri(uri, tag: item));
    }

    if (mediaItems.isEmpty) return;

    // The requested song may have been filtered out; keep pointing at it.
    final requested = index >= 0 && index < songs.length ? songs[index] : null;
    var startIndex = requested == null
        ? 0
        : playable.indexWhere((s) => s.id == requested.id);
    if (startIndex < 0) startIndex = 0;

    currentSongs.value = playable;
    currentIndex.value = startIndex;

    try {
      await handler.setPlaylist(
        items: mediaItems,
        sources: sources,
        initialIndex: startIndex,
        autoplay: true,
      );
    } catch (e) {
      // A deleted or corrupt library file throws the same "Source error".
      debugPrint('[audio] playlist load failed: $e');
      await _stopAfterLoadFailure();
      _toastUnplayable();
      return;
    }

    hasPlayedOnce.value = true;

    // Fill in artwork for the current track and its neighbours only, and update
    // the media items in place so the notification still shows cover art.
    unawaited(_prefetchArtwork(playable, mediaItems, startIndex));
  }

  /// "Play next" ([next] true) or "Add to queue" from a song's menu.
  ///
  /// With nothing queued yet there is nothing to add to, so [song] just
  /// starts playing.
  Future<void> enqueue(SongModel song, {required bool next}) async {
    final raw = song.uri;
    final uri = raw == null ? null : Uri.tryParse(raw);
    if (uri == null) return;

    final queueLength = handler.queue.value.length;
    if (queueLength == 0 || !hasPlayedOnce.value) {
      await playSongs([song], 0);
      return;
    }

    final item = MediaItem(
      id: song.id.toString(),
      title: song.title,
      artist: song.artist ?? 'Unknown',
      album: song.album,
      duration:
          song.duration == null ? null : Duration(milliseconds: song.duration!),
    );
    final at = next ? currentIndex.value + 1 : queueLength;

    // [currentSongs] mirrors the queue only for library playlists; after an
    // "Open with" file it is empty and must stay that way.
    final aligned = currentSongs.value.length == queueLength;

    await handler.insertTrack(at, item, AudioSource.uri(uri, tag: item));

    if (aligned) {
      final songs = List<SongModel>.from(currentSongs.value)
        ..insert(at.clamp(0, queueLength), song);
      currentSongs.value = songs;
    }
  }

  /// Removes the track at [index] from the queue, keeping [currentSongs]
  /// aligned when it mirrors the queue.
  Future<void> removeFromQueue(int index) async {
    final aligned = currentSongs.value.length == handler.queue.value.length;
    await handler.removeTrack(index);
    if (aligned && index < currentSongs.value.length) {
      currentSongs.value = List<SongModel>.from(currentSongs.value)
        ..removeAt(index);
    }
  }

  /// Drag-to-reorder on the queue screen.
  Future<void> moveInQueue(int from, int to) async {
    final aligned = currentSongs.value.length == handler.queue.value.length;
    await handler.moveTrack(from, to);
    if (aligned) {
      final songs = List<SongModel>.from(currentSongs.value);
      songs.insert(to, songs.removeAt(from));
      currentSongs.value = songs;
    }
  }

  /// Empties "Up next", leaving only the playing track.
  Future<void> clearUpcoming() async {
    final index = player.currentIndex ?? currentIndex.value;
    final aligned = currentSongs.value.length == handler.queue.value.length;
    await handler.keepOnly(index);
    if (aligned && index < currentSongs.value.length) {
      currentSongs.value = [currentSongs.value[index]];
    }
    currentIndex.value = 0;
  }

  Future<void> _prefetchArtwork(
    List<SongModel> songs,
    List<MediaItem> items,
    int centre,
  ) async {
    final from = (centre - _artworkPrefetchRadius).clamp(0, songs.length - 1);
    final to = (centre + _artworkPrefetchRadius).clamp(0, songs.length - 1);

    for (int i = from; i <= to; i++) {
      final art = await _cacheArtworkToFile(songId: songs[i].id);
      if (art == null) continue;

      items[i] = items[i].copyWith(artUri: art);
      try {
        await handler.updateMediaItem(items[i]);
      } catch (_) {
        // Item may no longer be in the queue.
      }
    }
  }

  /// Deletes cached artwork thumbnails from the temp directory.
  /// Nothing used to clean these up, so they accumulated forever.
  Future<void> clearArtworkCache() async {
    try {
      final dir = await getTemporaryDirectory();
      await for (final entity in dir.list()) {
        final name = entity.path.split(Platform.pathSeparator).last;
        if (entity is File && name.startsWith('art_') && name.endsWith('.jpg')) {
          await entity.delete();
        }
      }
    } catch (_) {
      // Best-effort cleanup.
    }
  }

  // ---------------- Seek helpers ----------------
  Future<void> seekBackward({int seconds = 10}) async {
    final current = player.position;
    final newPos = current - Duration(seconds: seconds);
    await handler.seek(newPos < Duration.zero ? Duration.zero : newPos);
  }

  Future<void> seekForward({int seconds = 10}) async {
    final total = player.duration;
    if (total == null) return;
    final current = player.position;
    final newPos = current + Duration(seconds: seconds);
    await handler.seek(newPos > total ? total : newPos);
  }

  /// Detaches this controller's listeners.
  ///
  /// Deliberately does NOT dispose the player: this is an app-wide singleton
  /// sharing the audio handler's player, and disposing it here killed playback
  /// for everyone.
  Future<void> dispose() async {
    await _indexSub?.cancel();
    await _pbSub?.cancel();
    await _stateSub?.cancel();
    await _queueSub?.cancel();
    await _customSub?.cancel();
    await _itemSub?.cancel();
    await _advanceSub?.cancel();
    _bound = false;
  }
}

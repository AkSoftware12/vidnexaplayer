import 'dart:async';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'dart:ui';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../Utils/asset_file.dart';
import 'package:provider/provider.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:videoplayer/Utils/color.dart';
import 'package:volume_controller/volume_controller.dart';

import '../../Home/HomeScreen/home2.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../NotifyListeners/LanguageProvider/video_strings.dart';
import '../../NotifyListeners/PlayPauseSync/play_pause.dart';
import 'package:videoplayer/ads/ads_manager.dart';
import '../../ads/rewarded_unlock.dart';
import '../../ads/rewarded_unlock_prompt.dart';
import '../../Billing/billing_service.dart';
import '../../NotifyListeners/LanguageProvider/equalizer_strings.dart';
import '../../features/equalizer/audio_effects_service.dart';
import '../../features/playback/playback_coordinator.dart';
import '../../features/equalizer/domain/eq_models.dart';
import '../../features/equalizer/presentation/equalizer_sheet.dart';
import '../clean_title.dart';
import '../custom_video_appBar.dart';
import '../Resume/playback_position_store.dart';
import '../safe_player_dispose.dart';
import '../live_video_players.dart';
import 'Extras/audio_export_sheet.dart';
import 'Extras/clip_page.dart';
import 'Extras/media_info_sheet.dart';
import 'Extras/player_prefs.dart';
import 'Extras/video_bookmarks.dart';
import 'Extras/video_extras.dart';
import 'Extras/vx_ui.dart';
import 'FlotingVideo/floting_video.dart';
import 'HDR/hdr.dart';
import 'HDR/hdr_status_badge.dart';
import 'PopupPlayer/Speed/speed.dart';
import 'PopupPlayer/Volume/volume.dart';
import '../../features/cast/cast_controller.dart';
import '../../features/cast/cast_widgets.dart';
import '../../features/air_gesture/air_gesture_service.dart';
import '../../features/air_gesture/air_gesture_ui.dart';
import '../../features/audio_lang/audio_language.dart';
import '../../features/audio_lang/audio_language_sheet.dart';
import '../../features/learning/learning_controller.dart';
import '../../features/learning/learning_panel.dart';
import '../../features/ringtone/ringtone_cutter_page.dart';
import '../../features/recap/recap_log.dart';
import '../../features/recap/recap_stats.dart';
import '../../features/sleep/sleep_watch.dart';
import '../../features/sleep/sleep_ui.dart';
import '../../features/intro/intro_ui.dart';
import '../../features/kids/kids_player_page.dart';
import '../../features/wallpaper/wallpaper_page.dart';
import '../../features/tools/tool_launch.dart';
import '../../features/tools/tool_strings.dart';
import '../../features/series/episode_parser.dart';
import '../../features/series/next_episode_card.dart';
import '../../features/tv/tv_mode.dart';
import '../../features/tv/tv_player_remote.dart';
import '../../features/tv/tv_prefs.dart';
import '../../NotifyListeners/LanguageProvider/feature_strings.dart';
import '../Resume/watch_history.dart';
import '../../features/eye_comfort/eye_comfort.dart';

final globalPlayPause = PlayPauseSync();

enum VideoResizeMode { fit, fill, zoom, stretch }

class FullScreenVideoPlayerFixed extends StatefulWidget {
  /// ✅ Local list (can be empty for URL streaming mode)
  final List<AssetEntity> videos;

  /// ✅ Safe even if videos empty
  final int initialIndex;

  /// ✅ If provided -> plays this network link
  final String? initialUrl;

  final Player? externalPlayer;
  final VideoController? externalController;

  /// Opened through another app's "Open with". No ad while it plays; backing
  /// out into the app is the first moment one may appear.
  final bool openedFromOtherApp;

  /// The list is one series in episode order: when an episode ends, a
  /// 5-second "next episode" card comes up instead of jumping straight on.
  final bool seriesMode;

  /// Kids Mode: the same player with only play/pause, ±seek, volume (kept
  /// under the parent's cap) and full screen; watching time is counted and
  /// playback stops gently when today's time is used up.
  final bool kidsMode;

  /// Opened from the home-screen Continue widget: resume at the saved
  /// position without the "Resume?" dialog.
  final bool resumeWithoutAsking;

  const FullScreenVideoPlayerFixed({
    super.key,
    this.videos = const [],
    this.initialIndex = 0,
    this.initialUrl,
    this.externalPlayer,
    this.externalController,
    this.openedFromOtherApp = false,
    this.seriesMode = false,
    this.kidsMode = false,
    this.resumeWithoutAsking = false,
  });

  @override
  State<FullScreenVideoPlayerFixed> createState() =>
      _FullScreenVideoPlayerSystemVolumeState();
}

class _FullScreenVideoPlayerSystemVolumeState
    extends State<FullScreenVideoPlayerFixed> {
  // Singleton — initialised once in main.dart, never disposed by a screen.

  late int _currentIndex;
  late final Player _player;
  late final VideoController _controller;
  late final VideoExtras _extras;
  VideoResizeMode _resizeMode = VideoResizeMode.fit;

  /// Path of the local file playing, for the Save & Share tools.
  String? _currentFile;

  /// Night mode: a compressor that evens out loud and quiet sound.
  bool _nightMode = false;

  /// While a long press holds playback at 2×, and the speed to go back to.
  bool _holding2x = false;
  double _rateBeforeHold = 1.0;

  void _onExtrasChanged() {
    if (mounted) setState(() {});
  }

  // ✅ true only if WE created the player (so we may dispose it)
  bool _ownsPlayer = false;

  /// Opened from another app: system back first goes through the exit
  /// interstitial, then sets this and pops for real.
  bool _exitAdHandled = false;
  bool _exitAdRunning = false;

  bool get _hasLocalList => widget.videos.isNotEmpty;

  bool get _hasUrl =>
      (widget.initialUrl != null && widget.initialUrl!.trim().isNotEmpty);

  // system volume 0..100
  double _systemVolume = 100.0;
  StreamSubscription<double>? _volumeSubscription;

  bool get isLandscape =>
      MediaQuery.of(context).orientation == Orientation.landscape;

  bool _controlsVisible = true;
  Timer? _hideTimer;

  // Cached at the top of build() (context.watch) so a language change
  // triggers a rebuild; reused from callbacks/dialogs outside build() where
  // `context.watch` cannot be called.
  String _lang = 'en';
  String _t(String key) => VideoStrings.t(_lang, key);

  bool _isLoading = true;
  String _selectedFilter = 'normal';
  Timer? _systemUiTimer;
  bool _isSeeking = false;

  bool _isLocked = false;

  /// While locked, the lock icon fades out after [_lockIconDuration] and a tap
  /// anywhere brings it back — it used to sit in the middle of the video for
  /// the whole time the screen was locked.
  bool _lockIconVisible = true;
  Timer? _lockIconTimer;
  static const Duration _lockIconDuration = Duration(seconds: 3);

  /// True while the video plays on a Chromecast instead of here.
  bool _casting = false;

  bool _audioOnly = false;
  double _playbackRate = 1.0;

  bool _isLandscapeMode = false;

  // seek state
  final bool _isDragging = false;

  double _brightness = 0.5;
  bool _showBrightnessOverlay = false;
  bool _showVolumeOverlay = false;
  Timer? _brightnessTimer;
  Timer? _volumeTimer;

  bool _hdrOn = false;
  bool _showHdrOverlay = false;
  bool _hdrChanging = false;

  /// Second line of the HDR badge, and the timers that hide the badge and end
  /// an ad-bought HDR window.
  String _hdrBadgeSubtitle = '';
  Timer? _hdrBadgeTimer;

  /// Bumped on every filter pick; FilterSweep plays once per change.
  int _filterSweep = 0;

  /// One colour matrix per filter, built once. The video's filter blends
  /// between matrices (TweenAnimationBuilder in build()), which restarts
  /// whenever its target changes identity — so the target must be the same
  /// list object each build, or every rebuild would replay the blend.
  final Map<String, List<double>> _matrixCache = {};
  Timer? _hdrExpiryTimer;

  /// Time left in the HDR window, for the top-left chip — null when HDR has
  /// no limit (premium). A notifier, so the per-second tick rebuilds only the
  /// chip, not this whole screen.
  final ValueNotifier<Duration?> _hdrLeft = ValueNotifier<Duration?>(null);
  Timer? _hdrTicker;

  // Track playback position & duration for the progress bar.
  Duration _currentPosition = Duration.zero;
  Duration _totalDuration = Duration.zero;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<bool>? _playingSub;

  /// Identifies this page to the PlaybackCoordinator, so handing the player to
  /// the floating window does not unregister the window that just took over.
  int? _coordinatorToken;
  StreamSubscription<bool>? _completedSub; // ✅ store to cancel later

  // New features: Learning Mode, Air Gesture, per-video audio language and
  // the next-episode card.
  late final LearningController _learning;
  final GlobalKey _learningKey = GlobalKey();
  bool _learningOn = false;
  VoidCallback? _airDetach;
  StreamSubscription<Tracks>? _tracksSub;

  /// The per-video / preferred audio language was applied for this file.
  bool _audioChoiceApplied = false;

  /// Index the next-episode card will play, while it is up.
  int? _nextEpisodeIndex;

  /// TV: "next episode in N s" before an episode ends (see TvNextUp).
  final TvNextUp _tvNext = TvNextUp();

  // ---------------------------------------------------------------
  // Resume support: remember where the user left each video and offer
  // to continue from there the next time it is opened.
  // ---------------------------------------------------------------

  /// Key of the media currently open — `AssetEntity.id` for a local file,
  /// the link itself for a stream. Null while nothing is open.
  String? _resumeKey;

  /// Last position actually written to disk, used to throttle the writes to
  /// one every few seconds instead of one per position tick.
  Duration _lastPersistedPosition = Duration.zero;

  /// True while the resume dialog is on screen, so the auto-hide timer and a
  /// stray tap can't start playback behind it.
  bool _resumePromptOpen = false;

  static const Duration _resumeSaveInterval = Duration(seconds: 5);

  // =========================================================
  // ✅ MX PLAYER PAN ENGINE + SEEK OVERLAY + BUBBLE + HAPTIC
  // =========================================================
  bool _panActive = false;
  bool _panIsHorizontal = false;
  bool _panIsVertical = false;

  Offset _panStart = Offset.zero;
  double _panStartVolume = 0; // 0.._maxBoost (0..100 system, 100+ boost)
  double _panStartBrightness = 0; // 0..1
  Duration _panStartPos = Duration.zero;

  static const double _axisLockThreshold = 10; // px

  /// How much video time a full-screen-width horizontal swipe covers.
  ///
  /// This is a FIXED rate, deliberately independent of the clip's length. The
  /// old code scaled the jump by total duration
  /// (`duration * relative * 1.2`), so on a 3-hour film a mere 10% swipe moved
  /// ~22 minutes and the gesture became unusable for anything but the roughest
  /// scrubbing. With a fixed rate the feel is identical on a 2-minute clip and
  /// a 3-hour one; the progress bar remains the tool for long jumps.
  static const double _seekSecondsPerScreenWidth = 90; // tune 60..150

  static const double _volSpeed = 120; // tune 80..160
  static const double _briSpeed = 1.2; // tune 0.8..1.6

  bool _verticalDragLeft = false;
  bool _verticalDragRight = false;

  // throttle system volume set
  Timer? _volThrottle;

  // ✅ throttle seek during horizontal pan (avoid stutter)
  Timer? _seekThrottle;
  Duration? _pendingSeekPos;

  // seek overlay + bubble
  bool _showSeekOverlay = false;
  String _seekOverlayText = '';
  Timer? _seekOverlayTimer;

  bool _showSeekBubble = false;
  Timer? _seekBubbleTimer;
  Duration _bubblePos = Duration.zero;

  // haptic edge control (volume 0 / boost-gate / max)
  int _lastHapticEdge = -1; // -1 none, 0 min, 1 boost gate, 2 max
  DateTime _lastHapticAt = DateTime.fromMillisecondsSinceEpoch(0);

  // =========================================================
  // ✅ VOLUME BOOST (player-side gain)
  // =========================================================
  /// Player gain in percent. 100 = normal, up to [_maxBoost].
  ///
  /// This sits ON TOP of the device volume: `VolumeController` still owns the
  /// hardware 0..100, and everything above that is software gain applied by the
  /// player itself. The swipe gesture treats both as ONE continuous scale
  /// (0.._maxBoost) so the meter never restarts from the bottom when the boost
  /// range is entered — it simply keeps filling, in a different colour.
  double _volumeBoost = 100.0;
  static const double _maxBoost = 150.0;

  /// True once `volume-max` was successfully raised on the native player.
  /// While false we simply never go past 100 — no crash, no silent no-op.
  bool _boostReady = false;

  /// Whether the soft-clip limiter is currently in the audio filter chain.
  bool _limiterOn = false;

  bool get _isBoosting => _volumeBoost > 100.5;

  /// Always hands Android a stereo stream.
  ///
  /// By default mpv opens the AudioTrack with the source's own channel layout.
  /// E-AC3 / AC3 tracks are 5.1 or 7.1, and many phones accept a multichannel
  /// AudioTrack and then play it as silence — the decoder is in the bundled
  /// libmpv, the picture plays, and there is no sound. Downmixing to stereo
  /// inside mpv avoids that; phone speakers and headphones are stereo anyway,
  /// and mpv's downmix keeps the centre (dialogue) channel.
  ///
  /// The equalizer's mpv backend writes the same value, so binding it later
  /// does not undo this.
  Future<void> _configureAudioOutput() async {
    final p = _player.platform;
    if (p is! NativePlayer) return;
    try {
      await p.setProperty('audio-channels', 'stereo');
    } catch (e) {
      // Unknown property on this build — playback must still go ahead.
      debugPrint('audio-channels=stereo failed: $e');
    }
    // Settings → preferred audio language: mpv picks that track on open.
    await AudioLangPrefs.instance.ensureLoaded();
    final alang = AudioLangPrefs.instance.alang;
    if (alang != null) {
      try {
        await p.setProperty('alang', alang);
      } catch (e) {
        debugPrint('alang=$alang failed: $e');
      }
    }
    // TV Settings → subtitle language.
    if (TvMode.isTv) await tvApplySubtitleLanguage(p);
  }

  /// Puts back the audio language picked for this video before, once its
  /// tracks are known; and remembers that it has more than one.
  Future<void> _applyAudioChoice() async {
    final key = _resumeKey;
    if (key == null || _hasUrl && !_hasLocalList) return;
    final List<AudioTrack> tracks;
    try {
      tracks = realAudioTracks(_player);
    } catch (_) {
      return;
    }
    final real = tracks.where((t) => !t.uri).toList();
    if (real.length < 2) return;
    final langs = real.map((t) => languageOfTrack(t)?.code).toSet();
    if (langs.length > 1 || langs.contains(null)) {
      unawaited(AudioLangPrefs.instance.markDual(key));
    }
    if (_audioChoiceApplied) return;
    _audioChoiceApplied = true;
    final choice = AudioLangPrefs.instance.choiceFor(key);
    if (choice == null) return; // mpv's `alang` already chose the preferred one
    AudioTrack? pick;
    final lang = choice['lang'] as String?;
    if (lang != null) {
      for (final t in real) {
        if (languageOfTrack(t)?.code == lang) {
          pick = t;
          break;
        }
      }
    }
    final i = choice['i'];
    if (pick == null && i is int && i >= 0 && i < real.length) pick = real[i];
    if (pick == null || pick.id == _player.state.track.audio.id) return;
    try {
      await _player.setAudioTrack(pick);
    } catch (_) {}
  }

  Future<void> _onAirAction(AirAction a) async {
    if (!mounted) return;
    try {
      switch (a) {
        case AirAction.playPause:
          await _togglePlayPause();
        case AirAction.pause:
          await _player.pause();
        case AirAction.next:
          if (_canNext) await _playNext();
        case AirAction.previous:
          if (_canPrev) await _playPrevious();
        case AirAction.back10:
          await _seekBy(const Duration(seconds: -10));
        case AirAction.forward10:
          await _seekBy(const Duration(seconds: 10));
        case AirAction.none:
          break;
      }
    } catch (_) {}
  }

  // ---------------- Learning Mode ----------------

  Future<void> _toggleLearning() async {
    final on = !_learningOn;
    setState(() => _learningOn = on);
    await _learning.setEnabled(on, videoKey: _resumeKey, videoPath: _currentFilePath);
    if (on && mounted) {
      final has = !{'no', 'auto'}.contains(_player.state.track.subtitle.id);
      if (!has && _extras.subtitleTracks.isNotEmpty) {
        // Pick the first subtitle so there is a line to learn from.
        await _extras.selectSubtitle(_extras.subtitleTracks.first);
      }
      _toast(FeatureStrings.t(_lang, 'learn_tip'));
    }
  }

  /// The Learning Mode strip, positioned. Portrait: the empty band above the
  /// video (never on the controls, never moving). Landscape: above the
  /// bottom bar while it shows.
  Widget _learningStrip(bool landscape) {
    final panel = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        // Taps and drags on the strip stay in it: they must not toggle the
        // controls, seek, or start the 2× hold underneath.
        key: _learningKey,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {},
          onDoubleTap: () {},
          onLongPress: () {},
          child: LearningPanel(
            controller: _learning,
            onClose: _toggleLearning,
            onPickSubtitle: _openSubtitlesForLearning,
          ),
        ),
      ),
    );
    if (!landscape) {
      return Positioned(left: 0, right: 0, top: 40.sp + 64, child: panel);
    }
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      left: 0,
      right: 0,
      bottom: _controlsVisible ? 112 : 14,
      child: panel,
    );
  }

  void _openSubtitlesForLearning() {
    showSubtitlesSheet(context, _extras, _t, toast: (m) {
      _toast(m);
      final path = _extras.lastSubtitleFile;
      if (path != null) unawaited(_learning.onSubtitleFileLoaded(path));
    });
  }

  // ---------------- Series: next episode ----------------

  EpisodeInfo? _episodeAt(int i) {
    if (i < 0 || i >= widget.videos.length) return null;
    final a = widget.videos[i];
    return EpisodeParser.parse(a.title ?? '', folder: null);
  }

  /// Title for a ringtone cut from this video: its name without extension.
  String _ringtoneTitle(String path) {
    final raw = _hasLocalList ? (widget.videos[_currentIndex].title ?? '') : path.split('/').last;
    final dot = raw.lastIndexOf('.');
    return dot > 0 ? raw.substring(0, dot) : raw;
  }

  void _playNextEpisodeNow() {
    final next = _nextEpisodeIndex;
    if (next == null) return;
    setState(() => _nextEpisodeIndex = null);
    unawaited(_playIndex(next));
  }

  /// mpv clamps `volume` to `volume-max` (default 130), so the ceiling has to
  /// be raised first or anything above 100 would be quietly ignored.
  Future<void> _initVolumeBoost() async {
    final p = _player.platform;
    if (p is! NativePlayer) return; // web / unsupported -> boost stays off
    try {
      await p.setProperty('volume-max', _maxBoost.toStringAsFixed(0));
      _boostReady = true;
      await _applyPlayerVolume();
    } catch (_) {
      _boostReady = false;
    }
  }

  /// The single place the player's gain is set.
  ///
  /// This used to also fold in a fake 3-band "equalizer" by scaling the master
  /// volume, which changed loudness rather than tone. The real equalizer now
  /// runs as a filter chain (see [AudioEffectsService]), so this is purely the
  /// boost.
  Future<void> _applyPlayerVolume() async {
    final target = _volumeBoost.clamp(0.0, _boostReady ? _maxBoost : 100.0);

    try {
      await _player.setVolume(target);

      // Some media_kit versions clamp setVolume() at 100, so write the mpv
      // property directly once we are above that.
      final p = _player.platform;
      if (_boostReady && target > 100 && p is NativePlayer) {
        await p.setProperty('volume', target.toStringAsFixed(1));
      }
    } catch (_) {}

    await _applyLimiter(target > 105);
  }

  /// Above 100% samples clip and the audio turns harsh; the limiter keeps it
  /// clean.
  ///
  /// Only toggled on a boundary crossing: rebuilding the audio filter chain
  /// costs a small audible hiccup, so it must never run on every drag frame.
  ///
  /// The limiter no longer writes `af` itself. mpv has one filter property and
  /// the equalizer needs it too, so the limiter is registered with the shared
  /// audio-effects service, which composes both into a single chain.
  Future<void> _applyLimiter(bool on) async {
    if (on == _limiterOn) return;
    _limiterOn = on;
    await _pushExtraFilters();
  }

  /// The player's own audio filters (Night mode, boost limiter), composed
  /// into the shared chain — setVideoExtraFilters replaces the whole list,
  /// so both always go together.
  Future<void> _pushExtraFilters() async {
    try {
      await AudioEffectsService.instance.setVideoExtraFilters([
        // Night mode: compress anything above -24 dB 4:1, then lift the
        // result, so dialogue gets louder and explosions quieter.
        if (_nightMode)
          'acompressor=threshold=0.063:ratio=4:attack=5:release=150:makeup=3',
        if (_limiterOn) 'alimiter=limit=0.92',
      ]);
    } catch (_) {}
  }

  Future<void> _toggleNightMode() async {
    setState(() => _nightMode = !_nightMode);
    await _pushExtraFilters();
    if (mounted) _toast(_t(_nightMode ? 'x_night_on' : 'x_night_off'));
  }

  Future<void> _setVolumeBoost(double percent) async {
    final v = percent.clamp(100.0, _maxBoost);
    if (mounted) setState(() => _volumeBoost = v);
    await _applyPlayerVolume();
  }

  /// Gesture-space value on ONE continuous scale:
  /// 0..100 = device volume, 100.._maxBoost = software boost.
  ///
  /// The old version remapped the boost range onto 100..200, which meant the
  /// meter's fraction was computed against a different scale the moment boost
  /// kicked in — that is why the bar appeared to jump back to the bottom.
  double get _combinedVolume => _isBoosting ? _volumeBoost : _systemVolume;

  // =========================================================
  // ✅ PINCH TO ZOOM (2-finger)
  // =========================================================
  double _videoScale = 1.0;
  double _baseScaleOnGesture = 1.0;
  bool _isZooming = false;
  Offset _videoOffset = Offset.zero;
  static const double _minScale = 1.0;
  static const double _maxScale = 4.0;

  bool _showZoomBadge = false;
  Timer? _zoomBadgeTimer;

  /// Size the video actually occupies on screen at scale 1.0.
  ///
  /// This is NOT the screen size: with `BoxFit.contain` a 16:9 clip on a tall
  /// phone is letterboxed into a band with black above and below.
  Size _baseVideoSize(Size screen) {
    // Prefer the controller's reported rect; fall back to the player state.
    double? vw;
    double? vh;

    final rect = _controller.rect.value;
    if (rect != null && rect.width > 0 && rect.height > 0) {
      vw = rect.width;
      vh = rect.height;
    } else {
      final w = _player.state.width;
      final h = _player.state.height;
      if (w != null && h != null && w > 0 && h > 0) {
        vw = w.toDouble();
        vh = h.toDouble();
      }
    }

    // Dimensions not known yet (first frame still decoding). Returning `screen`
    // here would resurrect the original bug — it makes the clamp think the
    // frame is full-height and hands back a huge pan range. Report zero
    // instead: panning is simply disabled until the real size arrives, which
    // is a far better failure mode than letting the picture slide into the
    // black bars.
    if (vw == null || vh == null) return Size.zero;

    final videoAr = vw / vh;
    final screenAr = screen.width / screen.height;

    switch (_resizeMode) {
      case VideoResizeMode.stretch: // BoxFit.fill — distorted to exactly fill
        return screen;

      case VideoResizeMode.fill: // BoxFit.cover — fills, crops overflow
        return videoAr > screenAr
            ? Size(screen.height * videoAr, screen.height)
            : Size(screen.width, screen.width / videoAr);

      case VideoResizeMode.zoom: // BoxFit.fitWidth
        return Size(screen.width, screen.width / videoAr);

      case VideoResizeMode.fit: // BoxFit.contain — letterboxed
        return videoAr > screenAr
            ? Size(screen.width, screen.width / videoAr)
            : Size(screen.height * videoAr, screen.height);
    }
  }

  /// Keeps the zoomed frame from being dragged off screen.
  ///
  /// The old version measured against `MediaQuery.size`, i.e. the SCREEN, so on
  /// a 1080x2340 phone a letterboxed 16:9 clip (really 1080x607) was allowed
  /// ~1170px of vertical travel at 2x — far more than exists. That is why the
  /// video slid up/down leaving big black areas. Now the limit comes from the
  /// video's own rendered box: if the scaled frame is smaller than the screen
  /// on an axis, that axis is pinned to 0 and simply cannot be panned.
  void _clampOffset() {
    if (!mounted) return;

    final screen = MediaQuery.sizeOf(context);
    final base = _baseVideoSize(screen);

    final scaledW = base.width * _videoScale;
    final scaledH = base.height * _videoScale;

    final maxX = ((scaledW - screen.width) / 2).clamp(0.0, double.infinity);
    final maxY = ((scaledH - screen.height) / 2).clamp(0.0, double.infinity);

    _videoOffset = Offset(
      _videoOffset.dx.clamp(-maxX, maxX),
      _videoOffset.dy.clamp(-maxY, maxY),
    );
  }

  @override
  void initState() {
    super.initState();

    _currentIndex =
    _hasLocalList
        ? widget.initialIndex.clamp(0, widget.videos.length - 1)
        : 0;

    // ✅ Reuse external player/controller if coming from floating.
    //    FloatingVideoManager.detach() transfers ownership to us, so we ARE
    //    responsible for disposing it (the old `_ownsPlayer = false` here meant
    //    nobody ever did, leaking a native player per PiP round-trip).
    //    A handed-over player can already be released by the time this page is
    //    built (Crashlytics: `[Player] has been disposed` from the `play()`
    //    below). Adopting it would leave a dead screen, so fall through to a
    //    fresh player that reloads the current video instead.
    final external = widget.externalPlayer;
    if (external != null &&
        widget.externalController != null &&
        !isPlayerDisposed(external)) {
      _player = external;
      _controller = widget.externalController!;
      _ownsPlayer = true;
      _isLoading = false;

      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;

        try {
          if (_hasUrl) {
            await _playFromUrl(widget.initialUrl!.trim());
          } else if (!_player.state.playing) {
            await _player.play();
          }
        } catch (e) {
          // Released between initState and this first frame. We call play()
          // ourselves and await it, so unlike media_kit's internal
          // widListener this one is catchable.
          debugPrint('Handed-over player unusable: $e');
        }
      });
    } else {
      _player = LiveVideoPlayers.track(Player());
      _controller = VideoController(_player);
      _ownsPlayer = true; // ✅ we created it -> safe to dispose

      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;

        // Before the first open, so the very first audio track already
        // decodes to stereo.
        await _configureAudioOutput();
        if (!mounted) return;

        if (_hasUrl) {
          await _playFromUrl(widget.initialUrl!.trim());
        } else {
          await _loadVideo();
        }
      });
    }

    // Sleep timer, play mode, A-B repeat, sync, mirror, decoder, tracks.
    _extras = VideoExtras(_player)..addListener(_onExtrasChanged);
    if (TvMode.isTv) {
      // TV Settings: sleep timer, Night mode and volume boost for every video.
      tvStartDefaultSleep(_extras);
      _nightMode = TvPrefs.instance.night.value;
      _volumeBoost = TvPrefs.instance.boost.value.toDouble().clamp(100.0, _maxBoost);
      _tvNext.addListener(_onExtrasChanged);
    }
    _learning = LearningController(_player)..addListener(_onExtrasChanged);

    // Per-video audio language (else the preferred one) once the tracks of
    // a newly opened file are known; and the "Dual" badge for the lists.
    _tracksSub = _player.stream.tracks.listen((_) => _applyAudioChoice());
    unawaited(AudioLangPrefs.instance.ensureLoaded());
    unawaited(WatchHistory.ensureLoaded());

    // Air Gesture: only this screen, only while it is open.
    // (Not on a TV: no sensors, and the spec hides Air Gesture there.)
    _airDetach = TvMode.isTv ? null : AirGestureService.instance.attach(AirGestureHandler(
      onAction: _onAirAction,
      onResume: () async {
        try {
          await _player.play();
        } catch (_) {}
      },
    ));

    // Seek step and hold-for-2× setting (Player settings in the sheet).
    VideoPlayerPrefs.instance.ensureLoaded();
    VideoPlayerPrefs.instance.seekSeconds.addListener(_onExtrasChanged);

    // ✅ Player gain init (boost ceiling + current gain).
    //    The mpv context is not ready the instant the Player is constructed, so
    //    this is deferred; every `open()` re-checks it as a safety net.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;
      await _initVolumeBoost();
      await _bindEqualizer();
      // TV Settings → Night mode: on from the start.
      if (_nightMode && mounted) await _pushExtraFilters();
    });

    // Initialise brightness.
    // screen_brightness 2.1 deprecated `current` / `setScreenBrightness` /
    // `resetScreenBrightness` in favour of the `application*` variants, which
    // scope the change to this app instead of the whole device.
    ScreenBrightness().application.then((value) {
      if (mounted) _brightness = value;
    }).catchError((Object _) {
      // Brightness unavailable (emulator / restricted OEM) — keep the default.
    });

    // Hide native OS volume UI
    VolumeController.instance.showSystemUI = false;

    // Initialise system volume and listener.
    VolumeController.instance.getVolume().then((v) {
      if (!mounted) return;
      setState(() {
        _systemVolume = v * 100;
      });
    });

    _volumeSubscription = VolumeController.instance.addListener((
        double volume,
        ) {
      if (!mounted) return;
      _sleep?.activity(); // a volume key press: someone is awake
      // Kids Mode: volume keys can't go past the parent's cap.
      final cap = widget.kidsMode ? KidsWatchClock.capPercent : null;
      if (cap != null && volume * 100 > cap + 0.5) {
        VolumeController.instance.setVolume(cap / 100);
        volume = cap / 100;
      }
      setState(() {
        _systemVolume = volume * 100;
      });
    }, fetchInitialVolume: false);

    // ✅ Listen to position changes.
    //    Rebuilding the whole (very large) player tree on every position tick
    //    caused constant jank. The UI only ever renders whole seconds, so skip
    //    the rebuild unless the displayed second actually changed — while the
    //    user is scrubbing, the drag handler owns `_currentPosition`.
    _positionSub = _player.stream.position.listen((position) {
      if (!mounted) return;
      if (_isDragging || _panIsHorizontal) return;
      if (position.inSeconds == _currentPosition.inSeconds) return;
      setState(() {
        _currentPosition = position;
      });
      // Keep the resume point fresh (throttled inside).
      _persistPosition();
      final key = _resumeKey;
      if (key != null && _hasLocalList) {
        WatchHistory.updateProgress(key, position, _player.state.duration);
      }
      if (TvMode.isTv && widget.seriesMode && _hasLocalList && _extras.mode == VideoPlayMode.inOrder) {
        _tvNext.onPosition(position, _player.state.duration,
            _extras.nextAfterEnd(_currentIndex, widget.videos.length));
      }
    });

    // ✅ Listen to duration changes (with safe fallback)
    _durationSub = _player.stream.duration.listen((duration) {
      if (!mounted) return;

      final d = duration == Duration.zero ? _player.state.duration : duration;

      setState(() {
        _totalDuration = d;
      });
    });

    // ✅ IMPORTANT: pull initial values immediately (externalPlayer case)
    _syncFromPlayerState();

    // ✅ duration sometimes arrives a little later -> sync again
    Future.delayed(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      _syncFromPlayerState();
    });

    // Completed listener (only for local list)
    _completedSub = _player.stream.completed.listen((completed) async {
      if (!completed) return;

      // A finished video must not ask to resume next time.
      final finishedKey = _resumeKey;
      if (finishedKey != null) {
        _lastPersistedPosition = Duration.zero;
        await PlaybackPositionStore.clear(finishedKey);
        if (_hasLocalList) unawaited(WatchHistory.markFinished(finishedKey));
      }

      if (!_hasLocalList) {
        // URL mode: do nothing on completed (or you can loop)
        return;
      }

      // Play mode decides what follows (in order / repeat all / shuffle).
      // Repeat one never gets here: mpv loops the file itself.
      final next = _extras.nextAfterEnd(_currentIndex, widget.videos.length);
      // A series: the next episode after a 5-second card (Cancel stays).
      if (widget.seriesMode && next != null && _extras.mode == VideoPlayMode.inOrder) {
        if (TvMode.isTv) {
          // TV: the card counted down before the end; Back cancelled it, or
          // Settings turned it off.
          final go = _tvNext.go;
          _tvNext.reset();
          if (go) {
            await _playIndex(next);
          } else {
            await _player.pause();
            if (mounted) setState(() => _controlsVisible = true);
          }
          return;
        }
        await _player.pause();
        if (mounted) setState(() => _nextEpisodeIndex = next);
        return;
      }
      if (next == null) {
        // End of the playlist — just stop. (The old code toggled a `_showLogo`
        // flag that nothing ever rendered, then waited 5 s and set it again.)
        await _player.pause();
        if (mounted) {
          setState(() => _controlsVisible = true);
        }
      } else {
        await _playIndex(next);
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _controlsVisible = true);
      _startHideTimer();
      _hideBottomBar();
    });

    // Default portrait (a TV is always landscape: never ask it to rotate).
    if (!TvMode.isTv) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    } else {
      FocusManager.instance.addListener(_tvFocusGuard);
    }

    // The music player and this one are separate engines; mpv's OpenSL ES
    // output never requests audio focus, so without this hand-off both would
    // simply play at once.
    _coordinatorToken = PlaybackCoordinator.instance.attachVideo(
      pauseVideo: () async {
        try {
          await _player.pause();
        } catch (_) {}
      },
      isVideoPlaying: () {
        try {
          return _player.state.playing;
        } catch (_) {
          return false;
        }
      },
    );

    // Sleep Detect: gallery videos only, never while casting.
    _sleep = SleepWatch(
      player: _player,
      videoId: () => _hasLocalList ? _resumeKey : null,
      casting: () => _casting,
    );

    if (widget.kidsMode) {
      _kids = KidsWatchClock(_player, onTimeUp: () {
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const KidsTimeUpPage()),
        );
      });
    }

    // Playing state sync (global play/pause)
    _playingSub = _player.stream.playing.listen((playing) {
      // Fires before the mounted check on purpose: the hand-off has to happen
      // even if this frame's widget is mid-teardown.
      if (playing) {
        unawaited(PlaybackCoordinator.instance.onVideoPlaying());
      } else {
        PlaybackCoordinator.instance.onVideoPaused();
      }
      _recapPlaying(playing);

      if (!mounted) return;
      globalPlayPause.update(playing);
      // `globalPlayPause` is not listened to by this widget, so without an
      // explicit rebuild the center overlay and the bottom bar icon would keep
      // showing the previous state until some other setState happened to fire.
      setState(() {});
    });
  }

  /// Re-applies the gain after a new media is opened.
  ///
  /// mpv keeps `volume` across files, but `volume-max` and the filter chain can
  /// be reset by a fresh context, so both are re-established here.
  Future<void> _restoreGainAfterOpen() async {
    if (!_boostReady) {
      await _initVolumeBoost();
    } else {
      await _applyPlayerVolume();
    }

    // Every `open()` rebuilds mpv's filter chain, so the EQ has to be pushed
    // again — otherwise it applies to the first video of a session only.
    if (_ownsPlayer) {
      try {
        await AudioEffectsService.instance.reapply(MediaType.video);
        await _reportAudioCodec();
      } catch (_) {}
    }
  }

  Future<void> _playFromUrl(String url) async {
    try {
      setState(() {
        _isLoading = true;
        _videoScale = 1.0; // ✅ reset zoom
        _videoOffset = Offset.zero;
      });

      _resumeKey = url;
      _currentFile = null;
      _lastPersistedPosition = Duration.zero;

      await _player.open(Media(url), play: false);
      await _restoreGainAfterOpen();
      // A-B points and subtitle sync belong to the previous file.
      await _extras.onNewMedia();
      await _learning.onNewMedia(videoKey: _resumeKey);
      // Same as the local path: decide first, then start.
      await _offerResumeIfAny();
      if (!mounted) return;
      await _player.play();

      _syncFromPlayerState();
    } catch (e) {
      Fluttertoast.showToast(
        msg: "${_t('player_link_play_failed_prefix')} $e",
        toastLength: Toast.LENGTH_SHORT,
        gravity: ToastGravity.CENTER,
        backgroundColor: Colors.red,
        textColor: Colors.white,
        fontSize: 14,
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _syncFromPlayerState() {
    final pos = _player.state.position;
    final dur = _player.state.duration;

    if (!mounted) return;

    setState(() {
      _currentPosition = pos;
      _totalDuration = dur;
    });
  }

  void _startHideTimer() {
    _hideTimer?.cancel();
    const duration = Duration(seconds: 5);
    _hideTimer = Timer(duration, () {
      if (mounted && !_isLocked) {
        // TV: never take the controls away under an open popup — Back must
        // find the button that opened it.
        if (TvMode.isTv && !(ModalRoute.of(context)?.isCurrent ?? true)) {
          _startHideTimer();
          return;
        }
        setState(() => _controlsVisible = false);
        // The focused button just went away: the remote goes back to
        // driving the video itself (not while a sheet or dialog is open).
        if (TvMode.isTv && (ModalRoute.of(context)?.isCurrent ?? false)) {
          _tvRoot.requestFocus();
        }
      }
    });
  }

  // ---------------------------------------------------------------
  // Android TV: the same player, driven by the remote.
  //   Controls hidden: any key (OK or an arrow) only brings them back,
  //   with focus on the big ▶ — it never seeks or pauses.
  //   Controls up: arrows move between buttons (◀ ▶ along the bottom row,
  //   ▲ to the seek bar, where ◀ ▶ seek, then to the side and top
  //   buttons), OK presses one. They hide after 5 s.
  //   Back: hides the controls first, then leaves.
  //   Media keys (play/pause, ⏪ ⏩, ⏮ ⏭) work at any time.
  // ---------------------------------------------------------------

  final FocusNode _tvRoot = FocusNode(debugLabel: 'tvVideoRoot');

  /// The big play/pause button: where focus lands when the controls open.
  final FocusNode _tvPlayNode = FocusNode(debugLabel: 'tvVideoPlay');

  /// Key repeats while ◀ / ▶ is held, to grow the step.
  int _tvHeld = 0;

  /// Shows the controls (or keeps them up) for another few seconds.
  void _tvShowControls({bool focusPlay = false}) {
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _startHideTimer();
    if (focusPlay) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _controlsVisible) _tvPlayNode.requestFocus();
      });
    }
  }

  /// TV: moving a mouse / air remote brings the controls back too.
  Widget _tvHover(Widget child) =>
      TvMode.isTv ? MouseRegion(onHover: (_) => _tvShowControls(), child: child) : child;

  /// Hides the controls and gives the remote back to the video.
  void _tvHideControls() {
    _hideTimer?.cancel();
    setState(() => _controlsVisible = false);
    _tvRoot.requestFocus();
  }

  /// Focus left this screen's widgets (a focused button was removed, a
  /// sheet closed onto nothing): hand it back to the video, or the remote
  /// would stop doing anything.
  void _tvFocusGuard() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route == null || !route.isCurrent) return;
      final primary = FocusManager.instance.primaryFocus;
      if (primary == null || (primary is FocusScopeNode && _tvRoot.ancestors.contains(primary))) {
        _tvRoot.requestFocus();
      }
    });
  }

  KeyEventResult _onTvKey(FocusNode node, KeyEvent e) {
    if (!TvMode.isTv) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (e is KeyUpEvent) {
      if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight ||
          k == LogicalKeyboardKey.mediaRewind || k == LogicalKeyboardKey.mediaFastForward) {
        _tvHeld = 0;
      }
      return KeyEventResult.ignored;
    }
    final repeat = e is KeyRepeatEvent;
    _sleep?.activity(); // a key press: someone is awake

    // Media keys: always, wherever focus is.
    if (k == LogicalKeyboardKey.mediaPlayPause) {
      if (!repeat) unawaited(_togglePlayPause());
      _tvShowControls();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaPlay || k == LogicalKeyboardKey.mediaPause) {
      if (!repeat) {
        unawaited(k == LogicalKeyboardKey.mediaPlay ? _player.play() : _player.pause());
      }
      _tvShowControls();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaTrackNext || k == LogicalKeyboardKey.mediaTrackPrevious) {
      if (!repeat) {
        if (k == LogicalKeyboardKey.mediaTrackNext && _canNext) unawaited(_playNext());
        if (k == LogicalKeyboardKey.mediaTrackPrevious && _canPrev) unawaited(_playPrevious());
      }
      return KeyEventResult.handled;
    }
    final mediaSeek = k == LogicalKeyboardKey.mediaRewind || k == LogicalKeyboardKey.mediaFastForward;

    final isSelect = k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter || k == LogicalKeyboardKey.gameButtonA;
    final isArrow = k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight ||
        k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown;
    // Controls up and a control focused: the arrows move between controls
    // and OK presses it (the app's shortcuts do that).
    if (_controlsVisible && !node.hasPrimaryFocus && !mediaSeek) {
      _startHideTimer(); // still in use: keep them up
      return KeyEventResult.ignored;
    }
    // Skip Intro or the next-episode card holds focus over the video: OK
    // presses it.
    if (isSelect && !node.hasPrimaryFocus) return KeyEventResult.ignored;
    if (mediaSeek) {
      // Held: the step grows to 30 s after about a second of repeats.
      _tvHeld = repeat ? _tvHeld + 1 : 0;
      final base = VideoPlayerPrefs.instance.seekSeconds.value;
      final step = _tvHeld > 8 ? 30 : base;
      unawaited(_seekBy(Duration(seconds: k == LogicalKeyboardKey.mediaRewind ? -step : step)));
      _tvShowControls();
      return KeyEventResult.handled;
    }
    if (isSelect || isArrow || k == LogicalKeyboardKey.contextMenu || k == LogicalKeyboardKey.info) {
      // The first press only brings the controls back, focus on ▶.
      if (!repeat) _tvShowControls(focusPlay: true);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// A tap on the player. Taps that land on the Learning Mode strip belong
  /// to it and never toggle the controls.
  bool _onLearningStrip(Offset global) {
    final box = _learningKey.currentContext?.findRenderObject();
    if (!_learningOn || box is! RenderBox || !box.hasSize) return false;
    return (Offset.zero & box.size).contains(box.globalToLocal(global));
  }

  void _onScreenTapAt(Offset global) {
    if (_onLearningStrip(global)) return;
    _onScreenTap();
  }

  /// A drag that began on the Learning strip (scrolling its chips) must not
  /// seek or change volume / brightness.
  bool _gestureOnStrip = false;

  /// Screen size when [didChangeDependencies] last showed the controls.
  Size? _lastDepsSize;

  void _onScreenTap() {
    if (_isLocked) {
      _showLockIcon();
      return;
    }
    if (_resumePromptOpen) return;

    setState(() => _controlsVisible = !_controlsVisible);

    if (_controlsVisible) {
      _startHideTimer();
    } else {
      _hideTimer?.cancel();
    }
  }

  Future<void> _loadVideo() async {
    if (!_hasLocalList) {
      setState(() => _isLoading = false);
      return;
    }

    setState(() {
      _isLoading = true;
      _videoScale = 1.0; // ✅ reset zoom
      _videoOffset = Offset.zero;
    });

    // ✅ RECENT ADD (AssetEntity.id save)
    try {
      final id = widget.videos[_currentIndex].id;
      // USB files (TV) are not in the gallery the phone lists read from.
      if (id.startsWith(usbAssetPrefix)) throw StateError('usb');
      Provider.of<VideoProvider>(
        context,
        listen: false,
      ).addToRecentlyPlayed(id);
    } catch (_) {}

    _resumeKey = widget.videos[_currentIndex].id;
    RecapLog.video.stop(); // a new video is a new Recap session
    _recapFolder = null;
    _lastPersistedPosition = Duration.zero;
    _audioChoiceApplied = false;
    _nextEpisodeIndex = null;
    _tvNext.reset();
    unawaited(WatchHistory.markOpened(_resumeKey!));

    final file = await widget.videos[_currentIndex].fileOrNull;
    _recapFolder = file == null ? null : bucketIdOf(file.parent.path);
    unawaited(_sleep?.onVideoOpened());

    // The file lookup above can take a while (MediaStore/cloud-backed
    // resolution); if the user backed out of the screen while it was
    // pending, `dispose()` already tore `_player` down — using it here
    // would throw on a disposed native player.
    if (!mounted) return;

    if (file != null) {
      try {
        _currentFile = file.path;
        await _player.open(Media(file.path), play: false);
        await _restoreGainAfterOpen();
      // A-B points and subtitle sync belong to the previous file.
      await _extras.onNewMedia();
      await _learning.onNewMedia(videoKey: _resumeKey, videoPath: file.path);
        await Future.delayed(const Duration(milliseconds: 100));
        // Ask before playing, so the video doesn't start from 0:00 behind the
        // dialog and then jump.
        await _offerResumeIfAny();
        if (!mounted) return;
        await _player.play();
      } catch (e) {
        if (mounted) {
          Fluttertoast.showToast(
            msg: "${_t('player_playback_failed_prefix')} $e",
            gravity: ToastGravity.CENTER,
            backgroundColor: Colors.red,
            textColor: Colors.white,
          );
        }
      }
    } else {
      Fluttertoast.showToast(
        msg: _t('player_video_file_not_found'),
        gravity: ToastGravity.CENTER,
        backgroundColor: Colors.red,
        textColor: Colors.white,
      );
    }

    if (mounted) setState(() => _isLoading = false);
  }

  // =========================================================
  // ✅ RESUME PLAYBACK
  // =========================================================

  /// Writes the current position for the open media.
  ///
  /// Called from the position ticker, so it only touches disk once every
  /// [_resumeSaveInterval] unless [force] is set (media change / leaving the
  /// screen), where the newest value matters more than the write count.
  Future<void> _persistPosition({bool force = false}) async {
    final key = _resumeKey;
    if (key == null) return;

    final Duration position;
    final Duration duration;
    try {
      position = _player.state.position;
      duration = _player.state.duration;
    } catch (_) {
      return; // Player already gone.
    }

    if (!force) {
      final delta = position - _lastPersistedPosition;
      final elapsed = delta.isNegative ? -delta : delta;
      if (elapsed < _resumeSaveInterval) return;
    }

    _lastPersistedPosition = position;
    await PlaybackPositionStore.save(
      id: key,
      position: position,
      duration: duration,
    );
  }

  /// Shows the resume prompt when the open media has a stored position.
  ///
  /// Awaited before playback starts; returns as soon as the user decides (or
  /// immediately when there is nothing to resume).
  Future<void> _offerResumeIfAny() async {
    final key = _resumeKey;
    if (key == null || !mounted) return;

    final saved = await PlaybackPositionStore.get(key);
    if (saved == null || !mounted) return;

    // A stored point past the end of this file (renamed/replaced media) is
    // useless — drop it rather than seeking into nothing.
    final duration = _player.state.duration;
    if (duration > Duration.zero &&
        saved >= duration - PlaybackPositionStore.endThreshold) {
      await PlaybackPositionStore.clear(key);
      return;
    }

    // Home-screen Continue widget: straight back to where it was left.
    if (widget.resumeWithoutAsking) {
      try {
        await _player.seek(saved);
      } catch (_) {}
      return;
    }

    // TV Settings → "Continue where you left off": no question asked, so
    // one OK on the Home card plays on (off: always from the start).
    if (TvMode.isTv) {
      if (TvPrefs.instance.resume.value) {
        try {
          await _player.seek(saved);
        } catch (_) {}
      } else {
        await PlaybackPositionStore.clear(key);
        _lastPersistedPosition = Duration.zero;
      }
      return;
    }

    final resume = await _showResumeDialog(saved, duration);
    if (!mounted) return;

    if (resume == true) {
      try {
        await _player.seek(saved);
      } catch (_) {
        // Seek before the demuxer is ready — playback just starts at 0.
      }
    } else {
      await PlaybackPositionStore.clear(key);
      _lastPersistedPosition = Duration.zero;
    }
  }

  Future<bool?> _showResumeDialog(Duration saved, Duration duration) async {
    setState(() => _resumePromptOpen = true);
    _hideTimer?.cancel();

    final progress = duration > Duration.zero
        ? (saved.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF11131A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.history_rounded, color: Color(0xFFFF8A00)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _t('resume_title'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _t('resume_message'),
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 6),
            Text(
              duration > Duration.zero
                  ? '${_formatDuration(saved)} / ${_formatDuration(duration)}'
                  : _formatDuration(saved),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.w900,
              ),
            ),
            if (duration > Duration.zero) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 5,
                  backgroundColor: Colors.white24,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    Color(0xFFFF8A00),
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              _t('resume_start_over'),
              style: const TextStyle(color: Colors.white54),
            ),
          ),
          TextButton(
            // TV: "Resume" is focused, so one OK continues.
            autofocus: TvMode.isTv,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              _t('resume_action'),
              style: const TextStyle(
                color: Color(0xFFFF8A00),
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );

    if (mounted) {
      setState(() => _resumePromptOpen = false);
      _startHideTimer();
    }
    return result;
  }

  /// Attaches the shared audio-effects engine to this player and restores the
  /// user's saved video EQ.
  ///
  /// Only bound when we own the player: an externally supplied controller (PiP
  /// hand-off) is already bound by whoever created it, and re-binding would
  /// tear its filter chain down mid-playback.
  Future<void> _bindEqualizer() async {
    if (!_ownsPlayer) return;
    try {
      await AudioEffectsService.instance.bindVideoPlayer(_player);
      await _reportAudioCodec();
    } catch (e) {
      // The equalizer is never allowed to take playback down with it.
      debugPrint('equalizer bind failed: $e');
    }
  }

  /// AC3 / E-AC3 tracks are mastered ~10 dB quieter than stereo AAC, which is
  /// why "the sound is too low on this movie" is such a common complaint. Tell
  /// the service so it can compensate for the current track only.
  Future<void> _reportAudioCodec() async {
    try {
      final codec = _player.state.track.audio.codec ??
          _player.state.track.audio.title;
      await AudioEffectsService.instance
          .applyCodecHint(codec, type: MediaType.video);
    } catch (_) {
      // Track info not populated yet — the next _loadVideo call retries.
    }
  }

  /// Opens the shared equalizer over the video. Playback keeps running and the
  /// sheet is dismissible by tapping the video behind it.
  Future<void> _openEqualizer() async {
    _hideTimer?.cancel();
    await showEqualizerSheet(context, mediaType: MediaType.video);
    if (mounted) _startHideTimer();
  }

  /// Switches to video [index] of the local list.
  Future<void> _playIndex(int index) async {
    if (!_hasLocalList) return;
    // Save where we are before the position stream resets to 0.
    await _persistPosition(force: true);
    _currentIndex = index.clamp(0, widget.videos.length - 1);
    await _player.stop();
    await _loadVideo();
  }

  Future<void> _playNext() async {
    if (!_hasLocalList) return;

    if (_extras.mode == VideoPlayMode.shuffle && widget.videos.length > 1) {
      await _playIndex(_extras.randomOther(_currentIndex, widget.videos.length));
      return;
    }
    // Repeat all wraps from the last video to the first.
    if (_extras.mode == VideoPlayMode.repeatAll &&
        _currentIndex == widget.videos.length - 1 &&
        widget.videos.length > 1) {
      await _playIndex(0);
      return;
    }

    if (_currentIndex < widget.videos.length - 1) {
      // Save where we are before the position stream resets to 0.
      await _persistPosition(force: true);
      _currentIndex++;
      await _player.stop();
      await _loadVideo();
    }
  }

  Future<void> _playPrevious() async {
    if (!_hasLocalList) return;

    if (_currentIndex > 0) {
      await _persistPosition(force: true);
      _currentIndex--;
      await _player.stop();
      await _loadVideo();
    }
  }

  void _toggleResizeMode() {
    setState(() {
      if (_resizeMode == VideoResizeMode.fit) {
        _resizeMode = VideoResizeMode.fill;
      } else if (_resizeMode == VideoResizeMode.fill) {
        _resizeMode = VideoResizeMode.zoom;
      } else if (_resizeMode == VideoResizeMode.zoom) {
        _resizeMode = VideoResizeMode.stretch;
      } else {
        _resizeMode = VideoResizeMode.fit;
      }

      // The rendered video box changes with the fit mode, so an offset that
      // was valid before can now push the picture off screen.
      _clampOffset();
    });

    showCenterToast(context, _resizeMode.name.toUpperCase());
  }

  /// The toast currently on screen, so it can be removed exactly once.
  OverlayEntry? _activeToast;
  Timer? _toastTimer;

  void showCenterToast(BuildContext context, String message) {
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;

    // Never stack toasts — remove the previous one first.
    _toastTimer?.cancel();
    _activeToast?.remove();
    _activeToast = null;

    final OverlayEntry entry = OverlayEntry(
      builder:
          (context) => Center(
        child: Material(
          color: Colors.transparent,
          child: AnimatedScale(
            scale: 1,
            duration: const Duration(milliseconds: 150),
            child: Container(
              padding: const EdgeInsets.symmetric(
                vertical: 12,
                horizontal: 20,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha:0.85),
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha:0.3),
                    blurRadius: 10,
                  ),
                ],
              ),
              child: Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);
    _activeToast = entry;

    // The old code called `entry.remove()` from an unguarded Future.delayed —
    // if the screen closed within 900 ms that threw on an already-removed entry.
    _toastTimer = Timer(const Duration(milliseconds: 900), () {
      if (!identical(_activeToast, entry)) return;
      entry.remove();
      _activeToast = null;
    });
  }

  List<double> _getColorMatrix(String filter, {double hdrIntensity = 0.65}) {
    switch (filter) {
      case 'dark':
        return [
          0.6,
          0,
          0,
          0,
          0,
          0,
          0.6,
          0,
          0,
          0,
          0,
          0,
          0.6,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ];
      case 'blue':
        return [
          0.4,
          0.2,
          0.2,
          0,
          0,
          0.2,
          0.4,
          0.2,
          0,
          0.05,
          0.3,
          0.3,
          1.3,
          0,
          0.15,
          0,
          0,
          0,
          1,
          0,
        ];
      case 'warm':
        return [
          1.6,
          0.3,
          0.1,
          0,
          -30,
          0.2,
          1.4,
          0.1,
          0,
          -30,
          0.1,
          0.2,
          1.1,
          0,
          -20,
          0,
          0,
          0,
          1,
          0,
        ];
      case 'sepia':
        return [
          0.5,
          0.8,
          0.2,
          0,
          0,
          0.4,
          0.7,
          0.2,
          0,
          0,
          0.2,
          0.5,
          0.1,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ];
      case 'neon':
        return [
          1.2,
          0.3,
          0.8,
          0,
          0.1,
          0.2,
          0.7,
          1.0,
          0,
          0.05,
          0.8,
          0.2,
          1.4,
          0,
          0.1,
          0,
          0,
          0,
          1,
          0,
        ];
      case 'green':
        return [
          0.0,
          1.0,
          0.0,
          0,
          0,
          0.0,
          1.2,
          0.0,
          0,
          0,
          0.0,
          1.0,
          0.0,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ];
      case 'hdr':
        return fakeHdrMatrix(intensity: hdrIntensity);
      default:
        return [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0];
    }
  }

  double hdrIntensity = 0.7;

  List<double> fakeHdrMatrix({double intensity = 0.65}) {
    final c = 1.0 + (0.55 * intensity);
    final s = 1.0 + (0.75 * intensity);
    final b = 6.0 * intensity;

    const r = 0.2126;
    const g = 0.7152;
    const bl = 0.0722;

    final ir = (1 - s) * r;
    final ig = (1 - s) * g;
    final ib = (1 - s) * bl;

    final m00 = ir + s;
    final m01 = ig;
    final m02 = ib;

    final m10 = ir;
    final m11 = ig + s;
    final m12 = ib;

    final m20 = ir;
    final m21 = ig;
    final m22 = ib + s;

    final t = 128.0 * (1 - c) + b;

    return [
      c * m00,
      c * m01,
      c * m02,
      0,
      t,
      c * m10,
      c * m11,
      c * m12,
      0,
      t,
      c * m20,
      c * m21,
      c * m22,
      0,
      t,
      0,
      0,
      0,
      1,
      0,
    ];
  }

  void _toggleLock() {
    // A remote could never unlock it again.
    if (TvMode.isTv) {
      tvNotOnTv(context);
      return;
    }
    setState(() => _isLocked = !_isLocked);

    if (_isLocked) {
      _hideTimer?.cancel();
      _showLockIcon();
    } else {
      _lockIconTimer?.cancel();
      // Unlocking is a deliberate tap, so bring the controls straight back.
      setState(() => _controlsVisible = true);
      _startHideTimer();
    }
  }

  // ── Chromecast ─────────────────────────────────────────────────────────────

  /// What the local player has open — a file path or an http(s) URL — which
  /// is exactly what the TV needs to be given.
  String? _currentSource() {
    final playlist = _player.state.playlist;
    if (playlist.medias.isEmpty) return null;
    final index = playlist.index.clamp(0, playlist.medias.length - 1);
    return playlist.medias[index].uri;
  }

  /// Picks a TV and moves playback there, from the current position.
  Future<void> _openCast(String title) async {
    final cast = CastController.instance;
    if (!await cast.ensureReady()) {
      Fluttertoast.showToast(msg: _t('cast_unavailable'));
      return;
    }
    if (!mounted) return;

    _hideTimer?.cancel();
    final device = await showCastDeviceSheet(context, lang: _lang);
    if (!mounted) return;
    if (device == null) {
      _startHideTimer();
      return;
    }

    final source = _currentSource();
    if (source == null) {
      Fluttertoast.showToast(msg: _t('cast_load_failed'));
      return;
    }

    Fluttertoast.showToast(
      msg: _t('cast_connecting').replaceAll('{device}', device.friendlyName),
    );
    final position = _player.state.position;
    await _player.pause();

    final failure = await cast.castTo(
      device,
      source: source,
      title: title,
      position: position,
    );
    if (!mounted) {
      if (failure == null) unawaited(cast.stop());
      return;
    }
    if (failure != null) {
      Fluttertoast.showToast(
        msg: _t(switch (failure) {
          CastFailure.unavailable => 'cast_unavailable',
          CastFailure.noWifi => 'cast_no_wifi',
          CastFailure.connectFailed => 'cast_connect_failed',
          CastFailure.loadFailed => 'cast_load_failed',
        }),
      );
      return;
    }

    cast.addListener(_onCastChanged);
    setState(() => _casting = true);
  }

  /// Back to the phone, picking up where the TV had got to.
  Future<void> _stopCasting() async {
    final cast = CastController.instance;
    cast.removeListener(_onCastChanged);
    final position = await cast.stop();
    if (!mounted) return;
    setState(() => _casting = false);
    if (position > Duration.zero) await _player.seek(position);
    await _player.play();
    _startHideTimer();
  }

  /// The session ended from the other side — the TV's remote, the Cast
  /// notification, Wi-Fi dropping. Hand the screen back to the local player,
  /// paused, rather than leaving a panel for a TV that is no longer there.
  void _onCastChanged() {
    final cast = CastController.instance;
    if (!_casting || cast.isCasting) return;
    cast.removeListener(_onCastChanged);
    if (!mounted) return;
    setState(() => _casting = false);
    Fluttertoast.showToast(msg: _t('cast_ended'));
  }

  void _showLockIcon() {
    _lockIconTimer?.cancel();
    if (!_lockIconVisible) setState(() => _lockIconVisible = true);
    _lockIconTimer = Timer(_lockIconDuration, () {
      if (mounted && _isLocked) setState(() => _lockIconVisible = false);
    });
  }

  Future<void> _takeScreenshot() async {
    try {
      final Uint8List? data = await _player.screenshot(format: 'image/png');

      if (data == null) {
        if (context.mounted) {
          Fluttertoast.showToast(
            msg: _t('player_screenshot_failed_empty_frame'),
            toastLength: Toast.LENGTH_SHORT,
            gravity: ToastGravity.CENTER,
            backgroundColor: Colors.red,
            textColor: Colors.white,
            fontSize: 14,
          );
        }
        return;
      }

      // ✅ Ask for gallery permission before saving
      final ps = await PhotoManager.requestPermissionExtend();
      if (!ps.hasAccess) {
        if (context.mounted) {
          Fluttertoast.showToast(
            msg: _t('player_storage_permission_denied'),
            toastLength: Toast.LENGTH_SHORT,
            gravity: ToastGravity.CENTER,
            backgroundColor: Colors.red,
            textColor: Colors.white,
            fontSize: 14,
          );
        }
        return;
      }
      if (context.mounted) {
        Fluttertoast.showToast(
          msg: _t('player_screenshot_saved'),
          toastLength: Toast.LENGTH_SHORT,
          gravity: ToastGravity.CENTER,
          backgroundColor: Colors.green,
          textColor: Colors.white,
          fontSize: 14,
        );
      }
    } catch (e, s) {
      // Screenshot capture reaches into the platform view and PhotoManager;
      // both can fail for reasons outside this screen's control (secure
      // surface, revoked permission, full storage). Report, don't crash.
      unawaited(FirebaseCrashlytics.instance.recordError(
        e,
        s,
        reason: 'player screenshot failed',
        fatal: false,
      ));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${_t('player_screenshot_failed_prefix')} $e')),
      );
    }
  }

  Future<void> _toggleAudioOnly() async {
    setState(() => _audioOnly = !_audioOnly);
    try {
      if (_audioOnly) {
        await _player.setVideoTrack(VideoTrack.no());
      } else {
        await _player.setVideoTrack(VideoTrack.auto());
      }
    } catch (_) {}
  }

  /// The HDR button. Turning HDR off is always free; turning it on goes
  /// through a rewarded ad (see [_unlockHdr]) unless the user is premium or
  /// already unlocked it within the last window.
  Future<void> toggleHdr() async {
    // Held for the whole flow, so a double tap cannot open the popup twice.
    if (_hdrChanging) return;
    _hdrChanging = true;
    try {
      final turningOn = _selectedFilter != 'hdr';
      if (turningOn && !await _unlockHdr()) return;
      if (!mounted) return;
      await _setHdr(turningOn);
    } finally {
      _hdrChanging = false;
    }
  }

  /// Opens the filter bottom sheet (see [FilterPopup]).
  Future<void> _openFilters() async {
    _hideTimer?.cancel();
    final hdrLocked = !BillingService.instance.isPremium &&
        !await RewardedUnlock.instance.isUnlocked(RewardedUnlock.hdr);
    if (!mounted) return;

    await FilterPopup.show(
      context,
      selectedKey: _selectedFilter,
      onSelected: _selectFilter,
      hdrLocked: hdrLocked,
    );
    if (mounted) _startHideTimer();
  }

  /// Filters that need a rewarded ad (or premium): HDR and Warm HDR. They
  /// share one unlock — a single ad opens [RewardedUnlock.hdrWindow] for both
  /// — and both end, with the countdown chip, when that window runs out.
  static const Set<String> _adFilters = {'hdr', 'warm'};

  /// Every filter pick goes through here, so choosing "HDR" or "Warm HDR"
  /// from the filter list is gated exactly like the HDR button — the list
  /// used to be a free way around the unlock.
  Future<void> _selectFilter(String key) async {
    if (key == 'hdr') {
      if (_selectedFilter != 'hdr') await toggleHdr();
      return;
    }
    if (key == 'warm') {
      if (_selectedFilter != 'warm') await _applyWarm();
      return;
    }
    _hdrExpiryTimer?.cancel();
    _runHdrCountdown(null, active: false);
    setState(() {
      _selectedFilter = key;
      _hdrOn = false;
      // The change is shown, not announced: a light sweep crosses the video
      // (FilterSweep) while the colours blend into the new filter (the
      // TweenAnimationBuilder in build()).
      _filterSweep++;
    });
  }

  /// Warm HDR: behind the same ad as HDR (see [_adFilters]). Once unlocked it
  /// applies like any filter, plus the HDR window's countdown and expiry.
  Future<void> _applyWarm() async {
    if (_hdrChanging) return;
    _hdrChanging = true;
    try {
      if (!await _unlockHdr(
        previewAsset: 'assets/vidnexa_warm_hdr_preview.webp',
      )) {
        return;
      }
      DateTime? until;
      if (!BillingService.instance.isPremium) {
        until = await RewardedUnlock.instance.unlockedUntil(RewardedUnlock.hdr);
      }
      if (!mounted) return;
      _hdrExpiryTimer?.cancel();
      setState(() {
        _selectedFilter = 'warm';
        _hdrOn = false;
        _filterSweep++;
      });
      if (until != null) _scheduleHdrExpiry(until);
      _runHdrCountdown(until, active: true);
    } finally {
      _hdrChanging = false;
    }
  }

  /// Shows the HDR popup — a preview picture ([previewAsset]: the
  /// Original/HDR comparison, or Warm HDR's own preview), what HDR does, and
  /// the offer of one rewarded ad — and returns whether it may be turned on.
  ///
  /// The video is paused while the popup and the ad are up: both cover it,
  /// and the ad has its own sound. It resumes afterwards either way.
  Future<bool> _unlockHdr({
    String previewAsset = 'assets/vidnexa_hdr_comparison.webp',
  }) async {
    if (BillingService.instance.isPremium) return true;
    if (await RewardedUnlock.instance.isUnlocked(RewardedUnlock.hdr)) {
      return true;
    }
    if (!mounted) return false;

    _hideTimer?.cancel();
    final wasPlaying = _player.state.playing;
    if (wasPlaying) await _player.pause();
    if (!mounted) return false;

    final allowed = await ensureRewardedUnlock(
      context,
      feature: RewardedUnlock.hdr,
      titleKey: 'rewarded_hdr_title',
      bodyKey: 'rewarded_hdr_body',
      // A designed picture that carries its own labels, shown as it is.
      // Both candidates are 2:1.
      preview: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: AspectRatio(
          aspectRatio: 2,
          child: Image.asset(previewAsset, fit: BoxFit.cover),
        ),
      ),
    );

    if (mounted && wasPlaying) await _player.play();
    if (mounted) _startHideTimer();
    return allowed;
  }

  /// Applies HDR on or off and shows the confirmation badge.
  ///
  /// Turning it on for a non-premium user also arms [_scheduleHdrExpiry]: one
  /// ad buys [RewardedUnlock.hdrWindow] of HDR, so it must actually end then —
  /// otherwise a single ad would keep it on for as long as the player stayed
  /// open. [subtitle] overrides the badge's second line (the expiry notice).
  Future<void> _setHdr(bool on, {String? subtitle}) async {
    _hdrExpiryTimer?.cancel();
    DateTime? until;
    if (on && !BillingService.instance.isPremium) {
      until = await RewardedUnlock.instance.unlockedUntil(RewardedUnlock.hdr);
    }
    if (!mounted) return;

    final String line;
    if (subtitle != null) {
      line = subtitle;
    } else if (!on) {
      line = _t('player_hdr_off_sub');
    } else if (until != null) {
      line = _t('player_hdr_time_left')
          .replaceAll('{time}', _formatLeft(until.difference(DateTime.now())));
    } else {
      line = _t('player_hdr_on_sub');
    }

    // Applied immediately — the filter is a widget layer, there is nothing to
    // wait for. The badge only confirms it.
    setState(() {
      _hdrOn = on;
      _selectedFilter = on ? 'hdr' : '';
      _hdrBadgeSubtitle = line;
      _filterSweep++;
      _showHdrOverlay = true;
    });
    if (until != null) _scheduleHdrExpiry(until);
    _runHdrCountdown(on ? until : null, active: on);

    _hdrBadgeTimer?.cancel();
    _hdrBadgeTimer = Timer(
      // The expiry notice has more to read.
      Duration(milliseconds: subtitle != null ? 3200 : 1700),
      () {
        if (mounted) setState(() => _showHdrOverlay = false);
      },
    );
  }

  /// Drives the top-left chip's countdown to [until]. With [active] but no
  /// [until] (premium) the chip shows plain "HDR"; inactive stops the tick.
  void _runHdrCountdown(DateTime? until, {required bool active}) {
    _hdrTicker?.cancel();
    _hdrTicker = null;
    if (!active || until == null) {
      _hdrLeft.value = null;
      return;
    }
    void tick() {
      final left = until.difference(DateTime.now());
      _hdrLeft.value = left.isNegative ? Duration.zero : left;
    }

    tick();
    _hdrTicker = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  /// Turns HDR back off when the window an ad bought runs out.
  void _scheduleHdrExpiry(DateTime until) {
    _hdrExpiryTimer?.cancel();
    final left = until.difference(DateTime.now());
    _hdrExpiryTimer = Timer(left.isNegative ? Duration.zero : left, () {
      if (!mounted || !_adFilters.contains(_selectedFilter)) return;
      _setHdr(false, subtitle: _t('player_hdr_expired'));
    });
  }

  /// "4:59" — minutes and seconds left in the HDR window.
  static String _formatLeft(Duration left) {
    final seconds = left.inSeconds.clamp(0, 99 * 60);
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  void _openSpeedDialog() {
    PlaybackSpeedDialog.show(
      context,
      currentSpeed: _playbackRate,
      onSpeedChange: (speed) async {
        setState(() => _playbackRate = speed);
        await _player.setRate(speed);
      },
    );
  }

  void _openVolumeDialog() {
    VolumeDialog.show(
      context,
      currentVolume: _systemVolume / 100.0,
      currentBoost: _volumeBoost,
      maxBoostPercent: _maxBoost,
      boostEnabled: _boostReady,
      onVolumeChange: (v) async {
        final clamped = v.clamp(0.0, 1.0);
        await VolumeController.instance.setVolume(clamped);
        if (!mounted) return;
        setState(() {
          _systemVolume = clamped * 100;
        });
      },
      onBoostChange: (b) async {
        await _setVolumeBoost(b);
      },
    );
  }

  /// ✅ Manual boost control (100–150%) for people who don't want to swipe.
  void _openBoostDialog() {
    if (!_boostReady) {
      showCenterToast(context, _t('player_boost_not_supported'));
      return;
    }

    double temp = _volumeBoost;

    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: const Color(0xFF11131A),
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.graphic_eq_rounded, color: Color(0xFFFF8A00)),
              const SizedBox(width: 10),
              Text(
                _t('volume_boost_title'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${temp.round()}%',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Slider(
                value: temp,
                min: 100,
                max: _maxBoost,
                divisions: ((_maxBoost - 100) / 10).round(),
                activeColor: const Color(0xFFFF8A00),
                inactiveColor: Colors.white24,
                onChanged: (v) {
                  setLocal(() => temp = v);
                  _setVolumeBoost(v); // live apply
                },
              ),
              Text(
                // _maxBoost is 150 now, so the old `temp > 200` check could
                // never fire — the distortion hint starts in the top third.
                temp > 130
                    ? _t('volume_hint_distort')
                    : _t('player_boost_hint_normal'),
                style: TextStyle(
                  color: temp > 130 ? Colors.orangeAccent : Colors.white54,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                _setVolumeBoost(100);
                Navigator.pop(ctx);
              },
              child:
              Text(_t('common_reset'), style: const TextStyle(color: Colors.white54)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(_t('common_done'),
                  style: const TextStyle(color: Colors.greenAccent)),
            ),
          ],
        ),
      ),
    );
  }

  void _toggleOrientation() {
    if (TvMode.isTv) {
      tvNotOnTv(context); // a TV screen does not rotate
      return;
    }
    setState(() => _isLandscapeMode = !_isLandscapeMode);
    if (_isLandscapeMode) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  void _hideBottomBar() {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.top],
    );
  }

  void _showBottomBarTemporarily() {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.top, SystemUiOverlay.bottom],
    );
    _systemUiTimer?.cancel();
    _systemUiTimer = Timer(const Duration(seconds: 3), () {
      _hideBottomBar();
    });
  }

  void _onUserInteractionFromBottom(
      Offset localPosition,
      Offset delta,
      BuildContext context,
      ) {
    final screenHeight = MediaQuery.of(context).size.height;
    // ✅ #6: trigger when the touch starts near the BOTTOM edge (bottom ~12%)
    // and the finger is moving UP. Old check (dy > height*1) was impossible.
    if (localPosition.dy > screenHeight * 0.88 && delta.dy < -5) {
      _showBottomBarTemporarily();
    }
  }

  // =========================================================
  // ✅ SCALE ENGINE: 1 finger = MX pan, 2 finger = ZOOM
  // =========================================================
  /// Abandons any in-flight single-finger pan.
  ///
  /// Needed when a pinch interrupts a drag: the old code only flipped the
  /// `_panIs*` flags, leaving `_pendingSeekPos` and `_seekThrottle` armed. Since
  /// `_onScaleEnd` early-returns while zooming, `_panEndLogic()` never ran, so
  /// that stale position was applied on the NEXT drag — the video jumped back
  /// to wherever the interrupted seek had been.
  void _abortPan() {
    _panActive = false;
    _panIsHorizontal = false;
    _panIsVertical = false;
    _verticalDragLeft = false;
    _verticalDragRight = false;

    _seekThrottle?.cancel();
    _seekThrottle = null;
    _pendingSeekPos = null;

    _hideSeekOverlay(immediate: true);
    _hideSeekBubble(immediate: true);
  }

  void _onScaleStart(ScaleStartDetails details) {
    if (_isLocked) return;
    _gestureOnStrip = _onLearningStrip(details.focalPoint);
    if (_gestureOnStrip) return;

    if (details.pointerCount >= 2) {
      _isZooming = true;
      _baseScaleOnGesture = _videoScale;
      _abortPan();
      return;
    }

    _isZooming = false;
    _panStartLogic(details.localFocalPoint);
  }

  Future<void> _onScaleUpdate(ScaleUpdateDetails details) async {
    if (_isLocked) return;
    if (_gestureOnStrip) return;

    // ---------- 2 FINGER ZOOM ----------
    if (details.pointerCount >= 2) {
      if (!_isZooming) {
        // A second finger landed mid-drag — drop the pan cleanly.
        _isZooming = true;
        _baseScaleOnGesture = _videoScale;
        _abortPan();
      }

      final newScale =
      (_baseScaleOnGesture * details.scale).clamp(_minScale, _maxScale);

      setState(() {
        _videoScale = newScale;

        // ⚠️ Do NOT apply `details.focalPointDelta` here.
        //
        // During a pinch, focalPointDelta is the drift of the midpoint between
        // the two fingers. Real fingers never pinch symmetrically, so that
        // midpoint wanders every frame — feeding it into `_videoOffset` made
        // the video slide up/down while the user was only trying to zoom.
        //
        // Repositioning belongs to the single-finger drag (_panUpdateLogic),
        // which only runs once we're already zoomed in.
        if (_videoScale <= 1.0) {
          _videoOffset = Offset.zero;
        } else {
          // Zooming back out shrinks the allowed offset range, so re-clamp to
          // keep the frame from staying stuck off-centre.
          _clampOffset();
        }

        _showZoomBadge = true;
      });

      _zoomBadgeTimer?.cancel();
      _zoomBadgeTimer = Timer(const Duration(milliseconds: 800), () {
        if (mounted) setState(() => _showZoomBadge = false);
      });
      return;
    }

    // ---------- 1 FINGER (MX pan) ----------
    if (_isZooming) return; // pinch ke baad bacha hua single finger ignore
    await _panUpdateLogic(details.localFocalPoint, details.focalPointDelta);
  }

  void _onScaleEnd(ScaleEndDetails details) {
    if (_gestureOnStrip) {
      _gestureOnStrip = false;
      return;
    }
    if (_isZooming) {
      _isZooming = false;
      // Nothing to commit: _abortPan() already cleared the pan state when the
      // pinch began, so no stale seek can leak into the next gesture.
      return;
    }
    _panEndLogic();
  }

  // ----- pan logic (same as before, sirf Offset based) -----
  void _panStartLogic(Offset localPosition) async {
    _panActive = true;
    _panIsHorizontal = false;
    _panIsVertical = false;

    _panStart = localPosition;
    _panStartPos = _player.state.position;

    // ✅ boost-aware: one continuous 0.._maxBoost scale
    _panStartVolume = _combinedVolume;

    // ✅ immediate default so first swipe has no jitter
    _panStartBrightness = _brightness;
    try {
      _panStartBrightness = await ScreenBrightness().application;
    } catch (_) {}

    _hideSeekOverlay(immediate: true);
    _hideSeekBubble(immediate: true);
  }

  Future<void> _panUpdateLogic(Offset localPosition, Offset delta) async {
    if (!_panActive || _isLocked) return;

    // ✅ Zoomed video stays LOCKED in place — a single finger must never
    //    scroll/reposition the zoomed picture. The zoom stays centered and the
    //    single-finger drag falls through to the normal seek / brightness /
    //    volume gestures instead. (Repositioning is intentionally disabled per
    //    request: after pinch-zoom, one finger should not slide the frame.)

    _onUserInteractionFromBottom(localPosition, delta, context);

    final size = MediaQuery.of(context).size;
    final dxTotal = localPosition.dx - _panStart.dx;
    final dyTotal = localPosition.dy - _panStart.dy;

    // Axis lock decide (MX style)
    if (!_panIsHorizontal && !_panIsVertical) {
      if (dxTotal.abs() < _axisLockThreshold &&
          dyTotal.abs() < _axisLockThreshold) {
        return;
      }

      if (dxTotal.abs() > dyTotal.abs()) {
        // Horizontal seek (avoid bottom slider zone)
        if (_panStart.dy > size.height * 0.80) return;
        _panIsHorizontal = true;
      } else {
        _panIsVertical = true;
        final isLeft = _panStart.dx < size.width * 0.5;
        _verticalDragLeft = isLeft;
        _verticalDragRight = !isLeft;
      }
    }

    // ---------- HORIZONTAL SEEK ----------
    if (_panIsHorizontal) {
      final duration = _player.state.duration;
      if (duration.inMilliseconds <= 0) return;

      // Fixed rate: swiping the full screen width == _seekSecondsPerScreenWidth
      // of video, no matter how long the clip is.
      final relative = dxTotal / size.width;
      final offsetMs =
      (relative * _seekSecondsPerScreenWidth * 1000).toInt();

      int newMs = _panStartPos.inMilliseconds + offsetMs;
      newMs = newMs.clamp(0, duration.inMilliseconds);

      final newPos = Duration(milliseconds: newMs);
      _throttledSeek(newPos);

      setState(() {
        _currentPosition = newPos;
        _bubblePos = newPos;
      });

      final sign = offsetMs >= 0 ? "+" : "-";
      final off = Duration(milliseconds: offsetMs.abs());
      _showSeekOverlayText("$sign${_formatDuration(off)}");
      _showSeekBubbleNow();
      return;
    }

    // ---------- VERTICAL BRIGHTNESS / VOLUME ----------
    if (_panIsVertical) {
      final h = size.height;
      final dragDelta = (-dyTotal / h); // swipe up => +ve

      if (_verticalDragLeft) {
        final b = (_panStartBrightness + dragDelta * _briSpeed).clamp(0.0, 1.0);
        _brightness = b;

        try {
          await ScreenBrightness().setApplicationScreenBrightness(b);
        } catch (_) {}

        setState(() => _showBrightnessOverlay = true);

        _brightnessTimer?.cancel();
        _brightnessTimer = Timer(const Duration(milliseconds: 800), () {
          if (mounted) setState(() => _showBrightnessOverlay = false);
        });
      } else if (_verticalDragRight) {
        // ✅ ONE continuous scale: 0..100 moves the device, 100.._maxBoost
        //    moves the software boost. No remapping, so the meter just keeps
        //    filling from where it was — it only changes colour at the gate.
        //    Without boost support the gesture simply stops at 100, as before.
        // Kids Mode: no boost, and never past the parent's cap.
        final ceiling = widget.kidsMode
            ? (KidsWatchClock.capPercent ?? 100.0)
            : (_boostReady ? _maxBoost : 100.0);
        final c = (_panStartVolume + dragDelta * _volSpeed).clamp(0.0, ceiling);

        final double sys = c <= 100 ? c : 100;
        final double boost = c <= 100 ? 100 : c;

        setState(() {
          _systemVolume = sys;
          _volumeBoost = boost;
          _showVolumeOverlay = true;
        });

        _handleVolumeEdgeHaptic(c);

        _volThrottle?.cancel();
        _volThrottle = Timer(const Duration(milliseconds: 35), () async {
          await VolumeController.instance.setVolume(_systemVolume / 100);
          await _applyPlayerVolume();
        });

        _volumeTimer?.cancel();
        _volumeTimer = Timer(const Duration(milliseconds: 800), () {
          if (mounted) setState(() => _showVolumeOverlay = false);
        });
      }
    }
  }

  void _panEndLogic() {
    _panActive = false;
    _panIsHorizontal = false;
    _panIsVertical = false;
    _verticalDragLeft = false;
    _verticalDragRight = false;

    // ✅ make sure final seek position is applied
    if (_pendingSeekPos != null) {
      _player.seek(_pendingSeekPos!);
      _pendingSeekPos = null;
    }

    _hideSeekOverlay(immediate: false);
    _hideSeekBubble(immediate: false);
  }

  // ✅ Throttled seek: instant first seek, then at most every 80ms
  void _throttledSeek(Duration pos) {
    _pendingSeekPos = pos;
    if (_seekThrottle?.isActive ?? false) return;

    _player.seek(pos);
    _seekThrottle = Timer(const Duration(milliseconds: 80), () {
      if (_pendingSeekPos != null) {
        _player.seek(_pendingSeekPos!);
      }
    });
  }

  /// Haptic ticks at the three meaningful points of the volume swipe:
  /// silence (0), the boost gate (100 — device maxed, software gain starts)
  /// and the top of the boost range (_maxBoost).
  void _handleVolumeEdgeHaptic(double c) {
    final now = DateTime.now();
    if (now.difference(_lastHapticAt).inMilliseconds < 180) return;

    int edge = -1;
    if (c <= 0.0) {
      edge = 0;
    } else if (c >= _maxBoost - 0.5) {
      edge = 2;
    } else if (c >= 99.0 && c <= 101.0) {
      edge = 1; // boost gate
    }

    if (edge == -1) {
      _lastHapticEdge = -1;
      return;
    }
    if (edge == _lastHapticEdge) return;

    _lastHapticEdge = edge;
    _lastHapticAt = now;

    if (edge == 1) {
      HapticFeedback.selectionClick();
    } else {
      HapticFeedback.mediumImpact();
    }
  }

  void _showSeekOverlayText(String text) {
    setState(() {
      _seekOverlayText = text;
      _showSeekOverlay = true;
    });

    _seekOverlayTimer?.cancel();
    _seekOverlayTimer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      setState(() => _showSeekOverlay = false);
    });
  }

  void _hideSeekOverlay({required bool immediate}) {
    _seekOverlayTimer?.cancel();
    if (immediate) {
      if (mounted) setState(() => _showSeekOverlay = false);
    } else {
      _seekOverlayTimer = Timer(const Duration(milliseconds: 450), () {
        if (mounted) setState(() => _showSeekOverlay = false);
      });
    }
  }

  void _showSeekBubbleNow() {
    setState(() => _showSeekBubble = true);
    _seekBubbleTimer?.cancel();
    _seekBubbleTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _showSeekBubble = false);
    });
  }

  void _hideSeekBubble({required bool immediate}) {
    _seekBubbleTimer?.cancel();
    if (immediate) {
      if (mounted) setState(() => _showSeekBubble = false);
    } else {
      _seekBubbleTimer = Timer(const Duration(milliseconds: 650), () {
        if (mounted) setState(() => _showSeekBubble = false);
      });
    }
  }

  /// Double tap left/right to skip 10 s.
  ///
  /// The `_skipDirection` / `_showSkipOverlay` flags that used to be set here
  /// were never rendered — `_showSeekOverlayText` is what actually draws the
  /// ±10 s badge — so they have been dropped.
  void _startHold2x() {
    if (_isLocked || _holding2x || !VideoPlayerPrefs.instance.holdFor2x.value) return;
    if (!_player.state.playing) return;
    HapticFeedback.lightImpact();
    _rateBeforeHold = _playbackRate;
    setState(() => _holding2x = true);
    _player.setRate(2.0);
  }

  void _endHold2x() {
    if (!_holding2x) return;
    setState(() => _holding2x = false);
    _player.setRate(_rateBeforeHold);
  }

  void _onDoubleTapDown(TapDownDetails details) {
    if (_isLocked) return;

    final width = MediaQuery.of(context).size.width;
    final position = _player.state.position;
    final duration = _player.state.duration;
    if (duration.inMilliseconds <= 0) return;

    final rewinding = details.localPosition.dx < width / 2;
    final step = VideoPlayerPrefs.instance.seekSeconds.value;
    final deltaMs = (rewinding ? -step : step) * 1000;

    final newPos = Duration(
      milliseconds:
      (position.inMilliseconds + deltaMs).clamp(0, duration.inMilliseconds),
    );

    _player.seek(newPos);
    setState(() {
      _currentPosition = newPos;
      _bubblePos = newPos;
    });

    final label = '00:${step.toString().padLeft(2, '0')}';
    _showSeekOverlayText(rewinding ? "-$label" : "+$label");
    _showSeekBubbleNow();
  }

  // =========================================================

  /// Hands the live player over to the floating (PiP) window.
  ///
  /// Ownership moves with the player: after this we must NOT dispose it, and
  /// the floating window becomes responsible for it. The boost gain travels
  /// with it too, since it lives on the player itself.
  void _moveToFloating() {
    if (TvMode.isTv) {
      tvNotOnTv(context);
      return;
    }
    if (!_hasLocalList) return;
    if (FloatingVideoManager.isActive) return;

    // Hand ownership over only if the window actually took the player; when
    // show() bails out we must keep it, or nobody ever disposes it.
    final handedOver = FloatingVideoManager.show(
      context,
      _player,
      _controller,
      widget.videos,
      _currentIndex,
    );
    if (!handedOver) return;
    _ownsPlayer = false; // floating owns it now

    // Close this page: the floating window is now the only place the video
    // lives. Leaving the page open meant two screens shared one player, and
    // the floating ✕ disposed it underneath this page — whose play/seek then
    // crashed with `[Player] has been disposed`.
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    final navigator = Navigator.of(context);
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  @override
  void dispose() {
    RecapLog.video.stop();
    _sleep?.dispose();
    _kids?.dispose();
    // Record the resume point while the native player is still alive. The
    // write itself is async and deliberately not awaited — dispose() can't be.
    final resumeKey = _resumeKey;
    if (resumeKey != null) {
      try {
        final position = _player.state.position;
        final duration = _player.state.duration;
        unawaited(PlaybackPositionStore.save(
          id: resumeKey,
          position: position,
          duration: duration,
        ));
      } catch (_) {
        // Player already disposed elsewhere — nothing to record.
      }
    }

    // ⚠️ Order matters: cancel every subscription/timer BEFORE tearing the
    // player down. The old code disposed the player first, so in-flight
    // position/duration events still called setState() on a dead State.
    _positionSub?.cancel();
    _durationSub?.cancel();
    _completedSub?.cancel();
    _playingSub?.cancel();
    _volumeSubscription?.cancel();
    // Also stops its sleep timer, so a timer set here can't pause a player
    // that has since moved on to the floating window.
    _extras
      ..removeListener(_onExtrasChanged)
      ..dispose();
    _tracksSub?.cancel();
    _airDetach?.call();
    _airDetach = null;
    // Before the player goes: it unobserves mpv properties on a live context.
    if (!_ownsPlayer) _learning.restoreMpvState();
    _learning
      ..removeListener(_onExtrasChanged)
      ..dispose();
    VideoPlayerPrefs.instance.seekSeconds.removeListener(_onExtrasChanged);

    _hideTimer?.cancel();
    _lockIconTimer?.cancel();
    _hdrBadgeTimer?.cancel();
    _hdrExpiryTimer?.cancel();
    _hdrTicker?.cancel();
    _hdrLeft.dispose();
    // The cast video is served from this phone by a server tied to this
    // screen's session, so leaving the player ends the cast as well.
    CastController.instance.removeListener(_onCastChanged);
    if (_casting) unawaited(CastController.instance.stop());
    _systemUiTimer?.cancel();
    _brightnessTimer?.cancel();
    _volumeTimer?.cancel();
    _volThrottle?.cancel();
    _seekThrottle?.cancel();
    _seekOverlayTimer?.cancel();
    _seekBubbleTimer?.cancel();
    _zoomBadgeTimer?.cancel();

    // Remove any center-toast overlay still scheduled for removal.
    _toastTimer?.cancel();
    _activeToast?.remove();
    _activeToast = null;

    // Detach the equalizer BEFORE the player goes away, so its filter chain is
    // unwound on a live mpv context instead of a dead one.
    if (_ownsPlayer) {
      unawaited(AudioEffectsService.instance.unbind(MediaType.video));
    }

    // Closing the video hands playback back: music the video interrupted
    // resumes here. `resumeMusic` is false when the player is handed to the
    // floating window, because the video keeps playing there.
    unawaited(
      PlaybackCoordinator.instance.detachVideo(
        token: _coordinatorToken,
        resumeMusic: _ownsPlayer,
      ),
    );

    // Dispose only what we still own. `_ownsPlayer` is set to false the moment
    // the player is handed to the floating window.
    //
    // Deferred, not immediate: popping this route destroys the video platform
    // view, which fires media_kit's widListener, which ends in a `seek()` on
    // this player with no disposed-check. Releasing it here on the same frame
    // is what produced the `Assertion failed: "[Player] has been disposed"`
    // fatals in Crashlytics. See [disposePlayerSafely].
    if (_ownsPlayer) {
      disposePlayerSafely(_player);
    }

    // Always restore the system brightness, otherwise the screen stays stuck
    // at whatever the swipe gesture set.
    ScreenBrightness().resetApplicationScreenBrightness().catchError((Object _) {});

    if (TvMode.isTv) {
      FocusManager.instance.removeListener(_tvFocusGuard);
    } else {
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
    _tvRoot.dispose();
    _tvPlayNode.dispose();
    _tvNext.dispose();

    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // Fires on MediaQuery changes too (e.g. rotation), where the rendered
    // video box changes and a previously valid offset may now be out of range.
    _clampOffset();

    // Controls come back only when the screen itself changed (first frame,
    // rotation). Other inherited changes fire this too — even a tap on the
    // Learning strip did — and must not pop the controls up.
    final size = MediaQuery.sizeOf(context);
    if (size == _lastDepsSize) return;
    _lastDepsSize = size;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return; // guard: this fires after dispose otherwise
      if (_isLocked) return;
      setState(() => _controlsVisible = true);
      _startHideTimer();
    });
  }

// ✅ Landscape me "more" click par right-side se panel (sheet) aayega
// ✅ Portrait me normal bottom sheet hi aayega
// Paste this inside your State class

  void openControlsSheetSmart() {
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;

    if (isLandscape) {
      _openRightControlsSheet();
    } else {
      _openControlsBottomSheet(); // aapka existing bottom sheet
    }
  }

  /// ✅ RIGHT SIDE SHEET (Landscape)
  void _openRightControlsSheet() {
    if (_isLocked) return;

    final size = MediaQuery.of(context).size;
    final double panelWidth = (size.width * 0.42).clamp(300.0, 440.0);

    showGeneralDialog(
      context: context,
      barrierLabel: _t('player_controls_barrier_label'),
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (sheetContext, __, ___) {
        return SafeArea(
          child: Align(
            alignment: Alignment.centerRight,
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: panelWidth,
                height: double.infinity,
                margin: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: VxColors.bg,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: VxColors.border),
                ),
                child: _controlsPanel(sheetContext),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (_, anim, __, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return SlideTransition(
          position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero).animate(curved),
          child: child,
        );
      },
    );
  }

  void _openControlsBottomSheet() {
    if (_isLocked) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        final h = MediaQuery.of(context).size.height;
        return SafeArea(
          top: false,
          child: Container(
            constraints: BoxConstraints(maxHeight: h * 0.78),
            decoration: const BoxDecoration(
              color: VxColors.bg,
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            ),
            child: _controlsPanel(sheetContext),
          ),
        );
      },
    );
  }

  /// Local file behind the current video (null for a stream), for the
  /// Save & Share tools.
  String? get _currentFilePath {
    final p = _currentFile;
    if (p != null) return p;
    final uri = _currentSource();
    if (uri == null || uri.startsWith('http')) return null;
    return uri.startsWith('file://') ? Uri.parse(uri).toFilePath() : uri;
  }

  void _toast(String m) => showCenterToast(context, m);

  /// The controls sheet: sectioned grid of tools, playback pills and player
  /// settings. Shared by the landscape side panel and the portrait sheet.
  Widget _controlsPanel(BuildContext sheetContext) {
    final prefs = VideoPlayerPrefs.instance;

    return ListenableBuilder(
      listenable: Listenable.merge([_extras, prefs.seekSeconds, prefs.holdFor2x]),
      builder: (_, __) => StatefulBuilder(
        builder: (_, setSheet) {
          final x = _extras;
          final path = _currentFilePath;
          final hasFile = path != null && _resumeKey != null;
          final secs = prefs.seekSeconds.value;

          /// Closes the sheet, then runs [action].
          VoidCallback close(FutureOr<void> Function() action) => () {
                Navigator.pop(sheetContext);
                action();
              };

          /// Runs [action] and keeps the sheet open (toggles).
          VoidCallback keep(FutureOr<void> Function() action) => () async {
                await action();
                if (mounted) setState(() {});
                setSheet(() {});
              };

          final sleepLeft = x.sleepLeft;

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isLandscape) ...[
                const SizedBox(height: 10),
                Container(
                  height: 5,
                  width: 42,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 8, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _t('player_controls_title'),
                        style: const TextStyle(
                          fontFamily: 'Poppins',
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(Icons.close_rounded, color: Colors.white70),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _vxSection(_t('player_quick_actions'), [
                        if (tvShowPlayerButton)
                          _vxTile(Icons.camera_alt_outlined, _t('player_action_screenshot'),
                              close(_takeScreenshot)),
                        if (tvShowPlayerButton)
                          _vxTile(Icons.screen_rotation_rounded, _t('player_action_rotate'),
                              close(_toggleOrientation)),
                        _vxTile(Icons.headphones_rounded,
                            _audioOnly ? _t('player_action_video_on') : _t('player_action_audio_only'),
                            keep(_toggleAudioOnly),
                            active: _audioOnly),
                        _vxTile(Icons.graphic_eq_rounded, EqStrings.t(_lang, 'eq_title'), close(_openEqualizer),
                            active: AudioEffectsService.instance.settingsFor(MediaType.video).enabled),
                        _vxTile(Icons.palette_outlined, _t('player_action_filters'), close(_openFilters)),
                        _vxTile(Icons.auto_awesome_outlined, _t('player_action_hdr'), close(toggleHdr),
                            active: _selectedFilter == 'hdr'),
                        _vxTile(Icons.volume_up_outlined, _t('volume_title'), close(_openVolumeDialog)),
                        _vxTile(Icons.bolt_rounded, _t('player_action_boost'),
                            _boostReady ? close(_openBoostDialog) : null,
                            active: _isBoosting),
                        _vxTile(Icons.speed_rounded, _t('player_action_speed'), close(_openSpeedDialog),
                            active: _playbackRate != 1.0),
                        if (tvShowPlayerButton)
                          _vxTile(Icons.picture_in_picture_alt_outlined, _t('player_action_pip'),
                              _hasLocalList ? close(_moveToFloating) : null),
                        _vxTile(Icons.visibility_outlined, EyeComfortStrings.t(_lang, 'ec_tile'),
                            close(EyeComfort.instance.toggle),
                            active: EyeComfort.instance.on.value, isNew: true),
                      ]),
                      _vxSection(_t('x_save_share'), badge: _t('x_new'), [
                        _vxTile(Icons.bookmark_border_rounded, _t('x_bookmark'),
                            hasFile
                                ? close(() => showBookmarksSheet(context,
                                    player: _player, videoKey: _resumeKey!, t: _t))
                                : null,
                            isNew: true),
                        _vxTile(Icons.content_cut_rounded, _t('x_clip'),
                            hasFile ? close(() => _openClip(path)) : null,
                            isNew: true),
                        _vxTile(Icons.music_note_outlined, _t('x_to_audio'),
                            hasFile
                                ? close(() => showAudioExportSheet(context,
                                    path: path,
                                    t: _t,
                                    toast: _toast,
                                    partStart: x.pointA,
                                    partEnd: x.pointB))
                                : null,
                            isNew: true),
                        // A TV has no ringtone or live wallpaper.
                        if (!TvMode.isTv)
                        _vxTile(Icons.ring_volume_outlined, FeatureStrings.t(_lang, 'rt_from_video'),
                            hasFile
                                ? close(() async {
                                    await _player.pause();
                                    if (!mounted) return;
                                    await openRingtoneCutter(context,
                                        path: path, title: _ringtoneTitle(path));
                                  })
                                : null,
                            isNew: true),
                        // WhatsApp-status parts: a phone thing.
                        if (!TvMode.isTv)
                        _vxTile(Icons.view_week_outlined, ToolStrings.t(_lang, 'st_menu'),
                            hasFile ? close(() => _openVideoTool(VideoTool.statusSplitter, path)) : null,
                            isNew: ToolsNewBadge.show.value),
                        _vxTile(Icons.compress_rounded, ToolStrings.t(_lang, 'vc_menu'),
                            hasFile ? close(() => _openVideoTool(VideoTool.compressor, path)) : null,
                            isNew: ToolsNewBadge.show.value),
                        if (!TvMode.isTv)
                        _vxTile(Icons.wallpaper_rounded, WallStrings.t(_lang, 'lw_menu'),
                            hasFile
                                ? close(() async {
                                    await _player.pause();
                                    if (!mounted) return;
                                    await openLiveWallpaper(context, path: path, from: _player.state.position);
                                  })
                                : null,
                            isNew: WallpaperNewBadge.show),
                        _vxTile(Icons.info_outline_rounded, _t('x_media_info'),
                            hasFile
                                ? close(() => showMediaInfoSheet(context,
                                    path: path, player: _player, t: _t, toast: _toast))
                                : null,
                            isNew: true),
                      ]),
                      _vxSection(_t('x_audio'), [
                        _vxTile(Icons.queue_music_rounded, _t('x_audio_track'),
                            close(() => showAudioLanguageSheet(context,
                                player: _player, videoKey: _resumeKey, toast: _toast))),
                        _vxTile(Icons.multitrack_audio_rounded, _t('x_audio_sync'),
                            close(() => showAudioSyncSheet(context, x, _t)),
                            active: x.audioDelayMs != 0),
                        _vxTile(x.muted ? Icons.volume_off_rounded : Icons.volume_mute_outlined,
                            x.muted ? _t('x_unmute') : _t('x_mute'), keep(x.toggleMute),
                            active: x.muted),
                        _vxTile(Icons.nightlight_outlined, _t('x_night'), keep(_toggleNightMode),
                            active: _nightMode, isNew: true),
                      ]),
                      _vxSection(_t('x_subtitles'), [
                        _vxTile(Icons.subtitles_outlined, _t('x_subtitles'),
                            close(() => showSubtitlesSheet(context, x, _t, toast: _toast)),
                            active: !{'no', 'auto'}.contains(_player.state.track.subtitle.id)),
                        _vxTile(Icons.av_timer_rounded, _t('x_sub_sync_short'),
                            close(() => showSubtitleSyncSheet(context, x, _t)),
                            active: x.subDelayMs != 0),
                        _vxTile(Icons.school_outlined, FeatureStrings.t(_lang, 'learn_menu'),
                            hasFile ? close(_toggleLearning) : null,
                            active: _learningOn, isNew: true),
                      ]),
                      _vxSection(_t('x_timer_repeat'), [
                        _vxTile(
                            Icons.bedtime_outlined,
                            sleepLeft != null
                                ? formatSleepLeft(sleepLeft)
                                : x.sleepAtEnd
                                    ? _t('x_sleep_end_short')
                                    : _t('x_sleep'),
                            close(() => showSleepTimerSheet(context, x, _t, toast: _toast)),
                            active: x.sleepActive),
                        _vxTile(playModeIcon(x.mode), playModeLabel(x.mode, _t),
                            close(() => showPlayModeSheet(context, x, _t, hasList: _hasLocalList)),
                            active: x.mode != VideoPlayMode.inOrder),
                        _vxTile(
                            Icons.compare_arrows_rounded,
                            x.abActive
                                ? 'A ⇄ B'
                                : x.pointA != null
                                    ? _t('x_ab_set_b')
                                    : _t('x_ab'),
                            close(() async {
                              final key = await x.tapAb();
                              if (mounted) _toast(_t(key));
                            }),
                            active: x.pointA != null),
                      ]),
                      _vxSection(_t('x_display'), [
                        _vxTile(Icons.flip_rounded, _t('x_mirror'), keep(x.toggleMirror), active: x.mirrored),
                        _vxTile(Icons.memory_rounded,
                            x.hardwareDecoding ? _t('x_decoder_hw') : _t('x_decoder_sw'),
                            close(() => showDecoderSheet(context, x, _t)),
                            active: !x.hardwareDecoding),
                        // The TV sets its own picture brightness.
                        if (!TvMode.isTv)
                        _vxTile(Icons.brightness_6_outlined, _t('x_brightness'),
                            close(() => showBrightnessSheet(
                                  context,
                                  _t,
                                  initial: _brightness,
                                  onChanged: (v) {
                                    _brightness = v;
                                    ScreenBrightness()
                                        .setApplicationScreenBrightness(v)
                                        .catchError((Object _) {});
                                  },
                                ))),
                      ]),
                      _vxSectionTitle(_t('player_playback_section')),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (tvShowPlayerButton)
                            _vxPill(_isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                                _isLocked ? _t('player_locked') : _t('player_lock'), close(_toggleLock)),
                          _vxPill(_seekIcon(back: true), '-${secs}s',
                              keep(() => _seekBy(Duration(seconds: -secs)))),
                          _vxPill(
                              globalPlayPause.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              globalPlayPause.isPlaying ? _t('common_pause') : _t('common_play'),
                              keep(_togglePlayPause)),
                          _vxPill(_seekIcon(back: false), '+${secs}s',
                              keep(() => _seekBy(Duration(seconds: secs)))),
                          _vxPill(Icons.skip_previous_rounded, _t('player_prev'),
                              _canPrev ? close(_playPrevious) : null),
                          _vxPill(Icons.skip_next_rounded, _t('player_next'),
                              _canNext ? close(_playNext) : null),
                          _vxPill(Icons.fit_screen_outlined, _t('player_resize'), keep(_toggleResizeMode)),
                        ],
                      ),
                      const SizedBox(height: 18),
                      _vxSectionTitle(_t('x_player_settings'), badge: _t('x_new')),
                      VxCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_t('x_seek_time'),
                                style: const TextStyle(
                                    fontFamily: 'Poppins',
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700)),
                            Text(_t('x_seek_time_sub'),
                                style: const TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 11.5)),
                            const SizedBox(height: 10),
                            VxSegmented<int>(
                              values: VideoPlayerPrefs.seekChoices,
                              selected: secs,
                              label: (s) => '${s}s',
                              onChanged: prefs.setSeekSeconds,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      VxSwitchTile(
                        title: _t('x_hold_2x'),
                        subtitle: _t('x_hold_2x_sub'),
                        value: prefs.holdFor2x.value,
                        onChanged: prefs.setHoldFor2x,
                      ),
                      const SizedBox(height: 10),
                      // Sleep Detect (front camera: phones only).
                      if (!TvMode.isTv) ...[
                        SleepSettingsTile(lang: _lang),
                        const SizedBox(height: 10),
                      ],
                      // Skip Intro.
                      IntroAutoSkipTile(lang: _lang),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// ±seconds icon for the current seek step (Material has 5 / 10 / 30).
  IconData _seekIcon({required bool back}) {
    final s = VideoPlayerPrefs.instance.seekSeconds.value;
    return switch (s) {
      5 => back ? Icons.replay_5_rounded : Icons.forward_5_rounded,
      10 => back ? Icons.replay_10_rounded : Icons.forward_10_rounded,
      30 => back ? Icons.replay_30_rounded : Icons.forward_30_rounded,
      _ => back ? Icons.replay_rounded : Icons.forward_rounded,
    };
  }

  /// A single video (or a stream) has nothing to go back or forward to,
  /// except in Shuffle / Repeat all on a real list.
  bool get _canNext =>
      _hasLocalList &&
      widget.videos.length > 1 &&
      (_currentIndex < widget.videos.length - 1 || _extras.mode != VideoPlayMode.inOrder);
  bool get _canPrev => _hasLocalList && widget.videos.length > 1 && _currentIndex > 0;

  Future<void> _openVideoTool(VideoTool tool, String path) async {
    await _player.pause();
    if (!mounted) return;
    final listed = _hasLocalList ? widget.videos[_currentIndex] : null;
    // A USB file (TV) is not in the gallery: the tool works on its path.
    final asset = listed != null && !isUsbAsset(listed) ? listed : null;
    final name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    await openVideoTool(context, tool,
        path: path,
        title: listed?.title != null ? listed!.title!.replaceFirst(RegExp(r'\.[^.]+$'), '') : (dot > 0 ? name.substring(0, dot) : name),
        asset: asset);
  }

  SleepWatch? _sleep;
  KidsWatchClock? _kids;

  /// Gallery folder (bucket id) of the playing video, for the Recap's
  /// hidden-folder filter.
  String? _recapFolder;

  /// Monthly Recap: counts play time of gallery videos only — Vault and
  /// network streams open by URL and are never logged.
  void _recapPlaying(bool playing) {
    if (!playing) {
      RecapLog.video.pause();
      return;
    }
    if (!_hasLocalList || _currentIndex >= widget.videos.length) return;
    final a = widget.videos[_currentIndex];
    final title = a.title ?? '';
    RecapLog.video.play(
      a.id,
      title: cleanTitle(title),
      series: seriesNameOf(title),
      folder: _recapFolder,
    );
  }

  Future<void> _openClip(String path) async {
    _player.pause();
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: 'VideoClipScreen'),
        builder: (_) => ClipPage(
          path: path,
          t: _t,
          duration: _player.state.duration,
          initialStart: _player.state.position,
          videoHeight: _player.state.height,
        ),
      ),
    );
  }

  Widget _vxSectionTitle(String text, {String? badge}) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 10, left: 2),
        child: Row(
          children: [
            Text(
              text,
              style: const TextStyle(
                fontFamily: 'Poppins',
                color: Colors.white,
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 8),
              VxBadge(badge),
            ],
          ],
        ),
      );

  /// Titled 4-column grid of tiles, then a divider.
  Widget _vxSection(String title, List<Widget> tiles, {String? badge}) {
    const cols = 4;
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += cols) {
      final slice = tiles.sublist(i, (i + cols).clamp(0, tiles.length));
      rows.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            for (var j = 0; j < cols; j++) ...[
              if (j > 0) const SizedBox(width: 8),
              Expanded(child: j < slice.length ? slice[j] : const SizedBox()),
            ],
          ],
        ),
      ));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _vxSectionTitle(title, badge: badge),
        ...rows,
        const SizedBox(height: 6),
        const Divider(color: VxColors.border, height: 1),
        const SizedBox(height: 10),
      ],
    );
  }

  Widget _vxTile(
    IconData icon,
    String label,
    VoidCallback? onTap, {
    bool active = false,
    bool isNew = false,
  }) {
    final disabled = onTap == null;
    final fg = disabled ? Colors.white24 : (active ? VxColors.accent : Colors.white);
    return AspectRatio(
      aspectRatio: 1.0,
      child: Material(
        color: active ? VxColors.accent.withValues(alpha: 0.14) : VxColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: active ? VxColors.accent.withValues(alpha: 0.6) : VxColors.border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Stack(
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, color: fg, size: 22),
                      const SizedBox(height: 7),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          color: disabled ? Colors.white24 : Colors.white.withValues(alpha: 0.85),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (isNew)
                Positioned(top: 5, right: 5, child: VxBadge(_t('x_new'), small: true)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _vxPill(IconData icon, String label, VoidCallback? onTap) {
    final disabled = onTap == null;
    return Material(
      color: VxColors.card,
      shape: const StadiumBorder(side: BorderSide(color: VxColors.border)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: disabled ? Colors.white24 : Colors.white, size: 19),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Poppins',
                  color: disabled ? Colors.white24 : Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }


  // =========================================================
  // ✅ HUD OVERLAYS — one unified, production-grade glass style
  //    used by every transient gesture badge (zoom %, seek delta,
  //    time preview) and the brightness / volume meters. Keeping the
  //    look in these two helpers means every overlay stays consistent.
  // =========================================================

  /// Soft "pop-in" wrapper so a badge scales + fades up when it appears.
  Widget _hudPopIn({required Widget child}) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.82, end: 1),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutBack,
      builder: (_, v, c) => Opacity(
        opacity: v.clamp(0.0, 1.0),
        child: Transform.scale(scale: v, child: c),
      ),
      child: child,
    );
  }

  /// Frosted-glass pill: icon + text. Used for zoom %, seek ±, time preview.
  Widget _hudPill({
    required IconData icon,
    required String text,
    Color? accent,
    double fontSize = 14,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(30),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: accent ?? Colors.white, size: fontSize + 5),
              const SizedBox(width: 8),
              Text(
                text,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: fontSize,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Vertical brightness / volume meter — a matched pair so left (brightness)
  /// and right (volume) read as the same control.
  ///
  /// The fill is drawn as TWO stacked segments so the boost range continues
  /// from where the device volume ended instead of restarting at the bottom:
  ///
  ///   [baseFraction]  purple  — device volume (0..100)
  ///   remainder       orange  — software boost (100.._maxBoost)
  ///
  /// [gate] draws a thin tick at the 100% mark so the hand-over point is
  /// visible. Callers that have a single value (brightness) simply omit both
  /// and get the old single-colour behaviour.
  Widget _hudMeter({
    required IconData icon,
    required double fraction, // total fill 0..1
    required int value,
    bool boost = false,
    double? baseFraction,
    double? gate,
  }) {
    const double trackH = 150;
    const double trackW = 8;

    const Color baseA = Color(0xFF7C4DFF);
    const Color baseB = Color(0xFF9D6BFF);
    const Color boostA = Color(0xFFFF8A00);
    const Color boostB = Color(0xFFFFC857);

    final accent = boost ? boostA : ColorSelect.maineColor;

    final f = fraction.clamp(0.0, 1.0);
    final baseF = (baseFraction ?? f).clamp(0.0, f);
    final boostF = (f - baseF).clamp(0.0, 1.0);

    return _hudPopIn(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            width: 60,
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.40),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.40),
                  blurRadius: 22,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  boost ? '$value%' : '$value',
                  style: TextStyle(
                    color: boost ? boostB : Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (boost) ...[
                  const SizedBox(height: 2),
                  Text(
                    _t('volume_boost_badge'),
                    style: TextStyle(
                      color: accent,
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Container(
                  width: trackW,
                  height: trackH,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(trackW),
                  ),
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    clipBehavior: Clip.none,
                    children: [
                      // ---- 100% gate tick ----
                      if (gate != null)
                        Positioned(
                          bottom: trackH * gate.clamp(0.0, 1.0),
                          child: Container(
                            width: trackW,
                            height: 2,
                            color: Colors.white.withValues(alpha: 0.55),
                          ),
                        ),

                      // ---- device volume / brightness segment ----
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        curve: Curves.easeOutCubic,
                        width: trackW,
                        height: trackH * baseF,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [baseA, baseB],
                          ),
                          borderRadius: BorderRadius.circular(trackW),
                          boxShadow: [
                            BoxShadow(
                              color: baseA.withValues(alpha: 0.5),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                      ),

                      // ---- boost segment: continues from the gate ----
                      if (boostF > 0)
                        Positioned(
                          bottom: trackH * baseF,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 120),
                            curve: Curves.easeOutCubic,
                            width: trackW,
                            height: trackH * boostF,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                colors: [boostA, boostB],
                              ),
                              borderRadius: BorderRadius.circular(trackW),
                              boxShadow: [
                                BoxShadow(
                                  color: boostA.withValues(alpha: 0.6),
                                  blurRadius: 12,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Icon(icon, color: boost ? boostB : Colors.white, size: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // =================== BUILD (UI SAME) =====================
  @override
  Widget build(BuildContext context) {
    _lang = context.watch<LocaleProvider>().locale.languageCode;
    final bool isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;

    // Landscape uses fixed logical sizes: ScreenUtil's .sp follows the long
    // landscape width, which is why these had been cut to 22.sp / 15.sp and
    // came out far smaller than in portrait.
    final playSize = isLandscape ? 44.0 : 45.sp;
    final sideSize = isLandscape ? 26.0 : 28.sp;
    final bottomPadding = isLandscape ? 0.sp : 40.sp;

    final maxMs = _totalDuration.inMilliseconds;
    final safeMax = (maxMs <= 0 ? 1 : maxMs);
    final posMs = _currentPosition.inMilliseconds.clamp(0, safeMax);

    // ✅ Volume meter geometry — ONE scale for device + boost.
    final double volScale = _boostReady ? _maxBoost : 100.0;
    final double volTotal = _isBoosting ? _volumeBoost : _systemVolume;

    final String appBarTitle =
    _hasLocalList
        ? (widget.videos[_currentIndex].title ?? '')
        : (_hasUrl ? widget.initialUrl!.trim() : _t('player_streaming_title'));

    // ✅ Transform wrapper for pinch-to-zoom
    final videoWidget = Transform(
      alignment: Alignment.center,
      transform: Matrix4.identity()
        ..translateByDouble(_videoOffset.dx, _videoOffset.dy, 0, 1)
        ..scaleByDouble(_videoScale, _videoScale, _videoScale, 1),
      // A picked filter blends in over ~half a second instead of snapping,
      // so the change is seen happening.
      child: TweenAnimationBuilder<List<double>>(
        tween: _MatrixTween(
          end: _matrixCache.putIfAbsent(
            _selectedFilter,
            () => _getColorMatrix(_selectedFilter, hdrIntensity: 0.8),
          ),
        ),
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOut,
        builder: (context, matrix, child) => Stack(
          fit: StackFit.expand,
          children: [
            ColorFiltered(
              colorFilter: ColorFilter.matrix(matrix),
              child: child,
            ),
            // Light sweep across the picture on each filter pick.
            FilterSweep(trigger: _filterSweep),
          ],
        ),
        // Mirror flips the picture only: subtitles are drawn by the separate
        // SubtitleView in the stack, so their text never reads backwards (and
        // pinch-zoom doesn't blow them up either).
        child: Transform.flip(
          flipX: _extras.mirrored,
          child: Video(
            controller: _controller,
            fit:
            _resizeMode == VideoResizeMode.fit
                ? BoxFit.contain // whole frame, letterboxed
                : _resizeMode == VideoResizeMode.fill
                ? BoxFit.cover // fill screen, keep aspect, crop overflow
                : _resizeMode == VideoResizeMode.zoom
                ? BoxFit.fitWidth // zoom to width, crop top/bottom
                : BoxFit.fill, // stretch: distort to exactly fill screen
            controls: null,
            subtitleViewConfiguration:
                const SubtitleViewConfiguration(visible: false),
          ),
        ),
      ),
    );
    // `WillPopScope` is never invoked once the manifest sets
    // android:enableOnBackInvokedCallback="true" (Android 13+ predictive back),
    // so the PiP hand-off silently stopped working. `PopScope` is the API that
    // works with the new back dispatcher.
    // TV: one focus node over the whole player takes the remote's keys
    // (see _onTvKey); on a phone it never takes focus and passes keys on.
    return Focus(
      focusNode: _tvRoot,
      autofocus: TvMode.isTv,
      canRequestFocus: TvMode.isTv,
      onKeyEvent: _onTvKey,
      child: _tvHover(SleepLayer(
      watch: _sleep,
      lang: _lang,
      child: Stack(fit: StackFit.expand, children: [PopScope(
      // A video opened with "Open with" holds the system back once, so
      // returning into the app can carry the same exit interstitial as the
      // top bar's back button.
      // TV: Back first hides the controls, then leaves.
      canPop: (!widget.openedFromOtherApp || _exitAdHandled) &&
          !(TvMode.isTv && ((_controlsVisible && !_isLocked) || _tvNext.index != null)),
      onPopInvokedWithResult: (didPop, _) {
        // TV: Back first cancels the next-episode card.
        if (!didPop && TvMode.isTv && _tvNext.index != null) {
          _tvNext.cancel();
          _tvRoot.requestFocus();
          return;
        }
        if (!didPop && TvMode.isTv && _controlsVisible && !_isLocked) {
          _tvHideControls();
          return;
        }
        if (!didPop) {
          if (!widget.openedFromOtherApp || _exitAdHandled || _exitAdRunning) return;
          _exitAdRunning = true;
          _player.pause();
          InterstitialManager.instance.showIfEligible(
            ignoreActionCount: true,
            onDone: () {
              if (!mounted) return;
              ScreenBrightness()
                  .resetApplicationScreenBrightness()
                  .catchError((Object _) {});
              setState(() => _exitAdHandled = true);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) Navigator.pop(context);
              });
            },
          );
          return;
        }
        // Only hand over to PiP for local playlists; URL streams have no queue.
        // if (_hasLocalList) _moveToFloating();
      },
      // While the video is on a TV the phone shows only the cast controls —
      // outside the gesture layer, so a swipe cannot seek, or change the
      // brightness or volume of, the paused local player underneath.
      child: _casting
          ? Scaffold(
              backgroundColor: Colors.black,
              body: CastingPanel(
                lang: _lang,
                title: appBarTitle,
                onStop: _stopCasting,
              ),
            )
          : GestureDetector(
        behavior: HitTestBehavior.translucent,

        // ✅ Scale engine (1 finger = pan, 2 finger = zoom)
        onScaleStart: _onScaleStart,
        onScaleUpdate: _onScaleUpdate,
        onScaleEnd: _onScaleEnd,

        onTapUp: (d) => _onScreenTapAt(d.globalPosition),
        onDoubleTapDown: _onDoubleTapDown,

        // Hold for 2×: plays fast while the finger stays down.
        onLongPressStart: (_) => _startHold2x(),
        onLongPressEnd: (_) => _endHold2x(),

        child: Scaffold(
          backgroundColor: Colors.black,
          body:
          _isLoading
              ? const Center(
            child: CupertinoActivityIndicator(
              radius: 25,
              color: Colors.white,
              animating: true,
            ),
          )
              : Stack(
            children: [
              Positioned.fill(child: videoWidget),

              // Eye Comfort: warm layer over the picture (and its Filter /
              // HDR), under subtitles and controls. Screen only.
              const Positioned.fill(child: EyeComfortTint()),

              // Subtitles, outside the video's mirror / zoom transform.
              // Learning Mode shows the line itself, as tappable words.
              if (!_learningOn)
              Positioned.fill(
                child: IgnorePointer(
                  child: SubtitleView(
                    controller: _controller,
                    // TV: size and colour from TV Settings.
                    configuration: TvMode.isTv ? tvSubtitleConfig() : const SubtitleViewConfiguration(
                      style: TextStyle(
                        height: 1.3,
                        fontSize: 30,
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        shadows: [
                          Shadow(blurRadius: 4, color: Colors.black),
                          Shadow(blurRadius: 10, color: Colors.black87),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // subtle vignette (same)
              IgnorePointer(
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: RadialGradient(
                      radius: 1.0,
                      colors: [
                        Color(0x00000000),
                        Color(0x22000000),
                      ],
                      stops: [0.65, 1.0],
                    ),
                  ),
                ),
              ),

              // ✅ Center tap zone — single tap toggles play/pause.
              //    `HitTestBehavior.opaque` keeps the tap here instead of
              //    letting it fall through to `_onScreenTap` (controls
              //    show/hide). Pan / pinch still reach the parent detector, so
              //    seek, brightness, volume and zoom behave exactly as before.
              //    The icon is only built while paused.
              if (!_isLocked)
                Center(
                  child: SizedBox(
                    width: MediaQuery.of(context).size.width * 0.32,
                    height: MediaQuery.of(context).size.height * 0.28,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _togglePlayPause,
                      // Swallow the double tap so the center never triggers the
                      // ±10 s skip.
                      onDoubleTap: () {},
                      child: globalPlayPause.isPlaying
                          ? const SizedBox.expand()
                          : Center(
                        child: IgnorePointer(
                          child: Icon(
                            Icons.play_circle_fill,
                            color: Colors.white,
                            size: playSize + 30,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // ✅ Center seek overlay
              if (_showSeekOverlay)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Center(
                      child: _hudPopIn(
                        child: _hudPill(
                          icon: _seekOverlayText.startsWith('-')
                              ? Icons.fast_rewind_rounded
                              : Icons.fast_forward_rounded,
                          text: _seekOverlayText,
                          accent: ColorSelect.maineColor,
                          fontSize: 20,
                        ),
                      ),
                    ),
                  ),
                ),

              // Hold-for-2× badge, while the long press lasts.
              if (_holding2x)
                Positioned(
                  top: isLandscape ? 24 : 110,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Center(
                      child: _hudPopIn(
                        child: _hudPill(
                          icon: Icons.fast_forward_rounded,
                          text: '2×',
                          accent: VxColors.accent,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ),
                ),

              // ✅ Zoom level badge
              if (_showZoomBadge)
                Positioned(
                  top: 70,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Center(
                      child: _hudPopIn(
                        child: _hudPill(
                          icon: Icons.zoom_in_rounded,
                          text: "${(_videoScale * 100).round()}%",
                          accent: ColorSelect.maineColor,
                        ),
                      ),
                    ),
                  ),
                ),

              // ✅ Seek bubble (time preview) — sits just below the top badges
              if (_showSeekBubble)
                Positioned(
                  top: 120,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Center(
                      child: _hudPopIn(
                        child: _hudPill(
                          icon: Icons.schedule_rounded,
                          text:
                          "${_formatDuration(_bubblePos)}  /  ${_formatDuration(_totalDuration)}",
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ),

              // brightness overlay
              if (_showBrightnessOverlay)
                Align(
                  alignment: const Alignment(-0.85, 0),
                  child: IgnorePointer(
                    child: _hudMeter(
                      icon: _brightness > 0.5
                          ? Icons.brightness_high_rounded
                          : Icons.brightness_low_rounded,
                      fraction: _brightness,
                      value: (_brightness * 100).round(),
                    ),
                  ),
                ),

              // ✅ volume overlay (boost-aware, continuous fill)
              if (_showVolumeOverlay)
                Align(
                  alignment: const Alignment(0.85, 0),
                  child: IgnorePointer(
                    child: _hudMeter(
                      icon: _isBoosting
                          ? Icons.graphic_eq_rounded
                          : _systemVolume <= 0
                          ? Icons.volume_off_rounded
                          : _systemVolume < 50
                          ? Icons.volume_down_rounded
                          : Icons.volume_up_rounded,
                      fraction: volTotal / volScale,
                      baseFraction: _systemVolume / volScale,
                      gate: _boostReady ? 100 / volScale : null,
                      value: volTotal.round(),
                      boost: _isBoosting,
                    ),
                  ),
                ),

              // While HDR is on: time left, top-left. Slides below the top
              // bar while the controls are up so it never covers it.
              if (_adFilters.contains(_selectedFilter))
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  left: 12,
                  top: _controlsVisible && !_isLocked
                      ? (isLandscape ? 0.0 : 40.sp) + 56 + 18
                      : MediaQuery.of(context).padding.top + 12,
                  child: HdrTimerChip(left: _hdrLeft),
                ),

              // HDR on/off confirmation — small, centred, and the picture
              // stays visible behind it. See HdrStatusBadge.
              Positioned.fill(
                child: HdrStatusBadge(
                  visible: _showHdrOverlay,
                  on: _hdrOn,
                  title: _t(_hdrOn ? 'player_hdr_on' : 'player_hdr_off'),
                  subtitle: _hdrBadgeSubtitle,
                ),
              ),

              // lock overlay — fades out after a few seconds. Once hidden it
              // ignores pointers, so a tap falls through to `_onScreenTap`,
              // which brings it back.
              if (_isLocked)
                Center(
                  child: IgnorePointer(
                    ignoring: !_lockIconVisible,
                    child: AnimatedOpacity(
                      opacity: _lockIconVisible ? 1 : 0,
                      duration: const Duration(milliseconds: 250),
                      child: GestureDetector(
                        onTap: _toggleLock,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.lock,
                            color: Colors.green,
                            size: 60,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // The old overlay here was a 3-slider "equalizer" that only
              // scaled master volume, and it was permanently hidden behind a
              // `final bool = false`. The real one is the shared equalizer
              // sheet, opened from the controls bar.

              // ✅ controls
              if (!_isLocked && _controlsVisible)
                Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      color: Colors.black.withValues(alpha:0.4),
                      child: Padding(
                        padding: EdgeInsets.only(
                          top: isLandscape ? 0.sp : 40.sp,
                        ),
                        child:
                        // Kids Mode: just back + title (no menu, cast or playlist).
                        _hasLocalList && !widget.kidsMode
                            ? CustomVideoAppBar(
                          // Only the top bar shows the cleaned name; cast,
                          // lists and the notification keep the file name.
                          title: cleanTitle(appBarTitle),
                          onBackPressed: () {
                            // A TV is always landscape: back always leaves.
                            if (isLandscape && !TvMode.isTv) {
                              SystemChrome.setPreferredOrientations(
                                [
                                  DeviceOrientation.portraitUp,
                                  DeviceOrientation
                                      .portraitDown,
                                ],
                              );
                              SystemChrome.setEnabledSystemUIMode(
                                SystemUiMode.manual,
                                overlays:
                                SystemUiOverlay.values,
                              );
                            } else {
                              // Paused first: an interstitial must not play
                              // over the video's own audio.
                              _player.pause();
                              InterstitialManager.instance.showIfEligible(
                                ignoreActionCount: widget.openedFromOtherApp,
                                onDone: () {
                                  if (!mounted) return;
                                  ScreenBrightness()
                                      .resetApplicationScreenBrightness()
                                      .catchError((Object _) {});
                                  Navigator.pop(context);
                                },
                              );
                            }
                          },
                          currentIndex: _currentIndex,
                          onVideoSelected: (index) async {
                            if (index == _currentIndex) {
                              if (!_player.state.playing) {
                                await _player.play();
                              }
                              return;
                            }

                            setState(() {
                              _currentIndex = index;
                            });

                            await _player.stop();
                            await _loadVideo();
                          },
                          isLandscape: isLandscape,
                          videos: widget.videos,
                          onBackPressedMore: openControlsSheetSmart,
                          onCast: () => _openCast(appBarTitle),
                          extraAction: AudioLanguageButton(
                            player: _player,
                            size: isLandscape ? 34 : 40,
                            onTap: () => showAudioLanguageSheet(context,
                                player: _player, videoKey: _resumeKey, toast: _toast),
                          ),
                        )
                            : Container(
                          child: _StreamTopBar(
                            title: widget.kidsMode ? cleanTitle(appBarTitle) : appBarTitle,
                            onCast: widget.kidsMode ? null : () => _openCast(appBarTitle),
                            onBack: () {
                              // Paused first, as above.
                              _player.pause();
                              InterstitialManager.instance.showIfEligible(
                                ignoreActionCount: widget.openedFromOtherApp,
                                onDone: () {
                                  if (!mounted) return;
                                  ScreenBrightness()
                                      .resetApplicationScreenBrightness()
                                      .catchError((Object _) {});
                                  Navigator.pop(context);
                                },
                              );
                            },
                          ),
                        ),
                      ),
                    ),

                    Column(
                      children: [
                        // Side tools (screenshot, rotate, audio, filters, HDR,
                        // volume boost, speed, PiP): not in Kids Mode.
                        if (!widget.kidsMode)
                        Stack(
                          children: [
                            Align(
                              alignment: Alignment.bottomLeft,
                              child: Column(
                                children: [
                                  if (tvShowPlayerButton)
                                  IconButton(
                                    icon: const Icon(Icons.camera_alt),
                                    color: Colors.white,
                                    onPressed: _takeScreenshot,
                                  ),
                                  if (tvShowPlayerButton)
                                  IconButton(
                                    icon: const Icon(
                                      Icons.screen_rotation,
                                    ),
                                    color: Colors.white,
                                    onPressed: _toggleOrientation,
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.headphones),
                                    color:
                                    _audioOnly
                                        ? Colors.greenAccent
                                        : Colors.white,
                                    onPressed: _toggleAudioOnly,
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.color_lens),
                                    color: Colors.white,
                                    onPressed: () {
                                      _openFilters();
                                    },
                                  ),
                                ],
                              ),
                            ),
                            Align(
                              alignment: Alignment.bottomRight,
                              child: Column(
                                children: [
                                  IconButton(
                                    icon: const Icon(
                                      Icons.hdr_auto_select_sharp,
                                      size: 30,
                                    ),
                                    color:
                                    _selectedFilter == 'hdr'
                                        ? Colors.pink
                                        : Colors.grey,
                                    onPressed: toggleHdr,
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.volume_up),
                                    color: Colors.white,
                                    onPressed: _openVolumeDialog,
                                  ),

                                  IconButton(
                                    icon: const Icon(Icons.speed),
                                    color: Colors.white,
                                    onPressed: _openSpeedDialog,
                                  ),
                                  // The floating window is a phone thing.
                                  if (tvShowPlayerButton)
                                  IconButton(
                                    icon: const Icon(
                                      Icons.picture_in_picture_alt,
                                    ),
                                    color: Colors.white,
                                    onPressed:
                                    _hasLocalList
                                        ? () {
                                      if (TvMode.isTv) {
                                        tvNotOnTv(context);
                                        return;
                                      }
                                      _moveToFloating();
                                      Navigator.pop(context);
                                    }
                                        : null, // ✅ disable for URL mode
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),

                        Row(
                          children: [
                            Text(
                              _formatDuration(_currentPosition),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(width: 1),
                            Expanded(
                              // TV: one remote stop, ◀ ▶ seek.
                              child: TvSeekBar(
                              onSeek: (s) {
                                unawaited(_seekBy(Duration(seconds: s)));
                                _tvShowControls();
                              },
                              child: Stack(children: [
                              // Intro part of the seek bar, light yellow.
                              Positioned.fill(
                                child: IntroSeekBand(
                                  assetId: widget.seriesMode && _hasLocalList ? _resumeKey : null,
                                  total: _totalDuration,
                                ),
                              ),
                              // TV: ◀ ▶ on the video seek; a focused slider
                              // would trap ▲ ▼ and nudge the position instead.
                              ExcludeFocus(
                                excluding: TvMode.isTv,
                                child: Slider(
                                value:
                                posMs.clamp(0, safeMax).toDouble(),
                                min: 0.0,
                                max: safeMax.toDouble(),
                                activeColor: Colors.green,
                                inactiveColor: Colors.white54,

                                onChangeStart: (_) {
                                  _isSeeking = true;
                                },

                                onChanged: (value) {
                                  if (!_isSeeking) return;
                                  setState(() {
                                    _bubblePos = Duration(
                                      milliseconds: value.round(),
                                    );
                                    _currentPosition = _bubblePos;
                                  });
                                },

                                onChangeEnd: (value) {
                                  final newPos = Duration(
                                    milliseconds: value.round(),
                                  );
                                  _player.seek(newPos);

                                  setState(() {
                                    _currentPosition = newPos;
                                    _bubblePos = newPos;
                                    _isSeeking = false;
                                  });
                                },
                              ),
                              ),
                              ]),
                              ),
                            ),
                            const SizedBox(width: 1),
                            Text(
                              _formatDuration(_totalDuration),
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),

                        // TV: ◀ ▶ stay in this row.
                        TvKeepRow(
                          onActivity: _startHideTimer,
                          child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // Touch lock (on a TV a press says it does not work there).
                            if (!widget.kidsMode && tvShowPlayerButton)
                            IconButton(
                              icon: const Icon(Icons.lock_open),
                              color: Colors.white,
                              // Sized with the rest of the row; it used the
                              // 24px default and looked out of place.
                              iconSize: sideSize,
                              onPressed: _toggleLock,
                            ),
                            if (!widget.kidsMode)
                            IconButton(
                              icon: const Icon(Icons.skip_previous),
                              color: Colors.white,
                              iconSize: sideSize + 4,
                              // Dimmed with nothing to go back to (a single
                              // video), instead of looking live and doing
                              // nothing.
                              onPressed: _canPrev ? _playPrevious : null,
                              disabledColor: Colors.white24,
                            ),
                            IconButton(
                              icon: Icon(_seekIcon(back: true)),
                              color: Colors.white,
                              iconSize: sideSize + 4,
                              onPressed: () => _seekBy(Duration(
                                seconds: -VideoPlayerPrefs.instance.seekSeconds.value,
                              )),
                            ),
                            IconButton(
                              focusNode: _tvPlayNode,
                              icon: Icon(
                                globalPlayPause.isPlaying
                                    ? Icons.pause_circle_filled
                                    : Icons.play_circle_fill,
                              ),
                              color: Colors.white,
                              iconSize: playSize + 8,
                              onPressed: _togglePlayPause,
                            ),
                            IconButton(
                              icon: Icon(_seekIcon(back: false)),
                              color: Colors.white,
                              iconSize: sideSize + 4,
                              onPressed: () => _seekBy(Duration(
                                seconds: VideoPlayerPrefs.instance.seekSeconds.value,
                              )),
                            ),
                            if (!widget.kidsMode)
                            IconButton(
                              icon: const Icon(Icons.skip_next),
                              color: Colors.white,
                              iconSize: sideSize + 4,
                              onPressed: _canNext ? _playNext : null,
                              disabledColor: Colors.white24,
                            ),
                            if (widget.kidsMode)
                              IconButton(
                                icon: const Icon(Icons.fullscreen_rounded),
                                color: Colors.white,
                                iconSize: sideSize + 4,
                                onPressed: _toggleOrientation,
                              )
                            else
                            IconButton(
                              icon: Icon(
                                _resizeMode == VideoResizeMode.fit
                                    ? Icons.fit_screen
                                    : _resizeMode ==
                                    VideoResizeMode.fill
                                    ? Icons.crop
                                    : Icons.zoom_in_map,
                              ),
                              color: Colors.white,
                              iconSize: sideSize,
                              onPressed: _toggleResizeMode,
                            ),
                          ],
                        ),
                        ),
                        SizedBox(height: bottomPadding),
                      ],
                    ),
                  ],
                ),

              // Learning Mode strip: always up while it is on, lifted above the
              // bottom controls when they show.
              // Portrait: the empty band above the video, so it never sits on
              // the controls or moves when they show. Landscape: above the
              // bottom bar.
              if (_learningOn && !_isLocked)
                _learningStrip(isLandscape),

              // Air Gesture: "on" chip and the pill after each gesture
              // (never on a TV).
              if (!TvMode.isTv)
              Positioned.fill(
                child: AirGestureOverlay(
                  // Not over the Learning strip's buttons while the top bar shows.
                  showChip: !_isLocked && !(_learningOn && _controlsVisible),
                  chipTop: _controlsVisible
                      ? (isLandscape ? 60.0 : 40.sp + 60)
                      : (isLandscape ? 12.0 : 40.sp),
                ),
              ),

              // Series: next episode in 5 s, over everything.
              if (_nextEpisodeIndex != null)
                Positioned(
                  right: 16,
                  left: isLandscape ? null : 16,
                  bottom: isLandscape ? 24 : 140,
                  child: Center(
                    child: Builder(builder: (context) {
                      final i = _nextEpisodeIndex!;
                      final info = _episodeAt(i);
                      final asset = widget.videos[i];
                      return NextEpisodeCard(
                        key: ValueKey('next-$i'),
                        asset: asset,
                        code: info?.code ?? (asset.title ?? ''),
                        series: info?.series ?? '',
                        title: FeatureStrings.t(_lang, 'series_next_title'),
                        playNowLabel: FeatureStrings.t(_lang, 'series_play_now'),
                        cancelLabel: FeatureStrings.t(_lang, 'common_cancel'),
                        countdownLabel: FeatureStrings.t(_lang, 'series_next_in'),
                        onPlay: _playNextEpisodeNow,
                        onCancel: () {
                          setState(() {
                            _nextEpisodeIndex = null;
                            _controlsVisible = true;
                          });
                        },
                      );
                    }),
                  ),
                ),
              // TV: "Next episode in N s" before the end, focused.
              if (TvMode.isTv && _tvNext.index != null && _tvNext.index! < widget.videos.length)
                Positioned(
                  right: 24,
                  bottom: _controlsVisible ? 120 : 32,
                  child: TvNextUpCard(
                    title: cleanTitle(widget.videos[_tvNext.index!].title ?? ''),
                    seconds: _tvNext.secondsLeft,
                    onPlay: () {
                      final next = _tvNext.index;
                      _tvNext.reset();
                      if (next != null) unawaited(_playIndex(next));
                    },
                  ),
                ),

              // Eye Comfort's warmth panel, above the controls so it can be
              // touched (hidden unless just turned on).
              const EyeComfortPanel(),
            ],
          ),
        ),
      ),
    ),
      // Skip Intro (Series Mode episodes only).
      SkipIntroLayer(
        player: _player,
        assetId: widget.seriesMode && _hasLocalList ? _resumeKey : null,
        controlsVisible: _controlsVisible,
        lang: _lang,
      ),
      ]))));
  }

  // helpers
  /// `MM:SS`, or `H:MM:SS` once the clip runs past an hour.
  ///
  /// The old version only emitted `MM:SS` using `inMinutes.remainder(60)`, so
  /// hours were silently dropped: a 1:20:15 film displayed as "20:15" and a
  /// 2:00:00 one as "00:00".
  String _formatDuration(Duration d) {
    final negative = d.isNegative;
    final abs = negative ? -d : d;

    final hours = abs.inHours;
    final minutes = abs.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = abs.inSeconds.remainder(60).toString().padLeft(2, '0');

    final text = hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
    return negative ? '-$text' : text;
  }

  Future<void> _togglePlayPause() async {
    try {
      await (_player.state.playing ? _player.pause() : _player.play());
    } catch (_) {
      // Transient native-player state; nothing else to do about it here.
    }
  }

  Future<void> _seekBy(Duration offset) async {
    final duration = _player.state.duration;
    final maxMs = duration.inMilliseconds;

    var targetMs = (_currentPosition + offset).inMilliseconds;
    // clamp only if we know the duration; else just guard against negative
    if (maxMs > 0) {
      targetMs = targetMs.clamp(0, maxMs);
    } else if (targetMs < 0) {
      targetMs = 0;
    }

    final newPos = Duration(milliseconds: targetMs);
    await _player.seek(newPos);

    if (!mounted) return;
    setState(() {
      _currentPosition = newPos;
      _bubblePos = newPos;
    });
  }
}

/// ✅ Simple top bar for URL streaming mode (when videos list is empty)
class _StreamTopBar extends StatelessWidget {
  final String title;
  final VoidCallback onBack;

  /// Opens the Chromecast picker. Null hides the button.
  final VoidCallback? onCast;

  const _StreamTopBar({required this.title, required this.onBack, this.onCast});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 0),
      child: Row(
        children: [
          Card(
            color: Colors.white10,

            child: IconButton(
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back, color: Colors.white),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (onCast != null)
            Card(
              color: Colors.white10,
              child: IconButton(
                onPressed: onCast,
                icon: const Icon(Icons.cast_rounded, color: Colors.white),
              ),
            ),
        ],
      ),
    );
  }
}
/// Blends one 4x5 colour matrix into another, entry by entry — what lets a
/// newly picked filter fade in over the old one.
class _MatrixTween extends Tween<List<double>> {
  _MatrixTween({required List<double> end}) : super(end: end);

  @override
  List<double> lerp(double t) {
    final from = begin ?? end!;
    final to = end!;
    return List<double>.generate(
      to.length,
      (i) => from[i] + (to[i] - from[i]) * t,
      growable: false,
    );
  }
}

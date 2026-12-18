import 'dart:math' as math;
import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';
import 'package:on_audio_query_forked/on_audio_query.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../NotifyListeners/LanguageProvider/music_strings.dart';
import '../../Utils/app_palette.dart';
import 'package:videoplayer/ads/ads_manager.dart';
import '../../features/equalizer/audio_effects_service.dart';
import '../../features/equalizer/domain/eq_models.dart';
import '../../features/equalizer/presentation/equalizer_sheet.dart';
import '../AUDIOCONTROLLER/global_audio_controller.dart';
import '../MusicLibrary/music_library_store.dart';
import '../MusicUi/music_ui.dart';
import '../MusicUi/player_heroes.dart';
import '../MusicUi/player_sheets.dart';
import '../MusicUi/player_themes.dart';
import '../Queue/queue_screen.dart';
import '../../NotifyListeners/LanguageProvider/feature_strings.dart';
import '../../features/air_gesture/air_gesture_service.dart';
import '../../features/air_gesture/air_gesture_ui.dart';
import '../../features/ringtone/ringtone_cutter_page.dart';
import '../../features/themes/app_theme.dart';
import '../../features/themes/app_theme_controller.dart';
import '../../features/themes/theme_effects.dart';

class PositionData {
  final Duration position;
  final Duration duration;
  PositionData(this.position, this.duration);
}

class FullPlayerScreen extends StatefulWidget {
  const FullPlayerScreen({super.key});

  @override
  State<FullPlayerScreen> createState() => _FullPlayerScreenState();
}

class _FullPlayerScreenState extends State<FullPlayerScreen> {
  bool _isDragging = false;
  double? _dragValueMs;

  Future<void> _launchGoogleSearch(String query) async {
    final url = Uri.parse('https://www.google.com/search?q=${Uri.encodeQueryComponent(query)}');
    AdsManager.skipNextAppOpen();
    if (await canLaunchUrl(url)) await launchUrl(url);
  }

  void _openQueue(BuildContext context, GlobalAudioController audio) {
    Navigator.push(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: 'MusicQueueScreen'),
        builder: (_) => QueueScreen(
          onMore: (item, index) =>
              _openSongOptions(context, audio, item, true, index),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // Also drops an ad-unlocked theme whose 24 hours ran out.
    PlayerThemeStore.instance.enforce();
    // Air Gesture works while this screen is open.
    _airDetach = AirGestureService.instance.attach(AirGestureHandler(
      onAction: _onAirAction,
      onResume: () async => GlobalAudioController().play(),
    ));
  }

  VoidCallback? _airDetach;

  @override
  void dispose() {
    _airDetach?.call();
    super.dispose();
  }

  Future<void> _onAirAction(AirAction a) async {
    final audio = GlobalAudioController();
    try {
      switch (a) {
        case AirAction.playPause:
          audio.player.playing ? audio.pause() : audio.play();
        case AirAction.pause:
          audio.pause();
        case AirAction.next:
          audio.next();
        case AirAction.previous:
          audio.previous();
        case AirAction.back10:
          await audio.seekBackward();
        case AirAction.forward10:
          await audio.seekForward();
        case AirAction.none:
          break;
      }
    } catch (_) {}
  }

  /// The selected player theme's colours; set at the top of [build] and read
  /// by the section builders below.
  MusicPalette _p = MusicPalette.standard;
  PlayerLayout _layout = PlayerLayout.vinyl;

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    final audio = GlobalAudioController();
    final lang = context.watch<LocaleProvider>().locale.languageCode;

    return ValueListenableBuilder<String>(
      valueListenable: PlayerThemeStore.instance.selected,
      builder: (context, themeId, _) {
        final theme = PlayerThemes.byId(themeId);
        _p = theme.build();
        _layout = theme.layout;
        return MusicPaletteScope(
          palette: _p,
          child: StreamBuilder<MediaItem?>(
            stream: audio.handler.mediaItem,
            builder: (context, snapshot) {
              final mediaItem = snapshot.data;
              if (mediaItem == null) {
                return Scaffold(
                  backgroundColor: _p.background,
                  body: Center(child: CircularProgressIndicator(color: _p.accent)),
                );
              }

              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: _p.overlay,
                child: Scaffold(
                  backgroundColor: _p.background,
                  body: Stack(
                    children: [
                      Positioned.fill(
                        child: _layout == PlayerLayout.immersive
                            ? ImmersiveBackground(songId: int.tryParse(mediaItem.id))
                            : const MusicBackdrop(),
                      ),
                      // New music themes: a light background animation.
                      Positioned.fill(
                        child: theme.effect != ThemeEffect.none &&
                                AppThemeController.instance.effectsAllowed
                            ? ThemeEffectLayer(effect: theme.effect, color: _p.accent)
                            : const SizedBox.shrink(),
                      ),
                      SafeArea(
                        child: Column(
                          children: [
                            _header(context, audio, mediaItem, lang),
                            Expanded(child: _hero(audio, mediaItem)),
                            _titleRow(context, audio, mediaItem, lang),
                            const SizedBox(height: 6),
                            _seekBar(audio),
                            _controls(audio),
                            _actionsCard(context, audio, mediaItem, lang),
                          ],
                        ),
                      ),
                      // Air Gesture "on" chip and the pill after each gesture.
                      Positioned.fill(
                        child: AirGestureOverlay(
                          showChip: true,
                          chipTop: MediaQuery.of(context).padding.top + 64,
                        ),
                      ),
                    ],
                  ),
                  // Native first (banner, then house ad as fallbacks); the top
                  // gap keeps it off the "Up next" bar above (accidental-click
                  // policy).
                  bottomNavigationBar: const MusicNativeAdBar(),
                ),
              );
            },
          ),
        );
      },
    );
  }

  // ---------------- Header ----------------
  Widget _header(BuildContext context, GlobalAudioController audio,
      MediaItem mediaItem, String lang) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          MusicSquareButton(
            icon: Icons.keyboard_arrow_down_rounded,
            onTap: () => Navigator.pop(context),
          ),
          Expanded(
            child: Column(
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MusicBarsMark(color: _p.accent),
                    const SizedBox(width: 4),
                    Text(
                      MusicStrings.t(lang, 'music_playing_from'),
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        color: _p.muted,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ),
                ValueListenableBuilder<String>(
                  valueListenable: audio.queueSource,
                  builder: (_, source, __) => Text(
                    source.isEmpty ? MusicStrings.t(lang, 'music_library') : source,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      color: _p.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          MusicSquareButton(
            icon: Icons.palette_outlined,
            onTap: () => showPlayerThemeSheet(context),
          ),
          const SizedBox(width: 8),
          MusicSquareButton(
            icon: Icons.share_outlined,
            onTap: () => shareMediaItem(mediaItem),
          ),
        ],
      ),
    );
  }

  // ---------------- Hero (record, cover, ring, cassette, CD) ----------------
  Widget _hero(GlobalAudioController audio, MediaItem mediaItem) {
    final songId = int.tryParse(mediaItem.id);

    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(constraints.maxWidth - 40, constraints.maxHeight - 12);
        if (side <= 40) return const SizedBox.shrink();

        final hero = StreamBuilder<bool>(
          stream: audio.player.playingStream,
          builder: (context, s) {
            final playing = s.data ?? audio.player.playing;
            switch (_layout) {
              case PlayerLayout.vinyl:
                return SizedBox.square(
                  dimension: side,
                  child: Stack(
                    children: [
                      Center(
                        child: VinylDisc(size: side * 0.86, playing: playing, songId: songId),
                      ),
                      Positioned.fill(child: Tonearm(size: side, playing: playing)),
                    ],
                  ),
                );
              case PlayerLayout.cover:
                return CoverHero(size: side * 0.9, playing: playing, songId: songId);
              case PlayerLayout.immersive:
                return CoverHero(size: side * 0.84, playing: playing, songId: songId, glass: true);
              case PlayerLayout.cd:
                return CdHero(size: side, playing: playing, songId: songId);
              case PlayerLayout.ring:
                return _withProgress(audio, (progress, duration) => RingHero(
                      size: side,
                      playing: playing,
                      songId: songId,
                      progress: progress,
                      onSeek: (f) => audio.handler.seek(duration * f),
                    ));
              case PlayerLayout.cassette:
                return _withProgress(audio, (progress, _) => CassetteHero(
                      width: math.min(constraints.maxWidth - 40, (constraints.maxHeight - 12) * 1.58),
                      playing: playing,
                      progress: progress,
                      title: mediaItem.title,
                    ));
            }
          },
        );

        // The ring takes drags for seeking, so it doesn't also swipe tracks.
        if (_layout == PlayerLayout.ring) return Center(child: hero);

        return Center(
          // Swipe to change track, like the old artwork carousel.
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              if (v < -300) audio.next();
              if (v > 300) audio.previous();
            },
            child: hero,
          ),
        );
      },
    );
  }

  /// Rebuilds [builder] with the song's progress (0–1) and length.
  Widget _withProgress(
    GlobalAudioController audio,
    Widget Function(double progress, Duration duration) builder,
  ) {
    return StreamBuilder<PositionData>(
      stream: Rx.combineLatest2<Duration, Duration?, PositionData>(
        audio.player.createPositionStream(
          minPeriod: const Duration(milliseconds: 200),
          maxPeriod: const Duration(milliseconds: 200),
        ),
        audio.player.durationStream,
        (p, d) => PositionData(p, d ?? Duration.zero),
      ),
      builder: (context, snap) {
        final pos = snap.data?.position ?? Duration.zero;
        final dur = snap.data?.duration ?? Duration.zero;
        final progress =
            dur.inMilliseconds <= 0 ? 0.0 : (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);
        return builder(progress, dur);
      },
    );
  }

  // ---------------- Title, more, favourite ----------------
  Widget _titleRow(BuildContext context, GlobalAudioController audio,
      MediaItem mediaItem, String lang) {
    final songId = int.tryParse(mediaItem.id);
    final store = MusicLibraryStore.instance;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 20, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mediaItem.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    color: _p.ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                  ),
                ),
                Text(
                  MusicFormat.artist(
                      mediaItem.artist, MusicStrings.t(lang, 'music_unknown_artist')),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: 'Poppins', color: _p.muted, fontSize: 13),
                ),
              ],
            ),
          ),
          _roundButton(
            icon: Icons.more_horiz_rounded,
            tooltip: MusicStrings.t(lang, 'music_more_options'),
            onTap: () => _openSongOptions(
                context, audio, mediaItem, true, audio.currentIndex.value),
          ),
          if (songId != null) ...[
            const SizedBox(width: 10),
            ValueListenableBuilder<Set<int>>(
              valueListenable: store.favourites,
              builder: (_, fav, __) {
                final on = fav.contains(songId);
                return _roundButton(
                  icon: on ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  tooltip: MusicStrings.t(lang, 'music_favourites'),
                  filled: on,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    store.toggleFavourite(songId);
                  },
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _roundButton({
    required IconData icon,
    required VoidCallback onTap,
    String? tooltip,
    bool filled = false,
  }) {
    return Tooltip(
      message: tooltip ?? '',
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: filled ? null : _p.card,
            gradient: filled ? _p.play : null,
            boxShadow: filled
                ? [
                    BoxShadow(
                      color: _p.accent.withValues(alpha: 0.35),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : _p.cardShadow,
          ),
          child: Icon(icon, size: 22, color: filled ? Colors.white : _p.ink),
        ),
      ),
    );
  }

  // ---------------- Seek bar ----------------
  Widget _seekBar(GlobalAudioController audio) {
    return StreamBuilder<PositionData>(
      stream: Rx.combineLatest2<Duration, Duration?, PositionData>(
        audio.player.createPositionStream(
          minPeriod: const Duration(milliseconds: 200),
          maxPeriod: const Duration(milliseconds: 200),
        ),
        audio.player.durationStream,
        (p, d) => PositionData(p, d ?? Duration.zero),
      ),
      builder: (_, snapshot) {
        final p = snapshot.data?.position ?? Duration.zero;
        final d = snapshot.data?.duration ?? Duration.zero;

        double maxMs = d.inMilliseconds.toDouble();
        if (maxMs <= 0) maxMs = 1;

        final positionMs = p.inMilliseconds.toDouble().clamp(0.0, maxMs);
        final value = _isDragging ? (_dragValueMs ?? positionMs).clamp(0.0, maxMs) : positionMs;
        final shown = Duration(milliseconds: value.toInt());
        final remaining = d - shown;

        // The ring layout seeks on the ring itself; only the times remain.
        if (_layout == PlayerLayout.ring) {
          return Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: Text(
              '${MusicFormat.duration(shown)}  /  ${MusicFormat.duration(d)}',
              style: TextStyle(
                fontFamily: 'Poppins',
                color: _p.accent,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 1,
              ),
            ),
          );
        }
        // The CD layout keeps everything thin and quiet.
        final thin = _layout == PlayerLayout.cd;

        return Column(
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: thin ? 2.5 : 5,
                trackShape: GradientSliderTrack(
                  gradient: _p.seekGradient,
                  inactive: _p.track,
                ),
                thumbColor: _p.accent,
                thumbShape: RoundSliderThumbShape(
                  enabledThumbRadius: thin ? 6 : 8,
                  elevation: thin ? 0 : 3,
                ),
                overlayColor: _p.accent.withValues(alpha: 0.16),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
              ),
              child: Slider(
                value: value,
                min: 0,
                max: maxMs,
                onChangeStart: (v) {
                  setState(() {
                    _isDragging = true;
                    _dragValueMs = v;
                  });
                },
                onChanged: (v) {
                  setState(() => _dragValueMs = v);
                },
                onChangeEnd: (v) async {
                  setState(() {
                    _isDragging = false;
                    _dragValueMs = null;
                  });
                  await audio.handler.seek(Duration(milliseconds: v.toInt()));
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _time(MusicFormat.duration(shown)),
                  _time('-${MusicFormat.duration(remaining.isNegative ? Duration.zero : remaining)}'),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Text _time(String s) => Text(
        s,
        style: TextStyle(
          fontFamily: 'Poppins',
          color: _p.muted,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      );

  // ---------------- Transport ----------------
  Widget _controls(GlobalAudioController audio) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 4, 22, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          StreamBuilder<bool>(
            stream: audio.player.shuffleModeEnabledStream,
            builder: (_, s) {
              final on = s.data ?? false;
              return IconButton(
                icon: Icon(Icons.shuffle_rounded,
                    color: on ? _p.accent : _p.muted, size: 24),
                onPressed: () async {
                  if (!on) await audio.player.shuffle();
                  await audio.player.setShuffleModeEnabled(!on);
                },
              );
            },
          ),
          // Long-press seeks 10s, standing in for the old ±10 buttons.
          _circleButton(Icons.skip_previous_rounded, audio.previous,
              onLongPress: audio.seekBackward),
          StreamBuilder<bool>(
            stream: audio.player.playingStream,
            builder: (_, s) {
              final playing = s.data ?? false;
              return GestureDetector(
                onTap: () => playing ? audio.pause() : audio.play(),
                child: _playButton(playing),
              );
            },
          ),
          _circleButton(Icons.skip_next_rounded, audio.next,
              onLongPress: audio.seekForward),
          StreamBuilder<LoopMode>(
            stream: audio.player.loopModeStream,
            builder: (_, s) {
              final mode = s.data ?? LoopMode.off;
              return IconButton(
                icon: Icon(
                  mode == LoopMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                  color: mode == LoopMode.off ? _p.muted : _p.accent,
                  size: 24,
                ),
                onPressed: () => audio.player.setLoopMode(switch (mode) {
                  LoopMode.off => LoopMode.all,
                  LoopMode.all => LoopMode.one,
                  LoopMode.one => LoopMode.off,
                }),
              );
            },
          ),
        ],
      ),
    );
  }

  /// Previous / next, styled per layout: white circles (vinyl, ring), bare
  /// icons (cover, CD), cassette-deck keys, or frosted glass (immersive).
  Widget _circleButton(IconData icon, VoidCallback onTap, {VoidCallback? onLongPress}) {
    final Widget face;
    switch (_layout) {
      case PlayerLayout.cover:
      case PlayerLayout.cd:
        face = SizedBox(
          width: 54,
          height: 54,
          child: Icon(icon, color: _p.ink, size: _layout == PlayerLayout.cd ? 30 : 36),
        );
      case PlayerLayout.cassette:
        face = Container(
          width: 58,
          height: 50,
          decoration: BoxDecoration(
            color: _p.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _p.border, width: 2),
            boxShadow: [
              BoxShadow(
                color: _p.ink.withValues(alpha: 0.18),
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Icon(icon, color: _p.ink, size: 26),
        );
      case PlayerLayout.immersive:
        face = Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
          ),
          child: Icon(icon, color: _p.ink, size: 28),
        );
      case PlayerLayout.vinyl:
      case PlayerLayout.ring:
        face = Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _p.card,
            boxShadow: _p.cardShadow,
            border: _layout == PlayerLayout.ring
                ? Border.all(color: _p.accent.withValues(alpha: 0.5))
                : null,
          ),
          child: Icon(icon, color: _p.ink, size: 28),
        );
    }
    return GestureDetector(onTap: onTap, onLongPress: onLongPress, child: face);
  }

  /// The big play / pause button, styled per layout.
  Widget _playButton(bool playing) {
    final icon = Icon(
      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
      color: _layout == PlayerLayout.cd ? _p.accent : Colors.white,
      size: 38,
    );
    final glow = [
      BoxShadow(
        color: _p.accent.withValues(alpha: 0.40),
        blurRadius: 22,
        offset: const Offset(0, 10),
      ),
    ];
    switch (_layout) {
      case PlayerLayout.cassette:
        return Container(
          width: 80,
          height: 64,
          decoration: BoxDecoration(
            gradient: _p.play,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(color: _p.accent2.withValues(alpha: 0.5), offset: const Offset(0, 5)),
            ],
          ),
          child: icon,
        );
      case PlayerLayout.cd:
        return Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: _p.accent, width: 2.5),
          ),
          child: icon,
        );
      case PlayerLayout.immersive:
        return Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.4), width: 1.5),
          ),
          child: icon,
        );
      case PlayerLayout.vinyl:
      case PlayerLayout.cover:
      case PlayerLayout.ring:
        return Container(
          width: _layout == PlayerLayout.cover ? 80 : 76,
          height: _layout == PlayerLayout.cover ? 80 : 76,
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: _p.play, boxShadow: glow),
          child: icon,
        );
    }
  }

  // ---------------- Timer / Speed / EQ / Lyrics / Volume + Up next ----------------
  Widget _actionsCard(BuildContext context, GlobalAudioController audio,
      MediaItem mediaItem, String lang) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 10),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: _p.card,
        borderRadius: BorderRadius.circular(24),
        boxShadow: _p.cardShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: ValueListenableBuilder<Duration?>(
                  valueListenable: audio.sleepRemaining,
                  builder: (context, remaining, _) {
                    final active = remaining != null && remaining > Duration.zero;
                    return _action(
                      icon: Icon(Icons.timer_outlined,
                          size: 20, color: active ? _p.accent : _p.ink),
                      label: active
                          ? formatSleepRemaining(remaining)
                          : MusicStrings.t(lang, 'music_timer'),
                      active: active,
                      onTap: () => showSleepTimerSheet(context, _p),
                    );
                  },
                ),
              ),
              Expanded(
                child: StreamBuilder<double>(
                  stream: audio.player.speedStream,
                  builder: (context, s) {
                    final speed = s.data ?? 1.0;
                    final active = speed != 1.0;
                    return _action(
                      icon: Text(
                        speedLabel(speed),
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 14,
                          height: 1.45,
                          fontWeight: FontWeight.w800,
                          color: active ? _p.accent : _p.ink,
                        ),
                      ),
                      label: MusicStrings.t(lang, 'music_speed'),
                      active: active,
                      onTap: () => showSpeedSheet(context, _p),
                    );
                  },
                ),
              ),
              // The SAME equalizer the video player uses; only the saved
              // settings differ per media type. Highlighted while the MUSIC
              // equalizer is on, so the state shows without opening the sheet.
              Expanded(
                child: Consumer<AudioEffectsService>(
                  builder: (context, effects, _) {
                    final on = effects.settingsFor(MediaType.music).enabled;
                    return _action(
                      icon: Icon(Icons.tune_rounded,
                          size: 20, color: on ? _p.accent : _p.ink),
                      label: MusicStrings.t(lang, 'music_eq'),
                      active: on,
                      onTap: () => showEqualizerSheet(context, mediaType: MediaType.music),
                    );
                  },
                ),
              ),
              Expanded(
                child: _action(
                  icon: Icon(Icons.lyrics_outlined, size: 20, color: _p.ink),
                  label: MusicStrings.t(lang, 'music_lyrics'),
                  onTap: () => _launchGoogleSearch('lyrics ${mediaItem.title}'),
                ),
              ),
              Expanded(
                child: _action(
                  icon: Icon(Icons.volume_up_outlined, size: 20, color: _p.ink),
                  label: MusicStrings.t(lang, 'music_volume'),
                  onTap: () => showVolumeSheet(context, _p),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _upNextBar(context, audio, lang),
        ],
      ),
    );
  }

  Widget _action({
    required Widget icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: active ? _p.accent.withValues(alpha: 0.10) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(height: 22, child: Center(child: icon)),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: active ? _p.accent : _p.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _upNextBar(BuildContext context, GlobalAudioController audio, String lang) {
    // sequenceState changes on every skip, reorder, shuffle and repeat change,
    // which is exactly when "next" can change.
    return StreamBuilder<SequenceState?>(
      stream: audio.player.sequenceStateStream,
      builder: (context, _) {
        final queue = audio.handler.queue.value;
        final next = audio.player.nextIndex;
        final item = next != null && next < queue.length ? queue[next] : null;

        return Material(
          color: _p.softTint,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _openQueue(context, audio),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
              child: Row(
                children: [
                  MusicSongThumb(songId: int.tryParse(item?.id ?? '') ?? 0, size: 26),
                  const SizedBox(width: 10),
                  Text(
                    MusicStrings.t(lang, 'music_up_next_caps'),
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      color: _p.accent,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item?.title ?? MusicStrings.t(lang, 'music_queue_empty'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        color: _p.ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(Icons.keyboard_arrow_up_rounded, color: _p.ink),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _openSongOptions(
      BuildContext context,
      GlobalAudioController audio,
      MediaItem song,
      bool isPlaying,
      int index,
      ) {
    final lang = Provider.of<LocaleProvider>(context, listen: false).locale.languageCode;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) {
        return Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF151515), Color(0xFF0B0B0B)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                /// handle
                Container(
                  width: 46,
                  height: 5,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),

                /// header (song row)
                Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha:0.45),
                            blurRadius: 10,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: SongArtwork(
                        songId: int.tryParse(song.id) ?? 0,
                        size: 52,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontFamily: 'Poppins', color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            song.artist ?? MusicStrings.t(lang, 'music_unknown_artist'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontFamily: 'Poppins', color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isPlaying)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF2EDFB4).withValues(alpha:0.12),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: const Color(0xFF2EDFB4).withValues(alpha:0.35),
                          ),
                        ),
                        child: Text(
                          MusicStrings.t(lang, 'music_playing_badge'),
                          style: const TextStyle(fontFamily: 'Poppins', color: Color(0xFF2EDFB4),
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: 16),
                const Divider(color: Colors.white10, height: 1),
                const SizedBox(height: 10),

                /// options
                _premiumOptionTile(
                  icon: isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  title: isPlaying
                      ? MusicStrings.t(lang, 'music_pause')
                      : MusicStrings.t(lang, 'music_play'),
                  subtitle: isPlaying
                      ? MusicStrings.t(lang, 'music_pause_current_song')
                      : MusicStrings.t(lang, 'music_play_this_song_now'),
                  color: const Color(0xFF2EDFB4),
                  onTap: () async {
                    if (isPlaying) {
                      await audio.player.pause();
                    } else {
                      await audio.player.seek(Duration.zero, index: index);
                      await audio.player.play();
                      audio.currentIndex.value = index;
                    }
                    if (context.mounted) Navigator.pop(context);
                  },
                ),

                _premiumOptionTile(
                  icon: Icons.share_rounded,
                  title: MusicStrings.t(lang, 'music_share'),
                  subtitle: MusicStrings.t(lang, 'music_share_subtitle'),
                  onTap: () {
                    Navigator.pop(context);
                    shareMediaItem(song);
                  },
                ),

                _premiumOptionTile(
                  icon: Icons.content_cut_rounded,
                  title: FeatureStrings.t(lang, 'rt_menu'),
                  subtitle: FeatureStrings.t(lang, 'rt_menu_sub'),
                  onTap: () {
                    Navigator.pop(context);
                    String? path;
                    for (final s in audio.currentSongs.value) {
                      if (s.id.toString() == song.id) {
                        path = s.data;
                        break;
                      }
                    }
                    if (path == null || path.isEmpty) return;
                    openRingtoneCutter(context, path: path, title: song.title, subtitle: song.artist);
                  },
                ),

                _premiumOptionTile(
                  icon: Icons.info_outline_rounded,
                  title: MusicStrings.t(lang, 'music_song_info'),
                  subtitle: MusicStrings.t(lang, 'music_view_details'),
                  onTap: () {
                    Navigator.pop(context);
                    _showSongInfo(context, song);
                  },
                ),

                _premiumOptionTile(
                  icon: Icons.delete_outline_rounded,
                  title: MusicStrings.t(lang, 'music_delete'),
                  subtitle: MusicStrings.t(lang, 'music_remove_from_device'),
                  color: Colors.redAccent,
                  onTap: () async {
                    Navigator.pop(context);
                    await _confirmAndDeleteSong(context, audio, song, index);
                  },
                ),

                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }
  Widget _premiumOptionTile({
    required IconData icon,
    required String title,
    String? subtitle,
    Color? color,
    required VoidCallback onTap,
  }) {
    final c = color ?? Colors.white;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha:0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha:0.08)),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: c.withValues(alpha:0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.withValues(alpha:0.20)),
              ),
              child: Icon(icon, color: c, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontFamily: 'Poppins', color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(fontFamily: 'Poppins', color: Colors.white54,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ]
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white38),
          ],
        ),
      ),
    );
  }
  Future<void> _confirmAndDeleteSong(
      BuildContext context,
      GlobalAudioController audio,
      MediaItem song,
      int index,
      ) async {
    final lang = Provider.of<LocaleProvider>(context, listen: false).locale.languageCode;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: const Color(0xFF151515),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(
            MusicStrings.t(lang, 'music_delete_song_confirm_title'),
            style: const TextStyle(fontFamily: 'Poppins', color: Colors.white, fontWeight: FontWeight.w600),
          ),
          content: Text(
            MusicStrings.t(lang, 'music_delete_song_confirm_content'),
            style: const TextStyle(fontFamily: 'Poppins', color: Colors.white70, fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(MusicStrings.t(lang, 'music_cancel'), style: const TextStyle(fontFamily: 'Poppins', color: Colors.white70)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(MusicStrings.t(lang, 'music_delete'), style: const TextStyle(fontFamily: 'Poppins', color: Colors.redAccent)),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    try {
      // Library songs carry their MediaStore id as the MediaItem id. The old
      // code did `File(song.id).delete()` — a bare number, never a real path —
      // so nothing was deleted yet "Deleted" was shown. And on Android 11+ an
      // app may not delete other apps' media directly anyway; the MediaStore
      // delete request below shows the system's own confirmation instead.
      // An "Open with" file has a uri as its id and is not ours to delete.
      if (int.tryParse(song.id) == null) throw StateError('Not a library song');

      AdsManager.skipNextAppOpen();
      final deleted = await PhotoManager.editor.deleteWithIds([song.id]);
      // Empty when the user declined the system dialog — not an error.
      if (!deleted.contains(song.id)) return;

      if (audio.currentIndex.value == index) {
        await audio.player.stop();
      }

      // Out of the player's sources as well as the media-session queue; the
      // old code only edited the queue, leaving the two out of step.
      final aligned =
          audio.currentSongs.value.length == audio.handler.queue.value.length;
      await audio.handler.removeTrack(index);
      if (aligned && index < audio.currentSongs.value.length) {
        audio.currentSongs.value = List<SongModel>.from(audio.currentSongs.value)
          ..removeAt(index);
      }

      final newQ = audio.handler.queue.value;
      if (audio.currentIndex.value >= newQ.length) {
        audio.currentIndex.value = (newQ.isEmpty) ? 0 : newQ.length - 1;
      }

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                "${MusicStrings.t(lang, 'music_deleted_prefix')}${song.title}",
                style: const TextStyle(fontFamily: 'Poppins')),
            backgroundColor: const Color(0xFF1E1E1E),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(MusicStrings.t(lang, 'music_delete_failed'), style: const TextStyle(fontFamily: 'Poppins')),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }




  void _showSongInfo(BuildContext context, MediaItem song) {
    final lang = Provider.of<LocaleProvider>(context, listen: false).locale.languageCode;
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha:0.6),
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF121212),
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha:0.6),
                blurRadius: 20,
                offset: const Offset(0, 8),
              )
            ],
          ),
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              /// Header
              Row(
                children: [
                  const Icon(Icons.music_note_rounded,
                      color: Colors.white, size: 26),
                  const SizedBox(width: 10),
                  Text(
                    MusicStrings.t(lang, 'music_song_information'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => Navigator.pop(context),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(Icons.close,
                          color: Colors.white54, size: 20),
                    ),
                  )
                ],
              ),

              const SizedBox(height: 18),

              /// Artwork + Title
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SongArtwork(
                    songId: int.tryParse(song.id) ?? 0,
                    size: 70,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          song.artist ?? MusicStrings.t(lang, 'music_unknown_artist'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 18),
              const Divider(color: Colors.white12),

              /// Info Rows
              _infoRow(MusicStrings.t(lang, 'music_duration_label'), _formatDuration(song.duration)),
              _infoRow(MusicStrings.t(lang, 'music_album_tag'), song.album ?? MusicStrings.t(lang, 'music_unknown')),
              _infoRow(MusicStrings.t(lang, 'music_id_label'), song.id),

              const SizedBox(height: 16),

              /// Close Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha:0.08),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    MusicStrings.t(lang, 'music_close'),
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              )
            ],
          ),
        ),
      ),
    );
  }
  Widget _infoRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(
              title,
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 13,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }



  String _formatDuration(Duration? d) {
    if (d == null) return "--:--";
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return "$minutes:$seconds";
  }



}




class SongArtwork extends StatelessWidget {
  final int songId;
  final double size;
  final BorderRadius borderRadius;

  const SongArtwork({
    super.key,
    required this.songId,
    this.size = 60,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
  });

  @override
  Widget build(BuildContext context) {
    // Same cache the music screens' thumbs and record label read, so a song's
    // cover is decoded from the platform channel once.
    return ClipRRect(
      borderRadius: borderRadius,
      child: FutureBuilder<Uint8List?>(
        future: MusicArtwork.bytes(songId),
        builder: (context, snapshot) {
          final bytes = snapshot.data;

          if (bytes == null || bytes.isEmpty) {
            return _fallback(size);
          }

          return Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.fill,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => _fallback(size),
          );
        },
      ),
    );
  }

  Widget _fallback(double size) {
    return Container(
      width: size,
      height: size,
      color: Colors.white10,
      alignment: Alignment.center,
      child: const Icon(Icons.music_note, size: 28, color: Colors.white),
    );
  }
}



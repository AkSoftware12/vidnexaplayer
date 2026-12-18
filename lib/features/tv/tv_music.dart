import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../Billing/billing_service.dart';
import '../../Billing/paywall_screen.dart';
import '../../LocalMusic/AUDIOCONTROLLER/global_audio_controller.dart';
import '../../LocalMusic/MusicUi/music_ui.dart';
import '../../LocalMusic/MusicUi/player_themes.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../NotifyListeners/LanguageProvider/music_strings.dart';
import 'tv_home_tab.dart';
import 'tv_library.dart';
import 'tv_ui.dart';

const _cardGradients = [
  [Color(0xFFF59E0B), Color(0xFFDC2626)],
  [Color(0xFF7C3AED), Color(0xFFDB2777)],
  [Color(0xFF0E7490), Color(0xFF22D3EE)],
  [Color(0xFF15803D), Color(0xFF84CC16)],
];

class _SongList {
  const _SongList(this.name, this.songs);
  final String name;
  final List<TvMedia> songs;
}

/// Plays [songs] from [index] with the phone's music engine (just_audio +
/// audio_service) and opens the TV player screen.
Future<void> tvPlaySongs(BuildContext context, List<TvMedia> songs, int index, String source) async {
  if (songs.isEmpty) return;
  await GlobalAudioController().playUris(
    [for (final s in songs) (uri: s.uri, title: s.name, artist: s.artist)],
    index,
    source: source,
  );
  if (context.mounted) await openTvNowPlaying(context);
}

Future<void> openTvNowPlaying(BuildContext context) => Navigator.push(
      context,
      MaterialPageRoute(settings: const RouteSettings(name: 'TvMusicPlayer'), builder: (_) => const TvNowPlaying()),
    );

/// Music tab: "Now playing" card, then Playlists / Songs / Albums / Artists
/// (pendrive songs included).
class TvMusicTab extends StatefulWidget {
  const TvMusicTab({super.key});

  @override
  State<TvMusicTab> createState() => _TvMusicTabState();
}

class _TvMusicTabState extends State<TvMusicTab> {
  int _kind = 0;

  List<_SongList> _lists(String lang) {
    final lib = TvLibrary.instance;
    final songs = lib.songs..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final unknown = TvStrings.t(lang, 'tv_unknown');
    List<_SongList> group(String Function(TvMedia) key) {
      final m = <String, List<TvMedia>>{};
      for (final s in songs) {
        m.putIfAbsent(key(s), () => []).add(s);
      }
      return [for (final e in m.entries) _SongList(e.key, e.value)]..sort((a, b) => b.songs.length.compareTo(a.songs.length));
    }

    switch (_kind) {
      case 2:
        return group((s) => (s.album == null || s.album!.isEmpty || s.album == '<unknown>') ? (s.dir.isEmpty ? unknown : s.dir) : s.album!);
      case 3:
        return group((s) => (s.artist == null || s.artist!.isEmpty || s.artist == '<unknown>') ? unknown : s.artist!);
      default:
        final drives = lib.drives;
        return [
          if (songs.isNotEmpty) _SongList(TvStrings.t(lang, 'tv_all_songs'), songs),
          for (final d in drives)
            if (songs.any((s) => s.root == d.path))
              _SongList('${drives.length == 1 ? TvStrings.t(lang, 'tv_pendrive') : d.label} · Songs',
                  [for (final s in songs) if (s.root == d.path) s]),
          ...group((s) => s.dir.isEmpty ? unknown : s.dir),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => TvStrings.t(lang, k);
    final kinds = [t('tv_playlists'), t('tv_songs'), t('tv_albums'), t('tv_artists')];
    final audio = GlobalAudioController();
    final songs = TvLibrary.instance.songs..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final lists = _kind == 1 ? const <_SongList>[] : _lists(lang);
    return CustomScrollView(clipBehavior: Clip.none, slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 30, 20),
          child: Row(children: [
            Expanded(child: Text(t('tv_music'), style: tvStyle(76, weight: FontWeight.w800))),
            TvRow(
              child: Row(children: [
                for (var i = 0; i < kinds.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(left: 20),
                    child: TvFocusable(
                      radius: 40,
                      onFocus: () => setState(() => _kind = i),
                      onTap: () => setState(() => _kind = i),
                      child: TvPill(kinds[i], selected: _kind == i),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      ),
      SliverToBoxAdapter(
        child: ValueListenableBuilder<bool>(
          valueListenable: audio.hasPlayedOnce,
          builder: (context, played, _) => !played
              ? const SizedBox.shrink()
              : StreamBuilder<MediaItem?>(
                  stream: audio.handler.mediaItem,
                  initialData: audio.handler.mediaItem.value,
                  builder: (context, s) {
                    final item = s.data;
                    if (item == null) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(4, 10, 30, 30),
                      child: TvFocusable(
                        radius: 40,
                        scale: 1.02,
                        onTap: () => openTvNowPlaying(context),
                        child: Container(
                          height: 180,
                          padding: const EdgeInsets.symmetric(horizontal: 40),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(colors: [Color(0xFF7B2DFF), Color(0xFFC2378F)]),
                          ),
                          child: Row(children: [
                            const SizedBox(width: 124, height: 124, child: VinylDisc(size: 124, playing: true, showLabelText: false)),
                            const SizedBox(width: 30),
                            Expanded(
                              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(t('tv_now_playing'), style: tvStyle(26, color: Colors.white70)),
                                Text(
                                  [item.title, if (audio.queueSource.value.isNotEmpty) audio.queueSource.value].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: tvStyle(40, weight: FontWeight.w800),
                                ),
                              ]),
                            ),
                            Text(t('tv_ok_open'), style: tvStyle(26, weight: FontWeight.w700)),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 20),
          child: Text(kinds[_kind], style: tvStyle(34, color: Colors.white70)),
        ),
      ),
      if (songs.isEmpty) SliverToBoxAdapter(child: tvEmpty(lang)),
      if (_kind == 1)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(4, 0, 30, 60),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, i) => Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: TvFocusable(
                  radius: 22,
                  scale: 1.02,
                  onTap: () => tvPlaySongs(context, songs, i, t('tv_all_songs')),
                  child: Container(
                    color: kTvCard,
                    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
                    child: Row(children: [
                      _SongSquare(seed: i, size: 64),
                      const SizedBox(width: 24),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(songs[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: kTvBold),
                          Text(songs[i].artist ?? songs[i].dir, maxLines: 1, overflow: TextOverflow.ellipsis, style: kTvMuted),
                        ]),
                      ),
                      if (songs[i].duration > Duration.zero) Text(tvClock(songs[i].duration), style: kTvMuted),
                    ]),
                  ),
                ),
              ),
              childCount: songs.length,
            ),
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(4, 0, 30, 60),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisSpacing: 30,
              crossAxisSpacing: 26,
              childAspectRatio: 322 / 330,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, i) {
                final l = lists[i];
                final g = _cardGradients[i % _cardGradients.length];
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: TvFocusable(
                      radius: 30,
                      onTap: () => tvPlaySongs(context, l.songs, 0, l.name),
                      child: DecoratedBox(
                        decoration: BoxDecoration(gradient: LinearGradient(colors: g, begin: Alignment.topLeft, end: Alignment.bottomRight)),
                        child: const Center(child: Icon(Icons.music_note_rounded, color: Colors.white, size: 96)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: tvStyle(30, weight: FontWeight.w700)),
                  Text(t('tv_songs_n').replaceAll('{n}', '${l.songs.length}'), style: tvStyle(24, color: Colors.white70)),
                ]);
              },
              childCount: lists.length,
            ),
          ),
        ),
    ]);
  }
}

class _SongSquare extends StatelessWidget {
  const _SongSquare({required this.seed, required this.size});
  final int seed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final g = _cardGradients[seed % _cardGradients.length];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.22),
        gradient: LinearGradient(colors: g, begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
    );
  }
}

/// The TV's own look for the free default theme (the design's purple).
final MusicPalette _tvDefault = MusicPalette(
  dark: true,
  background: const Color(0xFF2A0A93),
  card: const Color(0xFF4020A5),
  ink: Colors.white,
  muted: Colors.white70,
  border: const Color(0x33FFFFFF),
  track: const Color(0x55FFFFFF),
  softTint: const Color(0xFF4020A5),
  glows: const [Color(0x557C3AED), Color(0x33DB2777), Color(0x334F46E5)],
  accent: kTvYellow,
  accent2: const Color(0xFFEA580C),
  seek: const [kTvYellow, kTvYellow],
  label: const [Color(0xFFF59E0B), Color(0xFFEA580C), Color(0xFFDC2626)],
  arm: Colors.white,
);

MusicPalette _paletteOf(String id) => id == PlayerThemes.all.first.id ? _tvDefault : PlayerThemes.byId(id).build();

/// The song playing: spinning record on the left, "Up next" on the right.
/// OK = play/pause · ◀ ▶ = previous/next · ▼ = queue · ▲ = theme.
class TvNowPlaying extends StatefulWidget {
  const TvNowPlaying({super.key});

  @override
  State<TvNowPlaying> createState() => _TvNowPlayingState();
}

class _TvNowPlayingState extends State<TvNowPlaying> {
  final FocusNode _root = FocusNode(debugLabel: 'tvMusic');
  final FocusScopeNode _queue = FocusScopeNode(debugLabel: 'tvQueue');
  final GlobalAudioController _audio = GlobalAudioController();

  @override
  void initState() {
    super.initState();
    // No ads on a TV: a premium theme stays only for Premium users.
    PlayerThemeStore.instance.enforce();
  }

  @override
  void dispose() {
    _root.dispose();
    _queue.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final repeat = e is KeyRepeatEvent;
    if (k == LogicalKeyboardKey.mediaPlayPause) {
      if (!repeat) _playPause();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaTrackNext) return _act(_audio.next);
    if (k == LogicalKeyboardKey.mediaTrackPrevious) return _act(_audio.previous);
    if (_queue.hasFocus) {
      // In the queue: ▲ ▼ move, OK plays that song, ◀ goes back.
      if (k == LogicalKeyboardKey.arrowLeft) {
        _root.requestFocus();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
        final moved = FocusManager.instance.primaryFocus
                ?.focusInDirection(k == LogicalKeyboardKey.arrowUp ? TraversalDirection.up : TraversalDirection.down) ??
            false;
        if (!moved && k == LogicalKeyboardKey.arrowUp) _root.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (repeat) return KeyEventResult.handled;
    if (k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      _playPause();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft) return _act(_audio.previous);
    if (k == LogicalKeyboardKey.arrowRight) return _act(_audio.next);
    if (k == LogicalKeyboardKey.arrowDown) {
      // The song playing, else the first one.
      final i = _audio.player.currentIndex ?? 0;
      final nodes = _queue.traversalDescendants.where((n) => n is! FocusScopeNode).toList();
      if (nodes.isNotEmpty) nodes[i.clamp(0, nodes.length - 1)].requestFocus();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp) {
      _pickTheme();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _act(VoidCallback f) {
    f();
    return KeyEventResult.handled;
  }

  void _playPause() => _audio.player.playing ? _audio.pause() : _audio.play();

  Future<void> _pickTheme() async {
    await showDialog<void>(context: context, builder: (_) => const _TvThemePicker());
    if (mounted) _root.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => TvStrings.t(lang, k);
    return ValueListenableBuilder<String>(
      valueListenable: PlayerThemeStore.instance.selected,
      builder: (context, themeId, _) {
        final p = _paletteOf(themeId);
        return MusicPaletteScope(
          palette: p,
          child: Scaffold(
            backgroundColor: p.background,
            body: Focus(
              focusNode: _root,
              autofocus: true,
              onKeyEvent: _onKey,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.55, -0.2),
                    radius: 1.2,
                    colors: [p.glows.first, p.background],
                  ),
                ),
                child: TvCanvas(
                  child: StreamBuilder<MediaItem?>(
                    stream: _audio.handler.mediaItem,
                    initialData: _audio.handler.mediaItem.value,
                    builder: (context, snap) => _body(snap.data, p, t),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _body(MediaItem? item, MusicPalette p, String Function(String) t) {
    final ink = tvStyle(30, color: p.ink);
    TvMedia? song;
    for (final s in TvLibrary.instance.songs) {
      if (s.uri == item?.id) {
        song = s;
        break;
      }
    }
    Widget circle(IconData icon, double size, VoidCallback onTap, {bool big = false}) => GestureDetector(
          onTap: onTap,
          child: Container(
            width: size,
            height: size,
            margin: const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: big ? Colors.white : p.card,
              boxShadow: big ? [BoxShadow(color: p.accent2.withValues(alpha: 0.5), blurRadius: 40)] : const [],
            ),
            child: Icon(icon, color: big ? const Color(0xFF2A0A93) : p.ink, size: size * 0.42),
          ),
        );
    return Stack(children: [
      // Left: record, title, seek bar, buttons.
      Positioned(
        left: 88,
        top: 70,
        width: 750,
        bottom: 40,
        child: Column(children: [
          StreamBuilder<bool>(
            stream: _audio.player.playingStream,
            initialData: _audio.player.playing,
            builder: (_, s) => VinylDisc(size: 530, playing: s.data ?? false, songId: int.tryParse(song?.id ?? '')),
          ),
          const SizedBox(height: 40),
          Text(item?.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: tvStyle(60, weight: FontWeight.w800, color: p.ink)),
          Text(
            [?item?.artist, if (_audio.queueSource.value.isNotEmpty) _audio.queueSource.value].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tvStyle(30, color: p.muted),
          ),
          const SizedBox(height: 30),
          StreamBuilder<Duration>(
            stream: _audio.player.positionStream,
            builder: (_, s) {
              final pos = s.data ?? Duration.zero;
              final dur = _audio.player.duration ?? Duration.zero;
              final f = dur.inMilliseconds == 0 ? 0.0 : (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);
              return Column(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    height: 14,
                    child: Stack(fit: StackFit.expand, children: [
                      ColoredBox(color: p.track),
                      FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: f,
                        child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: p.seek))),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Text(tvClock(pos), style: tvStyle(24, color: p.muted)),
                  const Spacer(),
                  Text(tvClock(dur), style: tvStyle(24, color: p.muted)),
                ]),
              ]);
            },
          ),
          const SizedBox(height: 30),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            circle(Icons.skip_previous_rounded, 94, _audio.previous),
            StreamBuilder<bool>(
              stream: _audio.player.playingStream,
              initialData: _audio.player.playing,
              builder: (_, s) => circle(s.data ?? false ? Icons.pause_rounded : Icons.play_arrow_rounded, 134, _playPause, big: true),
            ),
            circle(Icons.skip_next_rounded, 94, _audio.next),
            StreamBuilder<LoopMode>(
              stream: _audio.player.loopModeStream,
              initialData: _audio.player.loopMode,
              builder: (_, s) {
                final m = s.data ?? LoopMode.off;
                return circle(
                  m == LoopMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                  94,
                  () => _audio.player.setLoopMode(switch (m) {
                    LoopMode.off => LoopMode.all,
                    LoopMode.all => LoopMode.one,
                    LoopMode.one => LoopMode.off,
                  }),
                );
              },
            ),
            circle(Icons.palette_outlined, 94, _pickTheme),
          ]),
        ]),
      ),
      // Right: up next.
      Positioned(
        left: 915,
        right: 88,
        top: 70,
        bottom: 110,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('tv_up_next'), style: tvStyle(54, weight: FontWeight.w800, color: p.ink)),
          const SizedBox(height: 24),
          Expanded(
            child: FocusScope(
              node: _queue,
              child: StreamBuilder<List<MediaItem>>(
                stream: _audio.handler.queue,
                initialData: _audio.handler.queue.value,
                builder: (context, s) {
                  final q = s.data ?? const <MediaItem>[];
                  final current = _audio.player.currentIndex ?? 0;
                  return ListView.builder(
                    clipBehavior: Clip.none,
                    padding: const EdgeInsets.all(8),
                    itemCount: q.length,
                    itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: TvFocusable(
                        radius: 26,
                        scale: 1.02,
                        onTap: () => _audio.handler.skipToQueueItem(i),
                        child: Container(
                          color: i == current ? kTvPurple : p.card,
                          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
                          child: Row(children: [
                            _SongSquare(seed: i, size: 72),
                            const SizedBox(width: 22),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(q[i].title, maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: tvStyle(32, weight: FontWeight.w700, color: i == current ? Colors.white : p.ink)),
                                Text(q[i].artist ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: tvStyle(24, color: i == current ? Colors.white70 : p.muted)),
                              ]),
                            ),
                            if (q[i].duration != null) Text(tvClock(q[i].duration!), style: ink.copyWith(fontSize: 24)),
                          ]),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ]),
      ),
      Positioned(
        left: 915,
        bottom: 60,
        child: Text(t('tv_music_hint'), style: tvStyle(24, color: p.muted)),
      ),
    ]);
  }
}

/// The phone's music player themes. Premium ones only for Premium users:
/// a TV has no ads, so there is no "watch an ad" unlock here.
class _TvThemePicker extends StatelessWidget {
  const _TvThemePicker();

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final premium = BillingService.instance.isPremium;
    return Dialog(
      backgroundColor: Colors.transparent,
      child: TvCanvas(
        child: Center(
          child: Container(
            width: 1300,
            padding: const EdgeInsets.all(50),
            decoration: BoxDecoration(color: const Color(0xFF230A7A), borderRadius: BorderRadius.circular(40)),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(TvStrings.t(lang, 'tv_theme'), style: kTvTitle),
              const SizedBox(height: 30),
              ValueListenableBuilder<String>(
                valueListenable: PlayerThemeStore.instance.selected,
                builder: (context, selected, _) => Wrap(spacing: 30, runSpacing: 30, children: [
                  for (final th in PlayerThemes.all)
                    TvFocusable(
                      radius: 26,
                      autofocus: th.id == selected,
                      onTap: () async {
                        final nav = Navigator.of(context);
                        if (!th.free && !premium) {
                          // Premium only: the paywall, never an ad (no ads on TV).
                          nav.pop();
                          await PaywallScreen.show(nav.context);
                          return;
                        }
                        await PlayerThemeStore.instance.select(th.id);
                        nav.pop();
                      },
                      child: Container(
                        width: 370,
                        height: 170,
                        decoration: BoxDecoration(gradient: _paletteOf(th.id).labelGradient),
                        padding: const EdgeInsets.all(24),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Expanded(child: Text(MusicStrings.t(lang, th.nameKey), style: kTvBold)),
                            if (th.id == selected) const Icon(Icons.check_circle_rounded, color: Colors.white, size: 40),
                            if (!th.free && !premium) const Icon(Icons.lock_rounded, color: Colors.white, size: 36),
                          ]),
                          const Spacer(),
                          Text(
                            th.free ? MusicStrings.t(lang, 'music_theme_free') : TvStrings.t(lang, 'tv_premium_only'),
                            style: tvStyle(22, color: Colors.white70),
                          ),
                        ]),
                      ),
                    ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

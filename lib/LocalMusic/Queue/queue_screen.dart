import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../NotifyListeners/LanguageProvider/music_strings.dart';
import '../../Utils/app_palette.dart';
import '../AUDIOCONTROLLER/global_audio_controller.dart';
import '../MusicUi/music_ui.dart';

/// "Now Playing Queue": the playing song plus everything after it, in play
/// order. Upcoming songs can be reordered, removed or cleared.
class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key, required this.onMore});

  /// Opens the playing song's options (share, info, delete) — owned by the
  /// full player, which pushed this screen.
  final void Function(MediaItem item, int index) onMore;

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final audio = GlobalAudioController();

    return Scaffold(
      backgroundColor: MusicColors.background,
      bottomNavigationBar: const MusicNativeAdBar(),
      body: Stack(
        children: [
          const Positioned.fill(child: MusicBackdrop()),
          SafeArea(
            // queue: titles / order; sequenceState: current index, shuffle
            // order and repeat — together everything "Up next" depends on.
            child: StreamBuilder<(List<MediaItem>, SequenceState?)>(
              stream: Rx.combineLatest2(
                audio.handler.queue,
                audio.player.sequenceStateStream,
                (List<MediaItem> q, SequenceState? s) => (q, s),
              ),
              builder: (context, snap) {
                final queue = snap.data?.$1 ?? audio.handler.queue.value;
                final current = audio.player.currentIndex ?? audio.currentIndex.value;
                final hasCurrent = current >= 0 && current < queue.length;
                final shuffled = audio.player.shuffleModeEnabled;

                // Play order after the current track.
                final order = audio.player.effectiveIndices;
                final at = order.indexOf(current);
                final upcoming = <int>[
                  if (at >= 0)
                    for (final i in order.skip(at + 1))
                      if (i < queue.length) i,
                ];

                return Column(
                  children: [
                    _header(context, lang, hasCurrent ? queue[current] : null, current),
                    if (hasCurrent)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: _NowPlayingCard(item: queue[current]),
                      ),
                    _upNextHeader(context, lang, queue, upcoming, shuffled),
                    Expanded(
                      child: upcoming.isEmpty
                          ? Center(
                              child: Text(
                                MusicStrings.t(lang, 'music_queue_empty'),
                                style: TextStyle(fontFamily: 'Poppins', color: MusicColors.muted),
                              ),
                            )
                          : _list(lang, queue, upcoming, current, reorderable: !shuffled),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, String lang, MediaItem? item, int index) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          MusicSquareButton(
            icon: Icons.keyboard_arrow_down_rounded,
            onTap: () => Navigator.pop(context),
          ),
          Expanded(
            child: Text(
              MusicStrings.t(lang, 'music_now_playing_queue'),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Poppins',
                color: MusicColors.ink,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          // Keeps the title centred when there's nothing to act on.
          item == null
              ? const SizedBox(width: 42)
              : MusicSquareButton(
                  icon: Icons.more_horiz_rounded,
                  tooltip: MusicStrings.t(lang, 'music_more_options'),
                  onTap: () => onMore(item, index),
                ),
        ],
      ),
    );
  }

  Widget _upNextHeader(BuildContext context, String lang, List<MediaItem> queue,
      List<int> upcoming, bool shuffled) {
    final audio = GlobalAudioController();
    final total = upcoming.fold<Duration>(
      Duration.zero,
      (sum, i) => sum + (queue[i].duration ?? Duration.zero),
    );
    final minutes = (total.inSeconds / 60).ceil();
    final summary = [
      '${upcoming.length} ${MusicStrings.t(lang, 'music_songs_count_suffix')}',
      if (minutes > 0)
        MusicStrings.t(lang, 'music_about_min').replaceAll('{n}', '$minutes'),
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      MusicStrings.t(lang, 'music_up_next'),
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        color: MusicColors.ink,
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      summary,
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        color: MusicColors.muted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
                decoration: BoxDecoration(
                  color: MusicColors.card,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: MusicColors.cardShadow,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      MusicStrings.t(lang, 'music_autoplay'),
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        color: MusicColors.ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    ValueListenableBuilder<bool>(
                      valueListenable: audio.autoplay,
                      builder: (_, on, __) => Transform.scale(
                        scale: 0.8,
                        child: Switch(
                          value: on,
                          activeThumbColor: Colors.white,
                          activeTrackColor: MusicColors.magenta,
                          onChanged: (v) => audio.autoplay.value = v,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _chip(
                icon: Icons.shuffle_rounded,
                label: MusicStrings.t(lang, 'music_shuffle'),
                active: shuffled,
                onTap: () async {
                  if (!shuffled) await audio.player.shuffle();
                  await audio.player.setShuffleModeEnabled(!shuffled);
                },
              ),
              const SizedBox(width: 8),
              _chip(
                icon: Icons.clear_all_rounded,
                label: MusicStrings.t(lang, 'music_clear'),
                onTap: upcoming.isEmpty ? null : audio.clearUpcoming,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool active = false,
  }) {
    final fg = active ? Colors.white : MusicColors.ink;
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: Material(
        color: active ? MusicColors.ink : MusicColors.card,
        shape: StadiumBorder(
          side: active ? BorderSide.none : BorderSide(color: MusicColors.border),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: active ? MusicColors.background : fg),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    color: active ? MusicColors.background : fg,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _list(String lang, List<MediaItem> queue, List<int> upcoming, int current,
      {required bool reorderable}) {
    final audio = GlobalAudioController();
    final unknown = MusicStrings.t(lang, 'music_unknown_artist');

    Widget row(BuildContext context, int pos) {
      final index = upcoming[pos];
      final item = queue[index];
      final subtitle = [
        MusicFormat.artist(item.artist, unknown),
        if (item.duration != null) MusicFormat.duration(item.duration!),
      ].join(' · ');

      return Padding(
        key: ValueKey('${item.id}#$index'),
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          decoration: BoxDecoration(
            color: MusicColors.card,
            borderRadius: BorderRadius.circular(16),
            boxShadow: MusicColors.cardShadow,
          ),
          padding: const EdgeInsets.fromLTRB(8, 0, 4, 0),
          child: MusicSongTile(
            songId: int.tryParse(item.id) ?? index,
            thumbLabel: '${pos + 1}',
            title: item.title,
            subtitle: subtitle,
            onTap: () => audio.handler.skipToQueueItem(index),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.close_rounded, size: 18, color: MusicColors.muted),
                  onPressed: () => audio.removeFromQueue(index),
                ),
                if (reorderable)
                  ReorderableDragStartListener(
                    index: pos,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(Icons.drag_indicator_rounded,
                          size: 18, color: MusicColors.muted),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      buildDefaultDragHandles: false,
      itemCount: upcoming.length,
      proxyDecorator: (child, _, __) => Material(type: MaterialType.transparency, child: child),
      onReorderItem: (oldPos, newPos) {
        if (!reorderable) return;
        // Unshuffled, "upcoming" is simply current+1 … end.
        audio.moveInQueue(current + 1 + oldPos, current + 1 + newPos);
      },
      itemBuilder: row,
    );
  }
}

class _NowPlayingCard extends StatelessWidget {
  const _NowPlayingCard({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final audio = GlobalAudioController();
    final artist = MusicFormat.artist(item.artist, MusicStrings.t(lang, 'music_unknown_artist'));

    return StreamBuilder<bool>(
      stream: audio.player.playingStream,
      builder: (context, s) {
        final playing = s.data ?? audio.player.playing;
        return Container(
          height: 118,
          decoration: BoxDecoration(
            gradient: MusicGradients.hero,
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: MusicColors.pink.withValues(alpha: 0.28),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            children: [
              VinylDisc(
                size: 86,
                playing: playing,
                songId: int.tryParse(item.id),
                showLabelText: false,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: StreamBuilder<Duration>(
                  stream: audio.player.positionStream,
                  builder: (context, p) {
                    final pos = p.data ?? Duration.zero;
                    final dur = audio.player.duration ?? item.duration ?? Duration.zero;
                    final frac = dur.inMilliseconds <= 0
                        ? 0.0
                        : (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const MusicBarsMark(color: Colors.white),
                            const SizedBox(width: 4),
                            Text(
                              MusicStrings.t(lang, 'music_now_playing_caps'),
                              style: const TextStyle(
                                fontFamily: 'Poppins',
                                color: Colors.white,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Poppins',
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '$artist · ${MusicFormat.duration(pos)} / ${MusicFormat.duration(dur)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 10.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: frac,
                            minHeight: 3.5,
                            color: Colors.white,
                            backgroundColor: Colors.white.withValues(alpha: 0.3),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(width: 12),
              Material(
                color: Colors.white,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => playing ? audio.pause() : audio.play(),
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: const Color(0xFF14142B),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

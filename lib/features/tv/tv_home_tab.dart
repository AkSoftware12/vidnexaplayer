import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../VideoPLayer/Resume/playback_position_store.dart';
import '../kids/kids_pin.dart';
import 'tv_library.dart';
import 'tv_media_widgets.dart';
import 'tv_prefs.dart';
import 'tv_ui.dart';

/// Opens [list] at [index] in the player; [series] = in episode order.
typedef TvPlay = void Function(List<TvMedia> list, int index, {bool series});

/// Plays [m]: a series episode with its whole series (so the next episode
/// follows), anything else as part of [list].
void tvPlayItem(TvPlay play, List<TvMedia> list, int i) {
  final m = list[i];
  final s = TvLibrary.instance.seriesOf(m);
  if (s != null) {
    play(s.episodes, s.episodes.indexWhere((e) => e.id == m.id), series: true);
  } else {
    play(list, i);
  }
}

String tvClock(Duration d) {
  final h = d.inHours, m = (d.inMinutes % 60).toString().padLeft(2, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

Widget tvEmpty(String lang) => Padding(
      padding: const EdgeInsets.only(top: 40),
      child: Text(TvStrings.t(lang, 'tv_empty'), style: kTvMuted),
    );

/// Home: the big "continue" card (focused when the app opens, so one OK
/// plays), then "Continue watching" and "Recently added".
class TvHomeTab extends StatefulWidget {
  const TvHomeTab({super.key, required this.menuHome, required this.onPlay, required this.takeStartFocus});
  final FocusNode menuHome;
  final TvPlay onPlay;

  /// True once, while the app is just opening (nothing else chosen yet).
  final bool Function() takeStartFocus;

  @override
  State<TvHomeTab> createState() => _TvHomeTabState();
}

class _TvHomeTabState extends State<TvHomeTab> {
  final FocusNode _hero = FocusNode(debugLabel: 'tvHero');


  @override
  void dispose() {
    _hero.dispose();
    super.dispose();
  }

  void _grabStartFocus() {
    if (!widget.takeStartFocus()) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final p = FocusManager.instance.primaryFocus;
      if (mounted && (p == null || p == widget.menuHome || p is FocusScopeNode)) _hero.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => TvStrings.t(lang, k);
    final lib = TvLibrary.instance;
    final cont = lib.inProgress;
    final recent = lib.recentVideos.take(30).toList();
    final hero = cont.isNotEmpty ? cont.first : (recent.isNotEmpty ? recent.first : null);
    if (hero == null) return tvEmpty(lang);
    _grabStartFocus();
    final rest = cont.skip(1).take(30).toList();
    return ListView(
      clipBehavior: Clip.none,
      padding: const EdgeInsets.fromLTRB(4, 4, 30, 60),
      children: [
        _HeroCard(
          media: hero,
          resume: cont.isNotEmpty,
          focusNode: _hero,
          lang: lang,
          onTap: () => tvPlayItem(widget.onPlay, cont.isNotEmpty ? cont : recent, 0),
        ),
        const SizedBox(height: 44),
        if (rest.isNotEmpty) ...[
          TvVideoRow(title: t('tv_continue'), items: rest, titleBelow: true, onTap: (i) => tvPlayItem(widget.onPlay, rest, i)),
          const SizedBox(height: 26),
        ],
        TvVideoRow(title: t('tv_recent'), items: recent, onTap: (i) => tvPlayItem(widget.onPlay, recent, i)),
      ],
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.media, required this.resume, required this.focusNode, required this.lang, required this.onTap});
  final TvMedia media;
  final bool resume;
  final FocusNode focusNode;
  final String lang;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    String t(String k) => TvStrings.t(lang, k);
    final pos = PlaybackPositionStore.positionOf(media.id);
    final progress = PlaybackPositionStore.progressOf(media.id, fallbackDuration: media.duration);
    final meta = <String>[
      if (resume && pos != null && media.duration > pos)
        t('tv_min_left').replaceAll('{n}', '${(media.duration - pos).inMinutes.clamp(1, 9999)}'),
      if (media.duration > Duration.zero) tvClock(media.duration),
      if (media.dir.isNotEmpty) media.dir,
    ];
    return TvFocusable(
      focusNode: focusNode,
      radius: 40,
      scale: 1.02,
      onTap: onTap,
      child: SizedBox(
        height: 367,
        child: Stack(fit: StackFit.expand, children: [
          TvThumb(media: media, width: 960, height: 540),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xE6170559), Color(0x66170559), Colors.transparent], stops: [0, 0.55, 1]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(48, 50, 48, 40),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t(resume ? 'tv_resume_label' : 'tv_newest_label'), style: tvStyle(26, color: Colors.white70)),
              const SizedBox(height: 6),
              Text(media.display, maxLines: 1, overflow: TextOverflow.ellipsis, style: tvStyle(56, weight: FontWeight.w800)),
              if (meta.isNotEmpty) Text(meta.join(' · '), style: tvStyle(24, color: Colors.white70)),
              const SizedBox(height: 18),
              if (progress != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(width: 470, child: TvProgressLine(fraction: progress, height: 10)),
                ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 56, vertical: 16),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
                child: Text('▶  ${t('tv_ok_play')}', style: tvStyle(30, weight: FontWeight.w800, color: const Color(0xFF2A0A93))),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// A card that asks for the Kids PIN to show the locked folders.
Widget tvLockedCard(BuildContext context, String lang, VoidCallback onUnlocked) {
  final p = TvPrefs.instance;
  if (p.unlocked || p.locked.value.isEmpty) return const SizedBox.shrink();
  return Padding(
    padding: const EdgeInsets.only(bottom: 30),
    child: TvFocusable(
      onTap: () async {
        if (await askKidsPin(context, lang)) {
          p.unlocked = true;
          onUnlocked();
        }
      },
      child: Container(
        color: kTvCard,
        padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 26),
        child: Row(children: [
          const Icon(Icons.lock_rounded, color: kTvYellow, size: 40),
          const SizedBox(width: 20),
          Expanded(child: Text(TvStrings.t(lang, 'tv_locked'), style: kTvBold)),
          Text(TvStrings.t(lang, 'tv_unlock'), style: kTvMuted),
        ]),
      ),
    ),
  );
}

/// Videos: a row per folder (any drive), biggest first.
class TvVideosTab extends StatelessWidget {
  const TvVideosTab({super.key, required this.onPlay});
  final TvPlay onPlay;

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final byDir = <String, List<TvMedia>>{};
    for (final m in TvLibrary.instance.recentVideos) {
      byDir.putIfAbsent(m.dirPath, () => []).add(m);
    }
    final folders = byDir.values.toList()..sort((a, b) => b.length.compareTo(a.length));
    final shown = folders.take(24).toList();
    return ListView.builder(
      clipBehavior: Clip.none,
      padding: const EdgeInsets.fromLTRB(4, 4, 30, 60),
      itemCount: shown.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            tvLockedCard(context, lang, TvLibrary.instance.touch),
            if (shown.isEmpty) tvEmpty(lang),
          ]);
        }
        final items = shown[i - 1].take(40).toList();
        final dir = items.first.dir;
        return Padding(
          padding: const EdgeInsets.only(bottom: 26),
          child: TvVideoRow(
            title: '${dir.isEmpty ? '—' : dir}  ·  ${TvStrings.t(lang, 'tv_videos_n').replaceAll('{n}', '${shown[i - 1].length}')}',
            items: items,
            onTap: (j) => tvPlayItem(onPlay, items, j),
          ),
        );
      },
    );
  }
}

/// Series: a row of episodes per show, played in order.
class TvSeriesTab extends StatelessWidget {
  const TvSeriesTab({super.key, required this.onPlay});
  final TvPlay onPlay;

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final list = TvLibrary.instance.series;
    if (list.isEmpty) return tvEmpty(lang);
    return ListView.builder(
      clipBehavior: Clip.none,
      padding: const EdgeInsets.fromLTRB(4, 4, 30, 60),
      itemCount: list.length,
      itemBuilder: (_, i) {
        final s = list[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 26),
          child: TvVideoRow(
            title: s.name,
            items: s.episodes,
            onTap: (j) => onPlay(s.episodes, j, series: true),
          ),
        );
      },
    );
  }
}

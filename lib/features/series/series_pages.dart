import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../NotifyListeners/LanguageProvider/feature_strings.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../VideoPLayer/4kPlayer/4k_player.dart';
import '../../VideoPLayer/Resume/playback_position_store.dart';
import '../../VideoPLayer/Resume/watch_history.dart';
import '../common/nf_ui.dart';
import 'series_repository.dart';

/// Opens the player on [episode] with the whole series as its playlist, so
/// the next episode follows on its own (with the 5-second card).
Future<void> playSeriesEpisode(BuildContext context, Series series, SeriesEpisode episode) {
  final list = series.episodes.map((e) => e.asset).toList();
  final index = series.episodes.indexOf(episode).clamp(0, list.length - 1);
  return Navigator.push(
    context,
    MaterialPageRoute(
      settings: const RouteSettings(name: 'VideoPlayerScreen'),
      builder: (_) => FullScreenVideoPlayerFixed(
        videos: list,
        initialIndex: index,
        seriesMode: true,
      ),
    ),
  );
}

String _seasonsLabel(String lang, int n) => n == 1
    ? FeatureStrings.t(lang, 'series_season_one')
    : FeatureStrings.t(lang, 'series_seasons_n').replaceAll('{n}', '$n');

// ─────────────────────────────────────────────────────────────────────────────
// Series list
// ─────────────────────────────────────────────────────────────────────────────

class SeriesListScreen extends StatefulWidget {
  const SeriesListScreen({super.key});

  @override
  State<SeriesListScreen> createState() => _SeriesListScreenState();
}

class _SeriesListScreenState extends State<SeriesListScreen> {
  List<Series>? _series;

  @override
  void initState() {
    super.initState();
    WatchHistory.revision.addListener(_onChanged);
    PlaybackPositionStore.revision.addListener(_onChanged);
    _load();
  }

  @override
  void dispose() {
    WatchHistory.revision.removeListener(_onChanged);
    PlaybackPositionStore.revision.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load({bool force = false}) async {
    final s = await SeriesRepository.instance.load(force: force);
    if (mounted) setState(() => _series = s);
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => FeatureStrings.t(lang, k);
    final series = _series;

    Widget body;
    if (series == null) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: NfColors.accentSoft),
            const SizedBox(height: 14),
            Text(t('series_scanning'), style: nfText(13, color: NfColors.muted)),
          ],
        ),
      );
    } else if (series.isEmpty) {
      body = ListView(
        padding: const EdgeInsets.all(28),
        children: [
          const SizedBox(height: 60),
          const Icon(Icons.video_library_outlined, color: NfColors.accentSoft, size: 56),
          const SizedBox(height: 16),
          Text(t('series_empty_title'),
              textAlign: TextAlign.center, style: nfText(17, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(t('series_empty_sub'),
              textAlign: TextAlign.center, style: nfText(13, color: NfColors.muted)),
        ],
      );
    } else {
      body = GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        itemCount: series.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 14,
          crossAxisSpacing: 14,
          mainAxisExtent: 160,
        ),
        itemBuilder: (_, i) => _SeriesCard(series: series[i], lang: lang),
      );
    }

    return Scaffold(
      backgroundColor: NfColors.bg,
      appBar: nfAppBar(context, t('series_title')),
      body: RefreshIndicator(
        color: NfColors.accentSoft,
        onRefresh: () => _load(force: true),
        child: body,
      ),
    );
  }
}

class _SeriesCard extends StatelessWidget {
  const _SeriesCard({required this.series, required this.lang});
  final Series series;
  final String lang;

  @override
  Widget build(BuildContext context) {
    String t(String k) => FeatureStrings.t(lang, k);
    final total = series.episodes.length;
    final watched = series.watchedCount;
    final String badge;
    if (watched == total) {
      badge = t('series_badge_done').replaceAll('{t}', '$total');
    } else if (series.started) {
      badge = t('series_badge_watched').replaceAll('{w}', '$watched').replaceAll('{t}', '$total');
    } else {
      badge = t('series_badge_new');
    }
    final cover = series.continueEpisode ?? series.episodes.first;
    final meta = '${_seasonsLabel(lang, series.seasons.length)} · '
        '${t('series_ep_short').replaceAll('{n}', '$total')}';

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          settings: const RouteSettings(name: 'SeriesDetailScreen'),
          builder: (_) => SeriesDetailScreen(series: series),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              height: 104,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NfAssetThumb(asset: cover.asset),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: NfColors.bg.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(badge, style: nfText(10)),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: NfProgressLine(total == 0 ? 0 : watched / total),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(series.name,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: nfText(14, weight: FontWeight.w600)),
          Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: nfText(11, color: NfColors.muted)),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Series detail
// ─────────────────────────────────────────────────────────────────────────────

class SeriesDetailScreen extends StatefulWidget {
  const SeriesDetailScreen({super.key, required this.series});
  final Series series;

  @override
  State<SeriesDetailScreen> createState() => _SeriesDetailScreenState();
}

class _SeriesDetailScreenState extends State<SeriesDetailScreen> {
  int? _season;

  @override
  void initState() {
    super.initState();
    WatchHistory.revision.addListener(_onChanged);
    PlaybackPositionStore.revision.addListener(_onChanged);
  }

  @override
  void dispose() {
    WatchHistory.revision.removeListener(_onChanged);
    PlaybackPositionStore.revision.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => FeatureStrings.t(lang, k);
    final s = widget.series;
    final next = s.continueEpisode;
    final seasons = s.seasons;
    final season = _season ?? (next?.info.season ?? seasons.first);
    final episodes = s.inSeason(season);

    final String cta;
    final SeriesEpisode target;
    if (next == null) {
      target = s.episodes.first;
      cta = t('series_rewatch').replaceAll('{code}', target.info.code);
    } else if (!s.started) {
      target = next;
      cta = t('series_start').replaceAll('{code}', next.info.code);
    } else {
      target = next;
      cta = t('series_continue').replaceAll('{code}', next.info.code);
    }

    final meta = '${_seasonsLabel(lang, seasons.length)} · '
        '${t('series_episodes_n').replaceAll('{n}', '${s.episodes.length}')} · '
        '${t('series_watched_n').replaceAll('{n}', '${s.watchedCount}')}';

    return Scaffold(
      backgroundColor: NfColors.bg,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: SizedBox(
              height: 210 + MediaQuery.of(context).padding.top,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NfAssetThumb(asset: target.asset, width: 640, height: 360),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x4D0E0B1A), NfColors.bg],
                      ),
                    ),
                  ),
                  Positioned(
                    top: MediaQuery.of(context).padding.top + 4,
                    left: 4,
                    child: IconButton(
                      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                      icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white),
                      onPressed: () => Navigator.maybePop(context),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 10,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: nfText(26, weight: FontWeight.w700)),
                        Text(meta, style: nfText(12, color: const Color(0xFFD6D0EE))),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NfPrimaryButton(
                    label: cta,
                    icon: Icons.play_arrow_rounded,
                    onTap: () => playSeriesEpisode(context, s, target),
                  ),
                  const SizedBox(height: 14),
                  if (seasons.length > 1)
                    SizedBox(
                      height: 38,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: seasons.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, i) {
                          final n = seasons[i];
                          final selected = n == season;
                          final done = s.seasonWatched(n);
                          return Material(
                            color: selected ? NfColors.text : NfColors.card,
                            shape: StadiumBorder(
                              side: selected ? BorderSide.none : const BorderSide(color: NfColors.border),
                            ),
                            child: InkWell(
                              customBorder: const StadiumBorder(),
                              onTap: () => setState(() => _season = n),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                child: Center(
                                  child: Text(
                                    '${t('series_season_n').replaceAll('{n}', '$n')}${done ? ' ✔' : ''}',
                                    style: nfText(13,
                                        weight: selected ? FontWeight.w600 : FontWeight.w400,
                                        color: selected ? const Color(0xFF17112B) : NfColors.text),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  if (seasons.length > 1) const SizedBox(height: 14),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverList.separated(
              itemCount: episodes.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) => _EpisodeRow(series: s, episode: episodes[i], lang: lang),
            ),
          ),
        ],
      ),
    );
  }
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({required this.series, required this.episode, required this.lang});
  final Series series;
  final SeriesEpisode episode;
  final String lang;

  @override
  Widget build(BuildContext context) {
    String t(String k) => FeatureStrings.t(lang, k);
    final status = episode.status;
    final total = Duration(seconds: episode.asset.duration);
    final pos = PlaybackPositionStore.positionOf(episode.id);

    final double bar;
    final String meta;
    final Widget tag;
    switch (status) {
      case EpisodeStatus.watched:
        bar = 1;
        meta = t('series_min').replaceAll('{m}', '${(total.inSeconds / 60).ceil()}');
        tag = NfTag(t('series_status_watched'), bg: NfColors.greenBg, fg: NfColors.greenFg);
      case EpisodeStatus.partial:
        final p = pos ?? Duration.zero;
        bar = total.inMilliseconds == 0 ? 0 : p.inMilliseconds / total.inMilliseconds;
        final left = total - p;
        meta = t('series_min_left')
            .replaceAll('{m}', '${(left.isNegative ? 0 : left.inSeconds / 60).ceil()}');
        tag = NfTag(t('series_status_partial'), bg: NfColors.amberBg, fg: NfColors.amberFg);
      case EpisodeStatus.none:
        bar = 0;
        meta = t('series_min').replaceAll('{m}', '${(total.inSeconds / 60).ceil()}');
        tag = NfTag(t('series_status_new'), bg: NfColors.violetBg, fg: NfColors.violetFg);
    }

    return Material(
      color: NfColors.card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => playSeriesEpisode(context, series, episode),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 96,
                  height: 56,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NfAssetThumb(asset: episode.asset, width: 192, height: 112),
                      Align(alignment: Alignment.bottomCenter, child: NfProgressLine(bar)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${episode.info.code} · ${t('series_episode_n').replaceAll('{n}', '${episode.info.episode}')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: nfText(13, weight: FontWeight.w600),
                    ),
                    Text(meta, style: nfText(11, color: NfColors.muted)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              tag,
            ],
          ),
        ),
      ),
    );
  }
}

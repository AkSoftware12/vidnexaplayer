import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../VideoPLayer/4kPlayer/Extras/media_tools.dart';
import '../../ads/ads_manager.dart';
import '../tv/tv_mode.dart';
import 'recap_service.dart';
import 'recap_stats.dart';
import 'recap_strings.dart';

const _purple = Color(0xFF4F14D0);
const _purpleDeep = Color(0xFF240A63);
const _violet = Color(0xFF8B5CF6);
const _gold = Color(0xFFFBBF24);

Future<void> openRecap(BuildContext context, MonthlyRecap recap) {
  RecapService.logViewed(recap);
  return Navigator.push(
    context,
    MaterialPageRoute(
      settings: const RouteSettings(name: 'RecapScreen'),
      builder: (_) => RecapPage(recap: recap),
    ),
  );
}

/// Story-style slides (tap to go on): total hours, top video, top song,
/// favourite time, then the share card. No ads on these screens.
class RecapPage extends StatefulWidget {
  const RecapPage({super.key, required this.recap});

  final MonthlyRecap recap;

  @override
  State<RecapPage> createState() => _RecapPageState();
}

class _RecapPageState extends State<RecapPage> {
  final _cardKey = GlobalKey();
  int _index = 0;
  bool _thumbs = false;
  Uint8List? _thumb;
  bool _busy = false;

  MonthlyRecap get r => widget.recap;

  List<int> get _slides => [
        0,
        if (r.topVideo != null) 1,
        if (r.topSong != null || r.topArtist != null) 2,
        if (r.favouriteHour != null) 3,
        4,
      ];

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final on = p.getBool(RecapService.thumbsKey) ?? false;
      if (mounted) setState(() => _thumbs = on);
      if (on) _loadThumb();
    }).catchError((_) {});
  }

  Future<void> _loadThumb() async {
    final id = r.topVideo?.mediaId;
    if (id == null || _thumb != null) return;
    try {
      final a = await AssetEntity.fromId(id);
      final b = await a?.thumbnailDataWithSize(const ThumbnailSize(480, 270));
      if (mounted && b != null) setState(() => _thumb = b);
    } catch (_) {}
  }

  Future<void> _setThumbs(bool v) async {
    setState(() => _thumbs = v);
    if (v) await _loadThumb();
    try {
      (await SharedPreferences.getInstance()).setBool(RecapService.thumbsKey, v);
    } catch (_) {}
  }

  void _go(int delta) {
    final n = (_index + delta).clamp(0, _slides.length - 1);
    if (n != _index) setState(() => _index = n);
  }

  /// The share card as a 1080×1920 PNG (the card is laid out at 360×640).
  Future<File?> _renderPng() async {
    try {
      final boundary = _cardKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1080 / _ShareCard.width);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) return null;
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/vidnexa_recap_${r.year}_${r.month}.png');
      await f.writeAsBytes(data.buffer.asUint8List(), flush: true);
      return f;
    } catch (e) {
      debugPrint('Recap render failed: $e');
      return null;
    }
  }

  Future<void> _share(String lang) async {
    setState(() => _busy = true);
    final f = await _renderPng();
    if (mounted) setState(() => _busy = false);
    if (f == null) return _toast(RecapStrings.t(lang, 'rc_failed'));
    RecapService.logShared(r);
    AdsManager.skipNextAppOpen();
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'image/png')]));
  }

  Future<void> _save(String lang) async {
    setState(() => _busy = true);
    try {
      final f = await _renderPng();
      if (f == null) throw StateError('render');
      if (!await Gal.hasAccess(toAlbum: true) && !await Gal.requestAccess(toAlbum: true)) {
        throw StateError('permission');
      }
      await MediaTools.instance.saveImage(f.path, dir: 'Vidnexa', name: f.uri.pathSegments.last);
      _toast(RecapStrings.t(lang, 'rc_saved'));
    } catch (e) {
      debugPrint('Recap save failed: $e');
      _toast(RecapStrings.t(lang, 'rc_failed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => RecapStrings.t(lang, k);
    final slides = _slides;
    final slide = slides[_index];
    final month = RecapStrings.monthName(lang, r.month);
    final isLast = slide == 4;

    return Scaffold(
      backgroundColor: _purpleDeep,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [_purple, _purpleDeep],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // Story progress segments + close.
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 4, 0),
                child: Row(
                  children: [
                    for (var i = 0; i < slides.length; i++)
                      Expanded(
                        child: Container(
                          height: 3.5,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          decoration: BoxDecoration(
                            color: i <= _index ? Colors.white : Colors.white24,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  // Right two thirds → next, left third → back (like stories).
                  onTapUp: isLast
                      ? null
                      : (d) => _go(d.localPosition.dx < MediaQuery.sizeOf(context).width / 3 ? -1 : 1),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: KeyedSubtree(
                      key: ValueKey(slide),
                      child: switch (slide) {
                        0 => _TotalSlide(recap: r, lang: lang, month: month),
                        1 => _BigTextSlide(
                            top: t('rc_slide_video_top'),
                            big: r.topVideo!.name,
                            sub: t('rc_slide_video_sub')
                                .replaceAll('{h}', RecapStrings.duration(lang, r.topVideo!.seconds)),
                            icon: Icons.movie_filter_rounded,
                          ),
                        2 => _BigTextSlide(
                            top: t('rc_slide_music_top'),
                            big: r.topSong?.name ?? r.topArtist!.name,
                            sub: r.topArtist == null
                                ? ''
                                : t('rc_slide_music_artist').replaceAll('{a}', r.topArtist!.name),
                            icon: Icons.music_note_rounded,
                          ),
                        3 => _BigTextSlide(
                            top: t('rc_slide_time_top'),
                            big: RecapStrings.hourLabel(lang, r.favouriteHour!),
                            sub: [
                              if (r.favouriteWeekday != null)
                                t('rc_slide_day').replaceAll('{d}', RecapStrings.dayName(lang, r.favouriteWeekday!)),
                              if (r.longestRunSeconds > 0)
                                t('rc_slide_longest')
                                    .replaceAll('{h}', RecapStrings.duration(lang, r.longestRunSeconds)),
                            ].join('\n'),
                            icon: Icons.nights_stay_rounded,
                          ),
                        _ => _ShareSlide(
                            cardKey: _cardKey,
                            recap: r,
                            lang: lang,
                            thumb: _thumbs ? _thumb : null,
                          ),
                      },
                    ),
                  ),
                ),
              ),
              if (isLast)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Column(
                    children: [
                      if (r.topVideo?.mediaId != null && !r.topVideo!.mediaId!.startsWith('fake_'))
                        SwitchListTile(
                          value: _thumbs,
                          onChanged: _busy ? null : _setThumbs,
                          title: Text(t('rc_thumbs'),
                              style: const TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 14)),
                          activeThumbColor: Colors.white,
                          activeTrackColor: _violet,
                          dense: true,
                        ),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _busy ? null : () => _save(lang),
                              icon: const Icon(Icons.download_rounded, color: Colors.white),
                              label: Text(t('rc_save'), style: const TextStyle(color: Colors.white)),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(50),
                                side: const BorderSide(color: Colors.white54),
                                shape: const StadiumBorder(),
                              ),
                            ),
                          ),
                          // No share sheet on Android TV.
                          if (!TvMode.isTv) ...[
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _busy ? null : () => _share(lang),
                              icon: const Icon(Icons.share_rounded),
                              label: Text(t('rc_share')),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(50),
                                backgroundColor: Colors.white,
                                foregroundColor: _purple,
                                shape: const StadiumBorder(),
                              ),
                            ),
                          ),
                          ],
                        ],
                      ),
                    ],
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(t('rc_tap_hint'),
                      style: const TextStyle(fontFamily: 'Poppins', color: Colors.white54, fontSize: 12)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TotalSlide extends StatelessWidget {
  const _TotalSlide({required this.recap, required this.lang, required this.month});

  final MonthlyRecap recap;
  final String lang;
  final String month;

  @override
  Widget build(BuildContext context) {
    String t(String k) => RecapStrings.t(lang, k);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(t('rc_slide_total_top').replaceAll('{month}', month),
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Poppins', color: Colors.white70, fontSize: 18)),
            const SizedBox(height: 8),
            // Counts up from 0.
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: recap.hours),
              duration: const Duration(milliseconds: 1600),
              curve: Curves.easeOutCubic,
              builder: (_, v, _) => Text(
                v >= 10 ? v.round().toString() : v.toStringAsFixed(1),
                style: const TextStyle(
                  fontFamily: 'Poppins',
                  color: Colors.white,
                  fontSize: 96,
                  height: 1.05,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Text(t('rc_hours'),
                style: const TextStyle(
                    fontFamily: 'Poppins', color: _gold, fontSize: 24, fontWeight: FontWeight.w700)),
            const SizedBox(height: 18),
            Text(
              t('rc_slide_total_sub')
                  .replaceAll('{v}', '${recap.videoCount}')
                  .replaceAll('{s}', '${recap.songCount}'),
              style: const TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 16),
            ),
          ],
        ),
      ),
    );
  }
}

class _BigTextSlide extends StatelessWidget {
  const _BigTextSlide({required this.top, required this.big, required this.sub, required this.icon});

  final String top;
  final String big;
  final String sub;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Icon(icon, color: _gold, size: 42),
            ),
            const SizedBox(height: 22),
            Text(top, style: const TextStyle(fontFamily: 'Poppins', color: Colors.white70, fontSize: 18)),
            const SizedBox(height: 10),
            Text(
              big,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Poppins',
                color: Colors.white,
                fontSize: 34,
                height: 1.15,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(sub,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 15, height: 1.5)),
            ],
          ],
        ),
      ),
    );
  }
}

class _ShareSlide extends StatelessWidget {
  const _ShareSlide({required this.cardKey, required this.recap, required this.lang, this.thumb});

  final GlobalKey cardKey;
  final MonthlyRecap recap;
  final String lang;
  final Uint8List? thumb;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(12),
        // The card is always laid out at 360×640 and scaled to fit here, so
        // the saved PNG looks the same on every phone.
        child: FittedBox(
          child: RepaintBoundary(
            key: cardKey,
            child: _ShareCard(recap: recap, lang: lang, thumb: thumb),
          ),
        ),
      ),
    );
  }
}

/// The 9:16 card that becomes the shared PNG. Names only; a thumbnail only
/// when the user turned thumbnails on.
class _ShareCard extends StatelessWidget {
  const _ShareCard({required this.recap, required this.lang, this.thumb});

  static const double width = 360;
  static const double height = 640;

  final MonthlyRecap recap;
  final String lang;
  final Uint8List? thumb;

  @override
  Widget build(BuildContext context) {
    String t(String k) => RecapStrings.t(lang, k);
    final month = RecapStrings.monthName(lang, recap.month);
    const label = TextStyle(fontFamily: 'Poppins', color: Colors.white60, fontSize: 11, letterSpacing: 0.6);
    const value = TextStyle(
        fontFamily: 'Poppins', color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700, height: 1.2);

    Widget row(String l, String v) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.toUpperCase(), style: label),
              const SizedBox(height: 2),
              Text(v, maxLines: 2, overflow: TextOverflow.ellipsis, style: value),
            ],
          ),
        );

    return Container(
      width: width,
      height: height,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF6D28D9), _purple, _purpleDeep],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          // Soft circles for depth (drawn in code, no images).
          Positioned(top: -60, right: -60, child: _circle(200, 0.10)),
          Positioned(bottom: 90, left: -80, child: _circle(220, 0.07)),
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 30, 26, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Image.asset('assets/appblue.png', width: 34, height: 34),
                    const SizedBox(width: 10),
                    const Text('Vidnexa',
                        style: TextStyle(
                            fontFamily: 'Poppins', color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                  ],
                ),
                const SizedBox(height: 26),
                Text(t('rc_card_label').replaceAll('{month}', month.toUpperCase()),
                    style: const TextStyle(
                        fontFamily: 'Poppins',
                        color: _gold,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2)),
                Text(
                  recap.hours >= 10 ? recap.hours.round().toString() : recap.hours.toStringAsFixed(1),
                  style: const TextStyle(
                      fontFamily: 'Poppins', color: Colors.white, fontSize: 88, height: 1.1, fontWeight: FontWeight.w800),
                ),
                Text(t('rc_card_hours'),
                    style: const TextStyle(fontFamily: 'Poppins', color: Colors.white70, fontSize: 15)),
                const SizedBox(height: 8),
                Text(
                  '${recap.videoCount} ${t('rc_card_videos')} · ${recap.songCount} ${t('rc_card_songs')}',
                  style: const TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 14),
                ),
                const SizedBox(height: 24),
                if (thumb != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.memory(thumb!, width: 308, height: 120, fit: BoxFit.cover),
                  ),
                  const SizedBox(height: 10),
                ],
                row(t('rc_card_top_video'), recap.topVideo?.name ?? t('rc_none')),
                row(t('rc_card_top_song'),
                    [recap.topSong?.name, recap.topArtist?.name].whereType<String>().join(' · ').ifEmpty(t('rc_none'))),
                row(
                  t('rc_card_time'),
                  [
                    if (recap.favouriteHour != null) RecapStrings.hourLabel(lang, recap.favouriteHour!),
                    if (recap.favouriteWeekday != null) RecapStrings.dayName(lang, recap.favouriteWeekday!),
                  ].join(' · ').ifEmpty(t('rc_none')),
                ),
                const Spacer(),
                Center(
                  child: Text(t('rc_footer'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontFamily: 'Poppins', color: Colors.white60, fontSize: 10.5)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget _circle(double size, double alpha) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: alpha)),
      );
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

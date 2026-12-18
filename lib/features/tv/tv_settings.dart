import 'dart:io';

import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../Billing/paywall_screen.dart';
import '../../DarkMode/dark_mode.dart';
import '../../Home/HomeScreen/hidden_folders.dart';
import '../../LocalMusic/AUDIOCONTROLLER/global_audio_controller.dart';
import '../../NotifyListeners/LanguageProvider/language_picker_sheet.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../VideoPLayer/4kPlayer/Extras/player_prefs.dart';
import '../audio_lang/audio_language.dart';
import '../bt_delay/bt_delay.dart';
import '../kids/kids_mode.dart';
import '../kids/kids_pin.dart';
import 'tv_library.dart';
import 'tv_photos.dart';
import 'tv_prefs.dart';
import 'tv_usb.dart';
import 'tv_ui.dart';

/// Settings: five sections on top, every option with its value; OK changes
/// it. Options the phone app already has use the phone's own setting
/// (seek step, audio language, audio sync, hidden folders, theme, Kids PIN,
/// language); the rest are TV settings ([TvPrefs]).
class TvSettingsTab extends StatefulWidget {
  const TvSettingsTab({super.key});

  @override
  State<TvSettingsTab> createState() => _TvSettingsTabState();
}

class _TvSettingsTabState extends State<TvSettingsTab> {
  int _section = 0;
  String? _cacheSize;
  final TvPrefs _p = TvPrefs.instance;

  @override
  void initState() {
    super.initState();
    _p.load().then((_) => _refresh());
    AudioLangPrefs.instance.ensureLoaded().then((_) => _refresh());
    BtDelayService.instance.load().then((_) => _refresh());
    KidsMode.instance.load().then((_) => _refresh());
    VideoPlayerPrefs.instance.ensureLoaded().then((_) => _refresh());
    _measureCache();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  static Future<int> _dirSize(Directory d) async {
    var n = 0;
    try {
      await for (final e in d.list(recursive: true, followLinks: false)) {
        if (e is File) n += await e.length();
      }
    } catch (_) {}
    return n;
  }

  Future<void> _measureCache() async {
    try {
      final size = await _dirSize(await getTemporaryDirectory());
      if (mounted) setState(() => _cacheSize = tvBytes(size));
    } catch (_) {}
  }

  Future<void> _clearCache(String lang) async {
    final dir = await getTemporaryDirectory();
    final before = await _dirSize(dir);
    TvLibrary.clearThumbs();
    TvPhotoSource.repo.releaseMemory();
    PaintingBinding.instance.imageCache.clear();
    await GlobalAudioController().clearArtworkCache();
    try {
      await PhotoManager.clearFileCache();
    } catch (_) {}
    final after = await _dirSize(dir);
    if (!mounted) return;
    tvToast(context, TvStrings.t(lang, 'tv_cache_done').replaceAll('{size}', tvBytes((before - after).clamp(0, before))));
    await _measureCache();
  }

  Future<void> _syncDialog(String lang) async {
    await showDialog<void>(context: context, builder: (_) => _SyncDialog(lang: lang));
    _refresh();
  }

  Future<void> _kidsLock(String lang) async {
    final kids = KidsMode.instance;
    await kids.load();
    if (!mounted) return;
    final ok = kids.hasPin ? await askKidsPin(context, lang) : await setKidsPin(context, lang);
    if (!ok || !mounted) return;
    final picked = await tvPickFolders(context, lang, TvStrings.t(lang, 'tv_kids_lock'), _p.locked.value);
    if (picked == null) return;
    await _p.setLocked(picked);
    _p.unlocked = false;
    TvLibrary.instance.touch();
    _refresh();
  }

  Future<void> _hiddenFolders(String lang) async {
    final folders = TvLibrary.instance.allVideoFolders;
    final hidden = {for (final f in folders) if (HiddenFolders.isHidden(tvBucketId(f.path))) f.path};
    final picked = await tvPickFolders(context, lang, TvStrings.t(lang, 'tv_hidden'), hidden);
    if (picked == null) return;
    for (final f in folders) {
      final id = tvBucketId(f.path);
      if (picked.contains(f.path) && !HiddenFolders.isHidden(id)) await HiddenFolders.hide(id);
      if (!picked.contains(f.path) && HiddenFolders.isHidden(id)) await HiddenFolders.unhide(id);
    }
    _refresh();
  }

  Future<void> _feedback(String lang) async {
    const mail = 'vidnexaplayer@gmail.com';
    var opened = false;
    try {
      opened = await launchUrl(Uri(scheme: 'mailto', path: mail, query: 'subject=App Feedback (TV)'));
    } catch (_) {}
    // Most TVs have no mail app: show the address instead.
    if (!opened && mounted) tvToast(context, TvStrings.t(lang, 'tv_feedback_mail').replaceAll('{mail}', mail));
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => TvStrings.t(lang, k);
    String onOff(bool v) => t(v ? 'tv_on' : 'tv_off');
    String secs(int n) => n == 0 ? t('tv_off') : t('tv_secs').replaceAll('{n}', '$n');
    String mins(int n) => n == 0 ? t('tv_off') : t('tv_mins').replaceAll('{n}', '$n');
    String langName(String? code) => audioLanguageFor(code)?.label ?? t('tv_as_file');
    Future<void> cycle(ValueNotifier<int> n, List<int> choices) async {
      await _p.setInt(n, TvPrefs.next(choices, n.value));
      _refresh();
    }

    Future<void> flip(ValueNotifier<bool> n) async {
      await _p.setBool(n, !n.value);
      _refresh();
    }

    final theme = context.watch<ThemeProvider>();
    final bt = BtDelayService.instance;
    final sections = [t('tv_set_video'), t('tv_set_audio'), t('tv_set_screen'), t('tv_set_storage'), t('tv_set_more')];
    final rows = <Widget>[
      ...switch (_section) {
        0 => [
            _SetRow(t('tv_sub_size'), t('tv_sub_size_sub'), t('tv_size_${_p.subSize.value}'),
                () => cycle(_p.subSize, const [0, 1, 2, 3])),
            _SetRow(t('tv_sub_color'), '', t('tv_color_${_p.subColor.value}'), () => cycle(_p.subColor, const [0, 1, 2, 3])),
            _SetRow(t('tv_sub_lang'), t('tv_sub_lang_sub'), langName(_p.subLang.value), () async {
              final c = await tvPickLanguage(context, lang, t('tv_sub_lang'), _p.subLang.value);
              if (c != null) await _p.setSubLang(c.isEmpty ? null : c);
              _refresh();
            }),
            _SetRow(t('tv_audio_lang'), t('tv_audio_lang_sub'), langName(AudioLangPrefs.instance.preferred.value), () async {
              final c = await tvPickLanguage(context, lang, t('tv_audio_lang'), AudioLangPrefs.instance.preferred.value);
              if (c != null) await AudioLangPrefs.instance.setPreferred(c.isEmpty ? null : c);
              _refresh();
            }),
            _SetRow(t('tv_auto_next'), t('tv_auto_next_sub'), secs(_p.autoNext.value),
                () => cycle(_p.autoNext, TvPrefs.autoNextChoices)),
            _SetRow(t('tv_resume'), t('tv_resume_sub'), onOff(_p.resume.value), () => flip(_p.resume)),
            _SetRow(t('tv_seek'), t('tv_seek_sub'), secs(VideoPlayerPrefs.instance.seekSeconds.value), () async {
              await VideoPlayerPrefs.instance.setSeekSeconds(TvPrefs.next(const [10, 15, 30], VideoPlayerPrefs.instance.seekSeconds.value));
              _refresh();
            }),
          ],
        1 => [
            _SetRow(t('tv_sync'), t('tv_sync_sub'), t('tv_ms').replaceAll('{n}', '${delayFor(bt.route.value, bt.devices.value)}'),
                () => _syncDialog(lang)),
            _SetRow(t('tv_night'), t('tv_night_sub'), onOff(_p.night.value), () => flip(_p.night)),
            _SetRow(t('tv_boost'), t('tv_boost_sub'), '${_p.boost.value}%', () => cycle(_p.boost, TvPrefs.boostChoices)),
          ],
        2 => [
            _SetRow(t('tv_theme'), t('tv_theme_sub'), t('tv_theme_${theme.themeMode.name}'), () {
              final m = theme.themeMode;
              theme.setMode(m == ThemeMode.light ? ThemeMode.dark : (m == ThemeMode.dark ? ThemeMode.system : ThemeMode.light));
            }),
            _SetRow(t('tv_screensaver'), t('tv_screensaver_sub'), mins(_p.screensaver.value),
                () => cycle(_p.screensaver, TvPrefs.screensaverChoices)),
            _SetRow(t('tv_slide_speed'), '', secs(_p.slideSecs.value), () => cycle(_p.slideSecs, TvPrefs.slideChoices)),
            _SetRow(t('tv_overscan'), t('tv_overscan_sub'), onOff(_p.overscan.value), () => flip(_p.overscan)),
          ],
        3 => [
            _SetRow(t('tv_open_usb'), '', onOff(_p.openUsb.value), () => flip(_p.openUsb)),
            _SetRow(
              t('tv_hidden'),
              t('tv_hidden_sub'),
              t('tv_n_folders').replaceAll('{n}',
                  '${TvLibrary.instance.allVideoFolders.where((f) => HiddenFolders.isHidden(tvBucketId(f.path))).length}'),
              () => _hiddenFolders(lang),
            ),
            _SetRow(t('tv_cache'), t('tv_cache_sub').replaceAll('{size}', _cacheSize ?? '…'), _cacheSize ?? '…',
                () => _clearCache(lang)),
          ],
        _ => [
            _SetRow(
              t('tv_kids_lock'),
              t('tv_kids_lock_sub'),
              _p.locked.value.isEmpty ? t('tv_off') : t('tv_n_folders').replaceAll('{n}', '${_p.locked.value.length}'),
              () => _kidsLock(lang),
            ),
            _SetRow(t('tv_sleep'), t('tv_sleep_sub'), mins(_p.sleep.value), () => cycle(_p.sleep, TvPrefs.sleepChoices)),
            _SetRow(t('tv_language'), '', lang.toUpperCase(), () => showLanguagePickerSheet(context)),
            _SetRow(t('tv_premium'), '', '', () => PaywallScreen.show(context)),
            _SetRow(t('tv_feedback'), '', '', () => _feedback(lang)),
            FutureBuilder<PackageInfo>(
              future: PackageInfo.fromPlatform(),
              builder: (_, s) => _SetRow(t('tv_about'), 'Vidnexa Player', 'v${s.data?.version ?? ''}', () {}),
            ),
          ],
      },
    ];

    return ListView(clipBehavior: Clip.none, padding: const EdgeInsets.fromLTRB(4, 0, 30, 40), children: [
      Text(t('tv_settings'), style: tvStyle(76, weight: FontWeight.w800)),
      const SizedBox(height: 20),
      SizedBox(
        height: 110,
        child: TvRow(
          child: ListView(scrollDirection: Axis.horizontal, clipBehavior: Clip.none, padding: const EdgeInsets.symmetric(vertical: 12), children: [
            for (var i = 0; i < sections.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 20),
                child: TvFocusable(
                  radius: 40,
                  onFocus: () => setState(() => _section = i),
                  onTap: () => setState(() => _section = i),
                  child: TvPill(sections[i], selected: _section == i),
                ),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 18),
      ...rows,
      const SizedBox(height: 20),
      Text(t('tv_set_hint'), style: tvStyle(24, color: Colors.white60)),
    ]);
  }
}

class _SetRow extends StatelessWidget {
  const _SetRow(this.title, this.sub, this.value, this.onTap);
  final String title;
  final String sub;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: TvFocusable(
        radius: 30,
        scale: 1.02,
        onTap: onTap,
        child: Container(
          color: kTvCard,
          padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 20),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tvStyle(34, weight: FontWeight.w700)),
                if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: tvStyle(24, color: Colors.white70)),
              ]),
            ),
            if (value.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
                decoration: BoxDecoration(color: kTvChip, borderRadius: BorderRadius.circular(18)),
                child: Text(value, style: tvStyle(30, weight: FontWeight.w800)),
              ),
          ]),
        ),
      ),
    );
  }
}

/// A list dialog on the design canvas: [build] gives the rows.
Future<T?> _tvListDialog<T>(BuildContext context, String title, List<Widget> Function(BuildContext, StateSetter) build,
    {Widget Function(BuildContext)? footer}) {
  return showDialog<T>(
    context: context,
    builder: (_) => Dialog(
      backgroundColor: Colors.transparent,
      child: TvCanvas(
        child: Center(
          child: Container(
            width: 1150,
            height: 900,
            padding: const EdgeInsets.all(46),
            decoration: BoxDecoration(color: const Color(0xFF230A7A), borderRadius: BorderRadius.circular(40)),
            child: StatefulBuilder(
              builder: (context, setState) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: kTvTitle),
                const SizedBox(height: 24),
                Expanded(child: ListView(clipBehavior: Clip.none, padding: const EdgeInsets.all(8), children: build(context, setState))),
                if (footer != null) footer(context),
              ]),
            ),
          ),
        ),
      ),
    ),
  );
}

Widget _pickRow(String label, bool on, VoidCallback onTap, {bool autofocus = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TvFocusable(
        radius: 24,
        scale: 1.02,
        autofocus: autofocus,
        onTap: onTap,
        child: Container(
          color: on ? kTvPurple : kTvCard,
          padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 18),
          child: Row(children: [
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: tvStyle(30))),
            if (on) const Icon(Icons.check_rounded, color: Colors.white, size: 38),
          ]),
        ),
      ),
    );

/// Picks a language: '' = as the file says, else a two-letter code.
Future<String?> tvPickLanguage(BuildContext context, String lang, String title, String? current) {
  return _tvListDialog<String>(context, title, (ctx, _) => [
        _pickRow(TvStrings.t(lang, 'tv_as_file'), current == null, () => Navigator.pop(ctx, ''), autofocus: current == null),
        for (final l in kAudioLanguages)
          _pickRow(l.label, current == l.code, () => Navigator.pop(ctx, l.code), autofocus: current == l.code),
      ]);
}

/// Picks video folders (paths); null when Back closed it unchanged.
Future<Set<String>?> tvPickFolders(BuildContext context, String lang, String title, Set<String> selected) {
  final picked = {...selected};
  final folders = TvLibrary.instance.allVideoFolders;
  return _tvListDialog<Set<String>>(
    context,
    title,
    (ctx, setState) => [
      if (folders.isEmpty) Text(TvStrings.t(lang, 'tv_empty'), style: kTvMuted),
      for (final (i, f) in folders.indexed)
        _pickRow(
          '${f.name}  ·  ${TvStrings.t(lang, 'tv_videos_n').replaceAll('{n}', '${f.items.length}')}',
          picked.contains(f.path),
          () => setState(() => picked.contains(f.path) ? picked.remove(f.path) : picked.add(f.path)),
          autofocus: i == 0,
        ),
    ],
    footer: (ctx) => Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Align(
        alignment: Alignment.centerRight,
        child: TvFocusable(
          radius: 40,
          onTap: () => Navigator.pop(ctx, picked),
          child: TvPill(TvStrings.t(lang, 'tv_done'), selected: true),
        ),
      ),
    ),
  );
}

/// Audio sync for what the TV plays through now (the phone's per-output
/// value, see BtDelayService): −/+ 50 ms, or back to 0.
class _SyncDialog extends StatefulWidget {
  const _SyncDialog({required this.lang});
  final String lang;

  @override
  State<_SyncDialog> createState() => _SyncDialogState();
}

class _SyncDialogState extends State<_SyncDialog> {
  final BtDelayService _bt = BtDelayService.instance;

  int get _ms => delayFor(_bt.route.value, _bt.devices.value);

  Future<void> _set(int ms) async {
    await _bt.remember(_bt.route.value, ms.clamp(-2000, 2000));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    String t(String k) => TvStrings.t(widget.lang, k);
    Widget b(String label, VoidCallback onTap, {bool autofocus = false}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TvFocusable(radius: 40, autofocus: autofocus, onTap: onTap, child: TvPill(label)),
        );
    return Dialog(
      backgroundColor: Colors.transparent,
      child: TvCanvas(
        child: Center(
          child: Container(
            width: 1000,
            padding: const EdgeInsets.all(50),
            decoration: BoxDecoration(color: const Color(0xFF230A7A), borderRadius: BorderRadius.circular(40)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(t('tv_sync'), style: kTvTitle),
              const SizedBox(height: 10),
              Text(t('tv_sync_sub'), style: kTvMuted),
              const SizedBox(height: 30),
              Text(t('tv_ms').replaceAll('{n}', '$_ms'), style: tvStyle(80, weight: FontWeight.w800)),
              const SizedBox(height: 30),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                b('− 50 ms', () => _set(_ms - 50), autofocus: true),
                b('0', () => _set(0)),
                b('+ 50 ms', () => _set(_ms + 50)),
                b(t('tv_done'), () => Navigator.pop(context)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

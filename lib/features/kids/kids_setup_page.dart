import 'package:videoplayer/Utils/pm_filter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../tv/tv_mode.dart';
import 'kids_clock.dart';
import 'kids_home_page.dart';
import 'kids_mode.dart';
import 'kids_pin.dart';
import 'kids_strings.dart';

/// Opens Kids Mode: straight to the child's screen when it is set up,
/// otherwise the setup page.
Future<void> openKidsMode(BuildContext context) async {
  await KidsMode.instance.load();
  if (!context.mounted) return;
  if (KidsMode.instance.isSetUp) {
    await startKidsMode(context);
  } else {
    await Navigator.push(
      context,
      MaterialPageRoute(settings: const RouteSettings(name: 'KidsSetupScreen'), builder: (_) => const KidsSetupPage()),
    );
  }
}

/// Settings → Kids Mode.
class KidsSetupPage extends StatefulWidget {
  const KidsSetupPage({super.key});

  @override
  State<KidsSetupPage> createState() => _KidsSetupPageState();
}

class _KidsSetupPageState extends State<KidsSetupPage> {
  List<(AssetPathEntity, int)>? _albums;
  late KidsSettings _s = KidsMode.instance.settings.value;
  bool _hasPin = false;

  @override
  void initState() {
    super.initState();
    KidsMode.instance.load().then((_) {
      if (!mounted) return;
      setState(() {
        _s = KidsMode.instance.settings.value;
        _hasPin = KidsMode.instance.hasPin;
      });
    });
    _loadAlbums();
  }

  Future<void> _loadAlbums() async {
    try {
      final ps = await PhotoManager.requestPermissionExtend();
      if (!ps.hasAccess) return setState(() => _albums = const []);
      final list = await PhotoManager.getAssetPathList(type: RequestType.video, filterOption: await PmFilter.option());
      final out = <(AssetPathEntity, int)>[];
      for (final a in list) {
        if (a.isAll) continue;
        out.add((a, await a.assetCountAsync));
      }
      if (mounted) setState(() => _albums = out);
    } catch (_) {
      if (mounted) setState(() => _albums = const []);
    }
  }

  Future<void> _save() => KidsMode.instance.saveSettings(_s);

  void _update(KidsSettings s) {
    setState(() => _s = s);
    _save();
  }

  Future<void> _togglePinning(bool on, String lang) async {
    if (on) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(KidsStrings.t(lang, 'kd_pinning')),
          content: Text(KidsStrings.t(lang, 'kd_pinning_sub')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('✕')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
          ],
        ),
      );
      if (ok != true) return;
    }
    _update(_s.copyWith(screenPinning: on));
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => KidsStrings.t(lang, k);
    final canStart = _hasPin && _s.folders.isNotEmpty;
    const head = TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w800, fontSize: 15);

    String limitLabel(int m) => m == 0
        ? t('kd_no_limit')
        : m < 60
            ? t('kd_min_n').replaceAll('{n}', '$m')
            : m == 60
                ? t('kd_hour_1')
                : t('kd_hours_n').replaceAll('{n}', '${m ~/ 60}');

    Widget card(IconData icon, String title, List<Widget> children, {String? warn}) => Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            boxShadow: const [BoxShadow(color: Color(0x14064DC8), blurRadius: 14, offset: Offset(0, 6))],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: kKidsBlue.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(10)),
                  child: Icon(icon, color: kKidsBlue, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(title, style: head)),
              ]),
              if (warn != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 44),
                  child: Text(warn, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                ),
              const SizedBox(height: 6),
              ...children,
            ],
          ),
        );

    // Kids Mode has its own fixed light look (white cards on a light blue
    // page), so it must not inherit the app theme's text colours — with a dark
    // app theme the text turned white on the white cards. Same base as the
    // Kids home screen.
    return Theme(
      data: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: kKidsBlue).copyWith(primary: kKidsBlue),
        scaffoldBackgroundColor: kKidsBg,
        fontFamily: 'Poppins',
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.all(Colors.white),
          trackColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? kKidsBlue : null),
        ),
      ),
      child: Scaffold(
        backgroundColor: kKidsBg,
        body: Column(
          children: [
            // Hero header in the Home screen's blues.
            Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                gradient: kKidsGradient,
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(30)),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 4, 18, 20),
                  child: Row(children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                      onPressed: () => Navigator.maybePop(context),
                    ),
                    Container(
                      width: 52,
                      height: 52,
                      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                      child: const Icon(Icons.child_care_rounded, color: kKidsBlue, size: 32),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(t('kd_title'),
                            style: const TextStyle(fontFamily: 'Poppins', fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
                        Text(t('kd_settings_sub'),
                            style: const TextStyle(fontFamily: 'Poppins', fontSize: 13, color: Colors.white70)),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                children: [
                  card(Icons.folder_rounded, t('kd_folders'), warn: _s.folders.isEmpty ? t('kd_folders_need') : null, [
                    if (_albums == null)
                      const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
                    else
                      for (final (a, n) in _albums!)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: _s.folders.contains(a.id),
                          activeColor: kKidsBlue,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          title: Text(a.name, style: const TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w600)),
                          subtitle: Text(t('kd_videos_n').replaceAll('{n}', '$n')),
                          onChanged: (v) {
                            final f = [..._s.folders]..remove(a.id);
                            if (v == true) f.add(a.id);
                            _update(_s.copyWith(folders: f));
                          },
                        ),
                  ]),
                  card(Icons.timer_rounded, t('kd_daily'), [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final m in kKidsLimits)
                          GestureDetector(
                            onTap: () => _update(_s.copyWith(limitMinutes: m)),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              decoration: BoxDecoration(
                                gradient: _s.limitMinutes == m ? kKidsGradient : null,
                                color: _s.limitMinutes == m ? null : kKidsBg,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(limitLabel(m),
                                  style: TextStyle(
                                    fontFamily: 'Poppins',
                                    fontWeight: FontWeight.w700,
                                    color: _s.limitMinutes == m ? Colors.white : kKidsBlueDark,
                                  )),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                  ]),
                  card(Icons.shield_rounded, t('kd_pin_parent'), [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.pin_rounded, color: kKidsBlue),
                      title: Text(t('kd_pin'), style: const TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w600)),
                      subtitle: Text(_hasPin ? t('kd_pin_set') : t('kd_pin_need')),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () async {
                        final ok = await setKidsPin(context, lang);
                        if (ok && mounted) setState(() => _hasPin = true);
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _s.biometricExit,
                      title: Text(t('kd_bio')),
                      onChanged: (v) => _update(_s.copyWith(biometricExit: v)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _s.volumeCapOn,
                      title: Text(t('kd_volume')),
                      subtitle: Text(t('kd_volume_sub').replaceAll('{n}', '${(_s.volumeCap * 100).round()}')),
                      onChanged: (v) => _update(_s.copyWith(volumeCapOn: v)),
                    ),
                    if (_s.volumeCapOn)
                      Slider(
                        value: _s.volumeCap,
                        min: 0.2,
                        max: 1,
                        divisions: 8,
                        activeColor: kKidsBlue,
                        label: '${(_s.volumeCap * 100).round()}%',
                        onChanged: (v) => setState(() => _s = _s.copyWith(volumeCap: v)),
                        onChangeEnd: (_) => _save(),
                      ),
                    // Screen pinning is a phone thing; not offered on Android TV.
                    if (!TvMode.isTv)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _s.screenPinning,
                        title: Text(t('kd_pinning')),
                        subtitle: Text(t('kd_pinning_sub'), maxLines: 2, overflow: TextOverflow.ellipsis),
                        onChanged: (v) => _togglePinning(v, lang),
                      ),
                  ]),
                ],
              ),
            ),
            // Start button, always in reach.
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Opacity(
                  opacity: canStart ? 1 : 0.45,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: kKidsGradient,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: const [BoxShadow(color: Color(0x55025FED), blurRadius: 14, offset: Offset(0, 6))],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      shape: const StadiumBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: canStart
                            ? () async {
                                await _save();
                                if (context.mounted) await startKidsMode(context);
                              }
                            : null,
                        child: SizedBox(
                          height: 56,
                          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            const Icon(Icons.child_care_rounded, color: Colors.white),
                            const SizedBox(width: 10),
                            Text(t('kd_start'),
                                style: const TextStyle(fontFamily: 'Poppins', fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

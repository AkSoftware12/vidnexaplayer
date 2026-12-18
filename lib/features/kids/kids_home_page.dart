import 'package:videoplayer/Utils/pm_filter.dart';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';

import '../../Home/HomeBottomnavigation/home_bottomNavigation.dart';
import '../../LocalMusic/AUDIOCONTROLLER/global_audio_controller.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../common/nf_ui.dart';
import 'kids_clock.dart';
import 'kids_mode.dart';
import 'kids_pin.dart';
import 'kids_player_page.dart';
import 'kids_strings.dart';

/// Turns Kids Mode on and replaces the whole app with the child's screen,
/// so Back can't reach the normal app.
Future<void> startKidsMode(BuildContext context) async {
  try {
    GlobalAudioController().pause(); // no music under the child's video
  } catch (_) {}
  await KidsMode.instance.start();
  if (!context.mounted) return;
  await Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
    MaterialPageRoute(settings: const RouteSettings(name: 'KidsHomeScreen'), builder: (_) => const KidsHomePage()),
    (_) => false,
  );
}

/// Asks for the PIN, then leaves Kids Mode back to the normal Home.
Future<void> exitKidsMode(BuildContext context, String lang) async {
  if (!await askKidsPin(context, lang)) return;
  await KidsMode.instance.exit();
  if (!context.mounted) return;
  await Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
    MaterialPageRoute(settings: const RouteSettings(name: 'HomeScreen'), builder: (_) => const HomeBottomNavigation()),
    (_) => false,
  );
}

/// The child's screen: light theme, big thumbnails, only the chosen
/// folders. No search, settings, menus, delete, share, cast or ads.
class KidsHomePage extends StatefulWidget {
  const KidsHomePage({super.key});

  @override
  State<KidsHomePage> createState() => _KidsHomePageState();
}

class _KidsHomePageState extends State<KidsHomePage> {
  List<AssetPathEntity> _folders = const [];
  final Map<String, List<AssetEntity>> _videos = {};
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await KidsMode.instance.load();
    final ids = KidsMode.instance.settings.value.folders.toSet();
    try {
      final all = await PhotoManager.getAssetPathList(type: RequestType.video, filterOption: await PmFilter.option());
      final picked = all.where((a) => ids.contains(a.id)).toList();
      if (mounted) setState(() => _folders = picked);
      if (picked.isNotEmpty) await _loadFolder(0);
    } catch (_) {}
  }

  Future<void> _loadFolder(int i) async {
    final f = _folders[i];
    if (_videos.containsKey(f.id)) return;
    final n = await f.assetCountAsync;
    final list = await f.getAssetListRange(start: 0, end: n);
    if (mounted) setState(() => _videos[f.id] = list);
  }

  Future<void> _play(List<AssetEntity> list, int index, String lang) async {
    // The app's own player, limited for a child.
    await playForKids(context, list, index);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;

    return PopScope(
      canPop: false,
      // Back never leaves Kids Mode; it asks for the parent's PIN.
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) exitKidsMode(context, lang);
      },
      child: Theme(
        data: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: kKidsBlue),
          scaffoldBackgroundColor: kKidsBg,
          fontFamily: 'Poppins',
        ),
        child: Scaffold(
          body: Column(
            children: [
              _Header(lang: lang, onExit: () => exitKidsMode(context, lang)),
              if (_folders.length > 1)
                SizedBox(
                  height: 62,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                    itemCount: _folders.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (_, i) => _FolderPill(
                      label: _folders[i].name,
                      selected: i == _tab,
                      onTap: () {
                        setState(() => _tab = i);
                        _loadFolder(i);
                      },
                    ),
                  ),
                ),
              Expanded(child: _grid(lang)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _grid(String lang) {
    if (_folders.isEmpty) return const Center(child: CircularProgressIndicator(color: kKidsBlue));
    final list = _videos[_folders[_tab].id];
    if (list == null) return const Center(child: CircularProgressIndicator(color: kKidsBlue));
    if (list.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.video_library_rounded, size: 64, color: kKidsSky),
          const SizedBox(height: 8),
          Text(KidsStrings.t(lang, 'kd_empty'), style: const TextStyle(fontSize: 18, color: kKidsBlueDark)),
        ]),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 0.86,
      ),
      itemCount: list.length,
      itemBuilder: (_, i) => _KidsTile(asset: list[i], onTap: () => _play(list, i, lang)),
    );
  }
}

/// Blue gradient header (the Home screen's colours) with the title, the
/// parent's exit chip and today's time left.
class _Header extends StatelessWidget {
  const _Header({required this.lang, required this.onExit});

  final String lang;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    String t(String k) => KidsStrings.t(lang, k);
    return Container(
      decoration: const BoxDecoration(
        gradient: kKidsGradient,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
        boxShadow: [BoxShadow(color: Color(0x33025FED), blurRadius: 18, offset: Offset(0, 8))],
      ),
      child: Stack(
        children: [
          // Soft bubbles for a playful look (drawn, no images).
          Positioned(right: -30, top: -20, child: _bubble(130, 0.10)),
          Positioned(left: -40, bottom: -50, child: _bubble(140, 0.08)),
          Positioned(right: 90, bottom: 18, child: _bubble(26, 0.18)),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 14, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                        child: const Icon(Icons.child_care_rounded, color: kKidsBlue, size: 30),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(t('kd_title'),
                            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
                      ),
                      Material(
                        color: Colors.white.withValues(alpha: 0.18),
                        shape: const StadiumBorder(),
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: onExit,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            child: Row(children: [
                              const Icon(Icons.lock_rounded, size: 16, color: Colors.white),
                              const SizedBox(width: 6),
                              Text(t('kd_exit'),
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                            ]),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const _TimeLeftCard(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _bubble(double size, double alpha) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: alpha)),
      );
}

class _TimeLeftCard extends StatelessWidget {
  const _TimeLeftCard();

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    return ValueListenableBuilder<KidsUsage>(
      valueListenable: KidsMode.instance.usage,
      builder: (_, _, _) {
        final limit = KidsMode.instance.settings.value.limitMinutes;
        final u = KidsMode.instance.today;
        final left = u.remainingSeconds(limit);
        return Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: kKidsYellow.withValues(alpha: 0.25), shape: BoxShape.circle),
                child: const Icon(Icons.timer_rounded, color: Color(0xFFF59E0B)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      left == null
                          ? KidsStrings.t(lang, 'kd_unlimited')
                          : KidsStrings.t(lang, 'kd_left').replaceAll('{t}', KidsStrings.left(lang, left)),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: kKidsBlueDark),
                    ),
                    if (left != null) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: 1 - u.fractionUsed(limit),
                          minHeight: 10,
                          color: kKidsYellow,
                          backgroundColor: kKidsBlue.withValues(alpha: 0.10),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FolderPill extends StatelessWidget {
  const _FolderPill({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: selected ? kKidsGradient : null,
          color: selected ? null : Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? Colors.transparent : kKidsSky.withValues(alpha: 0.5)),
          boxShadow: selected
              ? const [BoxShadow(color: Color(0x40025FED), blurRadius: 10, offset: Offset(0, 4))]
              : const [],
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 15, fontWeight: FontWeight.w800, color: selected ? Colors.white : kKidsBlue)),
      ),
    );
  }
}

class _KidsTile extends StatelessWidget {
  const _KidsTile({required this.asset, required this.onTap});

  final AssetEntity asset;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = (asset.title ?? '').replaceFirst(RegExp(r'\.[^.]+$'), '');
    final d = asset.videoDuration;
    final len = '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [BoxShadow(color: Color(0x1A064DC8), blurRadius: 14, offset: Offset(0, 6))],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        FutureBuilder<Uint8List?>(
                          // Cached + error-safe: a rebuild no longer decodes again.
                          future: NfAssetThumb.load(asset, 400, 300),
                          builder: (_, s) => s.data == null
                              ? Container(color: kKidsSky.withValues(alpha: 0.25))
                              : Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true),
                        ),
                        Positioned(
                          left: 8,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(len,
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                          ),
                        ),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: const BoxDecoration(
                              gradient: kKidsGradient,
                              shape: BoxShape.circle,
                              boxShadow: [BoxShadow(color: Color(0x55025FED), blurRadius: 8, offset: Offset(0, 3))],
                            ),
                            child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
                  child: Text(name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14.5, fontWeight: FontWeight.w700, color: kKidsBlueDark, height: 1.2)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';

import '../../Home/HomeBottomnavigation/home_bottomNavigation.dart';
import '../../LocalMusic/AUDIOCONTROLLER/global_audio_controller.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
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
      final all = await PhotoManager.getAssetPathList(type: RequestType.video);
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
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: 'KidsPlayerScreen'),
        builder: (_) => KidsPlayerPage(videos: list, index: index),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => KidsStrings.t(lang, k);

    return PopScope(
      canPop: false,
      // Back never leaves Kids Mode; it asks for the parent's PIN.
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) exitKidsMode(context, lang);
      },
      child: Theme(
        data: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: kKidsPurple),
          scaffoldBackgroundColor: kKidsCream,
          fontFamily: 'Poppins',
        ),
        child: Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                  child: Row(
                    children: [
                      const Icon(Icons.child_care_rounded, color: kKidsPurple, size: 30),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(t('kd_title'),
                            style: const TextStyle(
                                fontSize: 24, fontWeight: FontWeight.w800, color: kKidsPurple)),
                      ),
                      TextButton.icon(
                        onPressed: () => exitKidsMode(context, lang),
                        icon: const Icon(Icons.lock_rounded, size: 18),
                        label: Text(t('kd_exit')),
                      ),
                    ],
                  ),
                ),
                const _TimeLeftBar(),
                if (_folders.length > 1)
                  SizedBox(
                    height: 54,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      itemCount: _folders.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, i) => ChoiceChip(
                        label: Text(_folders[i].name,
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: i == _tab ? Colors.white : kKidsPurple)),
                        selected: i == _tab,
                        selectedColor: kKidsPurple,
                        backgroundColor: kKidsYellow.withValues(alpha: 0.35),
                        showCheckmark: false,
                        onSelected: (_) {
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
      ),
    );
  }

  Widget _grid(String lang) {
    if (_folders.isEmpty) return const Center(child: CircularProgressIndicator(color: kKidsPurple));
    final list = _videos[_folders[_tab].id];
    if (list == null) return const Center(child: CircularProgressIndicator(color: kKidsPurple));
    if (list.isEmpty) {
      return Center(child: Text(KidsStrings.t(lang, 'kd_empty'), style: const TextStyle(fontSize: 18)));
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: 0.92,
      ),
      itemCount: list.length,
      itemBuilder: (_, i) => _KidsTile(asset: list[i], onTap: () => _play(list, i, lang)),
    );
  }
}

class _TimeLeftBar extends StatelessWidget {
  const _TimeLeftBar();

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    return ValueListenableBuilder<KidsUsage>(
      valueListenable: KidsMode.instance.usage,
      builder: (_, _, _) {
        final limit = KidsMode.instance.settings.value.limitMinutes;
        final u = KidsMode.instance.today;
        final left = u.remainingSeconds(limit);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                left == null
                    ? KidsStrings.t(lang, 'kd_unlimited')
                    : KidsStrings.t(lang, 'kd_left').replaceAll('{t}', KidsStrings.left(lang, left)),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.black87),
              ),
              if (left != null) ...[
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: 1 - u.fractionUsed(limit),
                    minHeight: 10,
                    color: kKidsYellow,
                    backgroundColor: kKidsPurple.withValues(alpha: 0.12),
                  ),
                ),
              ],
            ],
          ),
        );
      },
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
    return Material(
      color: Colors.white,
      elevation: 2,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FutureBuilder<Uint8List?>(
                    future: asset.thumbnailDataWithSize(const ThumbnailSize(400, 300)),
                    builder: (_, s) => s.data == null
                        ? Container(color: kKidsYellow.withValues(alpha: 0.3))
                        : Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true),
                  ),
                  const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 52)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Text(name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.black87)),
            ),
          ],
        ),
      ),
    );
  }
}

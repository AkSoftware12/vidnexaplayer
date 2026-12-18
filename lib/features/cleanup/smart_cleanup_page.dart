import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../NotifyListeners/LanguageProvider/feature_strings.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../VideoPLayer/4kPlayer/4k_player.dart';
import '../../VideoPLayer/Resume/watch_history.dart';
import '../../ads/ads_manager.dart';
import '../common/nf_ui.dart';
import 'smart_cleanup_service.dart';

String _groupKey(CleanupGroup g) => switch (g) {
      CleanupGroup.watched => 'cleanup_g_watched',
      CleanupGroup.neverOpened => 'cleanup_g_never',
      CleanupGroup.large => 'cleanup_g_large',
      CleanupGroup.whatsapp => 'cleanup_g_whatsapp',
    };

String _groupHint(CleanupGroup g) => switch (g) {
      CleanupGroup.watched => 'cleanup_h_watched',
      CleanupGroup.neverOpened => 'cleanup_h_never',
      CleanupGroup.large => 'cleanup_h_large',
      CleanupGroup.whatsapp => 'cleanup_h_whatsapp',
    };

/// "3 days ago" / "4 months old" style age for a list row.
String _ago(String lang, Duration d) {
  String t(String k) => FeatureStrings.t(lang, k);
  if (d.inDays >= 60) return t('cleanup_months').replaceAll('{n}', '${d.inDays ~/ 30}');
  if (d.inDays >= 1) return t('cleanup_days').replaceAll('{n}', '${d.inDays}');
  return t('cleanup_today');
}

class SmartCleanupPage extends StatefulWidget {
  const SmartCleanupPage({super.key});

  @override
  State<SmartCleanupPage> createState() => _SmartCleanupPageState();
}

class _SmartCleanupPageState extends State<SmartCleanupPage> {
  final SmartCleanupService _svc = SmartCleanupService.instance;
  CleanupGroup? _group;
  final Set<String> _selected = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _svc.result.addListener(_onResult);
    _svc.scan(force: true);
  }

  @override
  void dispose() {
    _svc.result.removeListener(_onResult);
    super.dispose();
  }

  void _onResult() {
    if (!mounted) return;
    final r = _svc.result.value;
    if (r != null) {
      final ids = r.items.map((i) => i.id).toSet();
      _selected.removeWhere((id) => !ids.contains(id));
    }
    setState(() {});
  }

  List<CleanupGroup> _groups(CleanupResult r) =>
      CleanupGroup.values.where((g) => r.inGroup(g).isNotEmpty).toList();

  Future<void> _remove(String lang, List<CleanupItem> chosen) async {
    String t(String k) => FeatureStrings.t(lang, k);
    if (chosen.isEmpty || _busy) return;
    final bin = await _svc.hasRecycleBin();
    if (!mounted) return;
    if (!bin) {
      // No system Recycle Bin before Android 11: say plainly it is permanent.
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: NfColors.card,
          title: Text(t('cleanup_perm_title'), style: nfText(17, weight: FontWeight.w700)),
          content: Text(
            t('cleanup_perm_body').replaceAll('{n}', '${chosen.length}'),
            style: nfText(13.5, color: NfColors.muted),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(t('common_cancel'), style: nfText(14, color: NfColors.muted)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(t('cleanup_delete'), style: nfText(14, weight: FontWeight.w700, color: NfColors.danger)),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busy = true);
    // The system confirm dialog is its own Activity.
    AdsManager.skipNextAppOpen();
    final done = await _svc.remove(chosen, recycleBin: bin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _selected.removeAll(done);
    });
    if (done.isNotEmpty) {
      final bytes = chosen.where((i) => done.contains(i.id)).fold<int>(0, (s, i) => s + i.size);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            (bin ? t('cleanup_done_bin') : t('cleanup_done_deleted'))
                .replaceAll('{n}', '${done.length}')
                .replaceAll('{size}', nfBytes(bytes)),
            style: const TextStyle(fontFamily: kNfFont),
          ),
        ),
      );
    }
  }

  Future<void> _rowMenu(String lang, CleanupItem item) async {
    String t(String k) => FeatureStrings.t(lang, k);
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: NfColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.play_circle_outline_rounded, color: NfColors.text),
              title: Text(t('cleanup_play'), style: nfText(14)),
              onTap: () => Navigator.pop(c, 'play'),
            ),
            ListTile(
              leading: const Icon(Icons.block_rounded, color: NfColors.text),
              title: Text(t('cleanup_never'), style: nfText(14)),
              onTap: () => Navigator.pop(c, 'never'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'never') {
      await _svc.neverSuggest(item.id);
    } else if (choice == 'play') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          settings: const RouteSettings(name: 'VideoPlayerScreen'),
          builder: (_) => FullScreenVideoPlayerFixed(videos: [item.asset]),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => FeatureStrings.t(lang, k);
    final r = _svc.result.value;

    if (r == null) {
      return Scaffold(
        backgroundColor: NfColors.bg,
        appBar: nfAppBar(context, t('cleanup_title')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(color: NfColors.accentSoft),
              const SizedBox(height: 14),
              Text(t('cleanup_scanning'), style: nfText(13, color: NfColors.muted)),
            ],
          ),
        ),
      );
    }

    final groups = _groups(r);
    final group = groups.contains(_group) ? _group! : (groups.isEmpty ? null : groups.first);
    final items = group == null ? const <CleanupItem>[] : r.inGroup(group);
    final chosen = r.items.where((i) => _selected.contains(i.id)).toList();
    final chosenBytes = chosen.fold<int>(0, (s, i) => s + i.size);
    final allInGroupSelected = items.isNotEmpty && items.every((i) => _selected.contains(i.id));

    return Scaffold(
      backgroundColor: NfColors.bg,
      appBar: nfAppBar(context, t('cleanup_title')),
      body: RefreshIndicator(
        color: NfColors.accentSoft,
        onRefresh: () => _svc.scan(force: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            // Summary
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF2A1A5E), Color(0xFF1B1530)]),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: NfColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t('cleanup_total'), style: nfText(12.5, color: NfColors.muted)),
                  Text(nfBytes(r.totalBytes), style: nfText(30, weight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    '${r.count == 1 ? t('cleanup_videos_one') : t('cleanup_videos_n').replaceAll('{n}', '${r.count}')} · '
                    '${r.groupCount == 1 ? t('cleanup_groups_one') : t('cleanup_groups_n').replaceAll('{n}', '${r.groupCount}')}',
                    style: nfText(12, color: NfColors.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (groups.isEmpty) ...[
              const SizedBox(height: 40),
              const Icon(Icons.check_circle_outline_rounded, color: NfColors.greenFg, size: 52),
              const SizedBox(height: 12),
              Text(t('cleanup_empty_title'),
                  textAlign: TextAlign.center, style: nfText(16, weight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(t('cleanup_empty_sub'),
                  textAlign: TextAlign.center, style: nfText(12.5, color: NfColors.muted)),
            ] else ...[
              SizedBox(
                height: 38,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: groups.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final g = groups[i];
                    final sel = g == group;
                    return Material(
                      color: sel ? NfColors.text : NfColors.card,
                      shape: StadiumBorder(
                          side: sel ? BorderSide.none : const BorderSide(color: NfColors.border)),
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: () => setState(() => _group = g),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Center(
                            child: Text(
                              '${t(_groupKey(g))} · ${r.inGroup(g).length}',
                              style: nfText(12.5,
                                  weight: sel ? FontWeight.w600 : FontWeight.w400,
                                  color: sel ? const Color(0xFF17112B) : NfColors.text),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(t(_groupHint(group!)), style: nfText(12, color: NfColors.muted)),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      if (allInGroupSelected) {
                        _selected.removeAll(items.map((i) => i.id));
                      } else {
                        _selected.addAll(items.map((i) => i.id));
                      }
                    }),
                    child: Text(
                      allInGroupSelected ? t('cleanup_select_none') : t('cleanup_select_all'),
                      style: nfText(12.5, weight: FontWeight.w600, color: NfColors.accentSoft),
                    ),
                  ),
                ],
              ),
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _CleanupRow(
                    item: item,
                    lang: lang,
                    selected: _selected.contains(item.id),
                    onTap: () => setState(() {
                      if (!_selected.remove(item.id)) _selected.add(item.id);
                    }),
                    onLongPress: () => _rowMenu(lang, item),
                  ),
                ),
              const SizedBox(height: 8),
              Text(t('cleanup_note'), style: nfText(11.5, color: NfColors.muted)),
            ],
          ],
        ),
      ),
      bottomNavigationBar: chosen.isEmpty
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: const BoxDecoration(
                  color: NfColors.card,
                  border: Border(top: BorderSide(color: NfColors.border)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t('cleanup_selected_n').replaceAll('{n}', '${chosen.length}'),
                              style: nfText(13, weight: FontWeight.w600)),
                          Text(t('cleanup_will_free').replaceAll('{size}', nfBytes(chosenBytes)),
                              style: nfText(11.5, color: NfColors.muted)),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 190,
                      child: NfPrimaryButton(
                        label: t('cleanup_to_bin'),
                        icon: Icons.delete_outline_rounded,
                        height: 46,
                        color: const Color(0xFFB91C1C),
                        onTap: _busy ? null : () => _remove(lang, chosen),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _CleanupRow extends StatelessWidget {
  const _CleanupRow({
    required this.item,
    required this.lang,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });
  final CleanupItem item;
  final String lang;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    String t(String k) => FeatureStrings.t(lang, k);
    final now = DateTime.now();
    final opened = WatchHistory.lastOpened(item.id);
    final String meta = switch (item.group) {
      CleanupGroup.watched => t('cleanup_m_watched')
          .replaceAll('{ago}', _ago(lang, now.difference(opened ?? now))),
      CleanupGroup.neverOpened => t('cleanup_m_never')
          .replaceAll('{ago}', _ago(lang, now.difference(item.asset.createDateTime))),
      CleanupGroup.large => nfClock(Duration(seconds: item.asset.duration)),
      CleanupGroup.whatsapp => t('cleanup_m_whatsapp')
          .replaceAll('{ago}', _ago(lang, now.difference(item.asset.createDateTime))),
    };

    return Material(
      color: selected ? NfColors.cardHi : NfColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: selected ? NfColors.accentSoft : Colors.transparent),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Icon(
                selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                color: selected ? NfColors.accentSoft : NfColors.muted,
              ),
              const SizedBox(width: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 84,
                  height: 50,
                  child: NfAssetThumb(asset: item.asset, width: 168, height: 100),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.asset.title ?? '',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: nfText(13, weight: FontWeight.w600)),
                    Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: nfText(11, color: NfColors.muted)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(nfBytes(item.size), style: nfText(12.5, weight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The Home card. Hidden unless more than 1 GB could be freed.
class SmartCleanupHomeCard extends StatefulWidget {
  const SmartCleanupHomeCard({super.key});

  @override
  State<SmartCleanupHomeCard> createState() => _SmartCleanupHomeCardState();
}

class _SmartCleanupHomeCardState extends State<SmartCleanupHomeCard> {
  @override
  void initState() {
    super.initState();
    // After the first frames, so Home itself is never slowed down.
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) SmartCleanupService.instance.scan();
    });
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => FeatureStrings.t(lang, k);
    return ValueListenableBuilder<CleanupResult?>(
      valueListenable: SmartCleanupService.instance.result,
      builder: (context, r, _) {
        if (r == null || r.totalBytes < SmartCleanupService.homeCardThreshold) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 0),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF2A1A5E), Color(0xFF1B1530)]),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: NfColors.accentSoft.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.cleaning_services_rounded, color: NfColors.accentSoft, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t('cleanup_title'), style: nfText(15, weight: FontWeight.w700)),
                          Text(
                            t('cleanup_home_sub')
                                .replaceAll('{n}', '${r.count}')
                                .replaceAll('{size}', nfBytes(r.totalBytes)),
                            style: nfText(12, color: NfColors.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                NfPrimaryButton(
                  label: t('cleanup_home_cta'),
                  height: 44,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      settings: const RouteSettings(name: 'SmartCleanupScreen'),
                      builder: (_) => const SmartCleanupPage(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Entry inside the Cleaner screen (always shown there, unlike the Home card).
class SmartCleanupEntryCard extends StatelessWidget {
  const SmartCleanupEntryCard({super.key});

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => FeatureStrings.t(lang, k);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Material(
        color: NfColors.card,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              settings: const RouteSettings(name: 'SmartCleanupScreen'),
              builder: (_) => const SmartCleanupPage(),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: NfColors.accentSoft.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.video_settings_rounded, color: NfColors.accentSoft),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(t('cleanup_title'), style: nfText(14.5, weight: FontWeight.w700)),
                          const SizedBox(width: 6),
                          NfTag(t('series_new_badge'), bg: NfColors.violetBg, fg: NfColors.violetFg),
                        ],
                      ),
                      Text(t('cleanup_section_sub'), style: nfText(12, color: NfColors.muted)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: NfColors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

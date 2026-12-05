import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';

import '../../Billing/billing_service.dart';
import '../../Billing/paywall_screen.dart';
import '../../DirectoryFolder/file_browser/wireless_transfer_page.dart';
import '../../DirectoryFolder/media_store/duplicates_page.dart';
import '../../DirectoryFolder/media_store/media_list_page.dart';
import '../../DirectoryFolder/media_store/media_store.dart';
import '../../DirectoryFolder/media_store/storage_analyzer_page.dart';
import '../../LockScreen/LockScreen/lock_screen.dart';
import '../../NetWork Stream/stream_video.dart';
import '../../NotifyListeners/LanguageProvider/app_strings.dart';
import '../../NotifyListeners/LanguageProvider/equalizer_strings.dart';
import '../../NotifyListeners/LanguageProvider/home_strings.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../NotifyListeners/LanguageProvider/misc_strings.dart';
import '../../StatusSaverScreen/whatsapp_download.dart';
import '../../Utils/app_palette.dart';
import '../../VideoPLayer/4kPlayer/4k_player.dart';
import '../../VideoPLayer/Resume/playback_position_store.dart';
import '../../VideoPLayer/VideoList/video_list.dart';
import '../../ads/ads_manager.dart';
import '../../features/equalizer/presentation/equalizer_page.dart';
import '../../features/voice_search/presentation/pages/voice_search_page.dart';
import '../HomeBottomnavigation/home_bottomNavigation.dart';
import '../Me/me.dart' show openCastSettings;
import 'folder_style.dart';
import 'home2.dart' show VideoProvider;
import '../../features/tools/tool_launch.dart';
import '../../features/tools/tool_strings.dart';
import '../../features/sleep/sleep_service.dart';

// The Home screen's sections below the banner: WhatsApp statuses, the video
// to pick up again, a few folders, the premium card, and the Media and
// Smart tools grids. Every tile opens a screen the app really has.

const double _hPad = 14;

/// Bold section title with an optional trailing action ("See all").
class HomeSectionHeader extends StatelessWidget {
  const HomeSectionHeader({
    super.key,
    required this.title,
    this.leading,
    this.action,
    this.onAction,
  });

  final String title;
  final Widget? leading;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(_hPad, 18, _hPad, 10),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 8)],
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontFamily: 'Poppins',
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppPalette.textH,
              ),
            ),
          ),
          if (action != null)
            GestureDetector(
              onTap: onAction,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  action!,
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF5B21B6),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

BoxDecoration _cardDecoration() => BoxDecoration(
      color: AppPalette.card,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppPalette.border),
    );

// ─────────────────────────────────────────────────────────────────────────────
// WhatsApp statuses
// ─────────────────────────────────────────────────────────────────────────────

/// The newest WhatsApp statuses as a row of rings. Reads only what the
/// Status Saver screen already has access to; until it has some, a single
/// "connect" ring leads there instead.
class HomeStatusRow extends StatefulWidget {
  const HomeStatusRow({super.key});

  @override
  State<HomeStatusRow> createState() => HomeStatusRowState();
}

class HomeStatusRowState extends State<HomeStatusRow> {
  /// null while loading; `[]` with [_hasAccess] false means "not connected".
  List<StatusItem>? _items;
  bool _hasAccess = false;
  final Map<String, Future<File?>> _previews = {};

  @override
  void initState() {
    super.initState();
    reload();
  }

  /// Re-reads the folder — pull-to-refresh, and coming back from the Status
  /// Saver screen (where access may just have been granted).
  Future<void> reload() async {
    final List<StatusItem>? items;
    try {
      items = await loadWhatsAppStatusPreview(limit: 10);
    } catch (_) {
      // A read that failed (folder busy, I/O) says nothing about access:
      // keep what is on screen. With nothing yet, hide the row rather than
      // wrongly offering to connect.
      if (mounted && _items == null) {
        setState(() {
          _hasAccess = true;
          _items = const [];
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _hasAccess = items != null;
      _items = items ?? const [];
      _previews.clear();
    });
  }

  /// Thumbnail for [item], retried while the document plugin is busy with
  /// another call (it runs one at a time).
  static Future<File?> _preview(StatusItem item) async {
    for (var attempt = 0;; attempt++) {
      try {
        return await item.previewFile();
      } catch (e) {
        if (!e.toString().contains('AlreadyRunning') || attempt >= 8) {
          return null;
        }
        await Future<void>.delayed(Duration(milliseconds: 300 + attempt * 200));
      }
    }
  }

  Future<void> _openSaver() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: 'StatusSaverScreen'),
        builder: (_) => const StatusSaverHomePage(),
      ),
    );
    reload();
  }

  /// Plays a video status, or shows a photo one full screen — the same two
  /// paths the Status Saver screen uses.
  Future<void> _openStatus(StatusItem item) async {
    if (!item.isVideo) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          settings: const RouteSettings(name: 'StatusPreviewScreen'),
          builder: (_) => StatusPreviewPage(item: item),
        ),
      );
      return;
    }

    // A SAF document has to be copied out before the player can open it.
    final file = await item.cacheFile();
    if (!mounted) return;
    if (file == null || !await file.exists()) {
      // Gone since the row loaded (WhatsApp prunes old statuses).
      reload();
      return;
    }
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: 'VideoPlayerScreen'),
        builder: (_) => FullScreenVideoPlayerFixed(
          videos: const [],
          initialIndex: 0,
          initialUrl: Uri.file(file.path).toString(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final items = _items;
    // Only with access to WhatsApp's statuses and something posted. Until
    // the first read finishes, and without access, the row is not there at
    // all — no placeholder, no prompt to connect.
    if (items == null || !_hasAccess || items.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeSectionHeader(
          title: HomeStrings.t(lang, 'home_cat_status_saver'),
          leading: Container(
            width: 22,
            height: 22,
            decoration: const BoxDecoration(
              color: Color(0xFF16A34A),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.arrow_downward_rounded,
                size: 15, color: Colors.white),
          ),
          action: HomeStrings.t(lang, 'home_see_all'),
          onAction: _openSaver,
        ),
        SizedBox(
          height: 100,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: _hPad),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (_, i) => _statusRing(items[i]),
          ),
        ),
      ],
    );
  }

  Widget _ring({required Widget child, required bool active}) {
    return Container(
      width: 72,
      height: 72,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: active
            ? const LinearGradient(
                colors: [Color(0xFF22C55E), Color(0xFF86EFAC)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        color: active ? null : AppPalette.border,
      ),
      child: Container(
        padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppPalette.surface,
        ),
        child: ClipOval(child: child),
      ),
    );
  }

  Widget _statusRing(StatusItem item) {
    final preview = _previews.putIfAbsent(item.id, () => _preview(item));
    return GestureDetector(
      onTap: () => _openStatus(item),
      child: SizedBox(
        width: 74,
        child: Column(
          children: [
            _ring(
              active: true,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FutureBuilder<File?>(
                    future: preview,
                    builder: (_, snap) => snap.data == null
                        ? ColoredBox(color: AppPalette.raised)
                        : Image.file(snap.data!, fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                ColoredBox(color: AppPalette.raised)),
                  ),
                  if (item.isVideo)
                    Center(
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.35),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.play_arrow_rounded,
                            color: Colors.white, size: 18),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _ago(item.modifiedAt),
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'Poppins',
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppPalette.textB,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "5m", "3h" — statuses are all under a day old, so two units cover it.
  static String _ago(DateTime? at) {
    if (at == null) return '';
    final d = DateTime.now().difference(at);
    if (d.inMinutes < 1) return 'now';
    if (d.inHours < 1) return '${d.inMinutes}m';
    if (d.inDays < 1) return '${d.inHours}h';
    return '${d.inDays}d';
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Continue watching
// ─────────────────────────────────────────────────────────────────────────────

/// Videos left part-way through, newest first, up to [_maxCount] in a row on
/// Home. Each card resumes its video, its ✕ forgets that resume point, and
/// Clear all forgets them all (both with an Undo). Hidden when there are none.
class ContinueWatchingSection extends StatefulWidget {
  const ContinueWatchingSection({super.key});

  static const int _maxCount = 12;

  @override
  State<ContinueWatchingSection> createState() =>
      _ContinueWatchingSectionState();
}

class _ContinueWatchingSectionState extends State<ContinueWatchingSection> {
  List<_Resumable> _items = const [];
  String _signature = '';

  @override
  void initState() {
    super.initState();
    SleepService.instance.load(); // moon icons on videos fallen asleep in
    PlaybackPositionStore.revision.addListener(_refresh);
    // The recent list lives in preferences and nothing else on Home reads
    // it at start-up (the old Recently Played row did), so load it here —
    // otherwise this section is empty until a video is played this session.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<VideoProvider>().loadRecentlyPlayed();
    });
  }

  @override
  void dispose() {
    PlaybackPositionStore.revision.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    final ids = context.read<VideoProvider>().recentlyPlayed;
    final signature =
        '${ids.join(',')}#${PlaybackPositionStore.revision.value}';
    if (signature == _signature) return;
    _signature = signature;

    final found =
        await _loadResumables(ids, ContinueWatchingSection._maxCount);
    if (mounted && signature == _signature) setState(() => _items = found);
  }

  /// Forgets the resume points of [items] — the videos stay in Recently
  /// played and simply start from the beginning next time — with an Undo.
  Future<void> _remove(List<_Resumable> items, String lang) async {
    if (!await _confirm(items, lang) || !mounted) return;
    final ids = {for (final item in items) item.asset.id};
    // Off the row at once; the store's write lands a moment later.
    setState(() => _items = _items.where((i) => !ids.contains(i.asset.id)).toList());
    final removed = await PlaybackPositionStore.clearMany(ids);
    if (!mounted || removed.isEmpty) return;

    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
        content: Text(
          HomeStrings.t(lang, items.length == 1 ? 'home_cw_removed' : 'home_cw_cleared'),
          style: const TextStyle(fontFamily: 'Poppins'),
        ),
        action: SnackBarAction(
          // The theme's default came out dark on the dark bar.
          textColor: const Color(0xFFC4B5FD),
          label: HomeStrings.t(lang, 'home_undo'),
          onPressed: () => PlaybackPositionStore.restore(removed),
        ),
      ),
    );
  }

  /// Asks before forgetting: one video names it, Clear all gives the count.
  /// Says plainly that the files themselves stay on the phone.
  Future<bool> _confirm(List<_Resumable> items, String lang) async {
    final confirmed = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: HomeStrings.t(lang, 'home_menu_cancel'),
      barrierColor: Colors.black.withValues(alpha: 0.45),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, __, ___) => _CwConfirmDialog(items: items, lang: lang),
      // A small zoom with the fade, so the card rises out of the row.
      transitionBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutBack);
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.9, end: 1).animate(curved),
            child: child,
          ),
        );
      },
    );
    return confirmed == true;
  }

  @override
  Widget build(BuildContext context) {
    // Re-check whenever the recent list changes.
    context.watch<VideoProvider>();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());

    final lang = context.watch<LocaleProvider>().locale.languageCode;
    if (_items.isEmpty) return const SizedBox.shrink();
    final shown = _items.take(ContinueWatchingSection._maxCount).toList();
    final count = shown.length == 1
        ? HomeStrings.t(lang, 'home_cw_count_one')
        : HomeStrings.t(lang, 'home_cw_count').replaceAll('{count}', '${shown.length}');

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(_hPad, 18, _hPad, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Title on its own line with the count under it, so the title
              // always has the full width Clear all leaves.
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      HomeStrings.t(lang, 'home_continue_watching_title'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppPalette.textH,
                      ),
                    ),
                    Text(
                      count,
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 12,
                        color: AppPalette.textS,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: const Color(0xFF5B21B6).withValues(alpha: 0.10),
                shape: const StadiumBorder(),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => _remove(shown, lang),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    child: Text(
                      HomeStrings.t(lang, 'home_cw_clear_all'),
                      style: const TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF5B21B6),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 130,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: _hPad),
            itemCount: shown.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) => _ResumeCard(
              key: ValueKey(shown[i].asset.id),
              item: shown[i],
              removeLabel: HomeStrings.t(lang, 'home_cw_remove'),
              onRemove: () => _remove([shown[i]], lang),
            ),
          ),
        ),
      ],
    );
  }
}

/// The confirm card for ✕ (one video, shown as a small preview) and Clear all
/// (a fan of up to three thumbnails with the count).
class _CwConfirmDialog extends StatelessWidget {
  const _CwConfirmDialog({required this.items, required this.lang});

  final List<_Resumable> items;
  final String lang;

  static const _accent = Color(0xFFDC2626);
  static const _accentLight = Color(0xFFEF4444);

  @override
  Widget build(BuildContext context) {
    String t(String key) => HomeStrings.t(lang, key);
    final single = items.length == 1;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Material(
          color: AppPalette.card,
          borderRadius: BorderRadius.circular(26),
          elevation: 12,
          shadowColor: Colors.black.withValues(alpha: 0.25),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _accent.withValues(alpha: AppPalette.isDark ? 0.25 : 0.10),
                  ),
                  child: Icon(
                    single ? Icons.history_rounded : Icons.playlist_remove_rounded,
                    color: AppPalette.isDark ? const Color(0xFFFCA5A5) : _accent,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  t(single ? 'home_cw_remove_title' : 'home_cw_clear_title'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.textH,
                  ),
                ),
                const SizedBox(height: 16),
                single ? _preview(items.first) : _fan(),
                const SizedBox(height: 14),
                Text(
                  single
                      ? t('home_cw_remove_body')
                      : t('home_cw_clear_body').replaceAll('{count}', '${items.length}'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 13,
                    height: 1.45,
                    color: AppPalette.textS,
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: _button(
                        label: t('home_menu_cancel'),
                        filled: false,
                        onTap: () => Navigator.pop(context, false),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _button(
                        label: t(single ? 'home_cw_confirm_remove' : 'home_cw_confirm_clear'),
                        filled: true,
                        onTap: () => Navigator.pop(context, true),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _thumb(_Resumable item, {double width = 84}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: width,
        height: width * 9 / 16,
        child: Stack(
          fit: StackFit.expand,
          children: [
            item.thumb == null
                ? ColoredBox(color: AppPalette.raised)
                : Image.memory(item.thumb!, fit: BoxFit.cover),
            // Many videos open on a black frame; the badge keeps the preview
            // reading as a video rather than an empty box.
            Center(
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.9),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.play_arrow_rounded, size: 16, color: _accent),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: LinearProgressIndicator(
                value: item.progress,
                minHeight: 3,
                backgroundColor: Colors.white.withValues(alpha: 0.4),
                valueColor: const AlwaysStoppedAnimation(Color(0xFFF59E0B)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The one video: thumbnail, name, and how far in it is.
  Widget _preview(_Resumable item) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppPalette.border),
      ),
      child: Row(
        children: [
          _thumb(item),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                    color: AppPalette.textH,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_clock(item.position)} / ${_clock(item.total)}',
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 11.5,
                    color: AppPalette.textS,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Up to three thumbnails fanned out, with a "+N" chip for the rest.
  Widget _fan() {
    final shown = items.take(3).toList();
    const width = 96.0;
    const step = 34.0;
    final rest = items.length - shown.length;
    return SizedBox(
      height: width * 9 / 16 + 8,
      width: width + step * (shown.length - 1) + (rest > 0 ? 30 : 0),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = shown.length - 1; i >= 0; i--)
            Positioned(
              left: step * i,
              top: 4,
              child: Transform.rotate(
                angle: (i - (shown.length - 1) / 2) * 0.06,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppPalette.card, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.15),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: _thumb(shown[i], width: width),
                ),
              ),
            ),
          if (rest > 0)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _accent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '+$rest',
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _button({
    required String label,
    required bool filled,
    required VoidCallback onTap,
  }) {
    final shape = BorderRadius.circular(999);
    return Material(
      color: Colors.transparent,
      child: Ink(
        height: 48,
        decoration: BoxDecoration(
          borderRadius: shape,
          gradient: filled
              ? const LinearGradient(colors: [_accent, _accentLight])
              : null,
          color: filled ? null : AppPalette.surface,
          border: filled ? null : Border.all(color: AppPalette.border),
        ),
        child: InkWell(
          borderRadius: shape,
          onTap: onTap,
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Poppins',
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: filled ? Colors.white : AppPalette.textH,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Up to [limit] recently played videos that have a saved position, newest
/// first, with thumbnails.
Future<List<_Resumable>> _loadResumables(List<String> ids, int limit) async {
  await PlaybackPositionStore.ensureLoaded();
  final found = <_Resumable>[];
  for (final id in ids) {
    if (found.length >= limit) break;
    final position = PlaybackPositionStore.positionOf(id);
    if (position == null) continue;
    final asset = await AssetEntity.fromId(id);
    if (asset == null) continue;
    final thumb = await asset.thumbnailDataWithSize(
      const ThumbnailSize(320, 180),
      quality: 80,
    );
    found.add(_Resumable(asset, position, thumb));
  }
  return found;
}

void _resume(BuildContext context, _Resumable item) {
  Navigator.push(
    context,
    MaterialPageRoute(
      settings: const RouteSettings(name: 'VideoPlayerScreen'),
      builder: (_) => FullScreenVideoPlayerFixed(
        videos: [item.asset],
        initialIndex: 0,
      ),
    ),
  );
}

String _clock(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// Thumbnail with the watched-so-far bar along its bottom edge, a play
/// badge and the time left.
class _ResumeThumb extends StatelessWidget {
  const _ResumeThumb({required this.item, required this.width});
  final _Resumable item;
  final double width;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: width,
        height: width * 9 / 16,
        child: Stack(
          fit: StackFit.expand,
          children: [
            item.thumb == null
                ? ColoredBox(color: AppPalette.raised)
                : Image.memory(item.thumb!, fit: BoxFit.cover),
            Center(
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.45),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.play_arrow_rounded,
                    color: Colors.white, size: 20),
              ),
            ),
            Positioned(
              right: 6,
              bottom: 8,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '-${_clock(item.remaining)}',
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 10.5,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: LinearProgressIndicator(
                value: item.progress,
                minHeight: 3,
                backgroundColor: Colors.white.withValues(alpha: 0.4),
                valueColor: const AlwaysStoppedAnimation(Color(0xFFF59E0B)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One video in the Home row.
class _ResumeCard extends StatelessWidget {
  const _ResumeCard({
    super.key,
    required this.item,
    required this.removeLabel,
    required this.onRemove,
  });
  final _Resumable item;
  final String removeLabel;
  final VoidCallback onRemove;

  static const double _width = 150;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _resume(context, item),
      child: SizedBox(
        width: _width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                _ResumeThumb(item: item, width: _width),
                // Sleep Detect: fell asleep in this one.
                Positioned(
                  left: 6,
                  top: 6,
                  child: ValueListenableBuilder<Map<String, SleepSpot>>(
                    valueListenable: SleepService.instance.spots,
                    builder: (_, spots, _) => spots.containsKey(item.asset.id)
                        ? Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                            child: const Icon(Icons.nightlight_round, color: Color(0xFFFBBF24), size: 14),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
                // Its own tap target, so a near miss resumes the video rather
                // than removing it, and a remove never starts playback.
                Positioned(
                  top: 0,
                  right: 0,
                  child: Tooltip(
                    message: removeLabel,
                    child: GestureDetector(
                      onTap: onRemove,
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.close_rounded,
                              size: 15, color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Poppins',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppPalette.textH,
              ),
            ),
            Text(
              '${_clock(item.position)} / ${_clock(item.total)}',
              style: TextStyle(
                fontFamily: 'Poppins',
                fontSize: 11.5,
                color: AppPalette.textS,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Resumable {
  const _Resumable(this.asset, this.position, this.thumb);
  final AssetEntity asset;
  final Duration position;
  final Uint8List? thumb;

  String get title => asset.title ?? '';
  Duration get total => Duration(seconds: asset.duration);
  Duration get remaining {
    final left = total - position;
    return left.isNegative ? Duration.zero : left;
  }

  double get progress => total.inMilliseconds == 0
      ? 0
      : (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
}

// ─────────────────────────────────────────────────────────────────────────────
// Folders
// ─────────────────────────────────────────────────────────────────────────────
/// Every folder as a list; "See all" opens the same list on its own screen
/// (with a grid view and the folder menu).
class HomeFolderChips extends StatelessWidget {
  const HomeFolderChips({
    super.key,
    required this.albums,
    required this.onSeeAll,
  });

  final List<AssetPathEntity> albums;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    // Every folder, the same list as the All folders screen.
    final folders = albums;
    if (folders.isEmpty) return const SizedBox.shrink();

    return Column(
      children: [
        HomeSectionHeader(
          title: HomeStrings.t(lang, 'home_folders'),
          action: HomeStrings.t(lang, 'home_see_all'),
          onAction: onSeeAll,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _hPad),
          child: DecoratedBox(
            decoration: _cardDecoration(),
            child: Column(
              children: [
                for (var i = 0; i < folders.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: 66,
                      color: AppPalette.border,
                    ),
                  _FolderRow(
                    album: folders[i],
                    lang: lang,
                    first: i == 0,
                    last: i == folders.length - 1,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _FolderRow extends StatelessWidget {
  const _FolderRow({
    required this.album,
    required this.lang,
    required this.first,
    required this.last,
  });

  final AssetPathEntity album;
  final String lang;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    // A nameless album is shown as SD Card, as everywhere else in the app.
    final nameless = album.name.trim().isEmpty;
    final style = FolderStyle.of(nameless ? 'sd card' : album.name);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        // Ripple stays inside the card's rounded corners.
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(first ? 16 : 0),
          bottom: Radius.circular(last ? 16 : 0),
        ),
        onTap: () => InterstitialManager.instance.showIfEligible(
          onDone: () => Navigator.push(
            context,
            MaterialPageRoute(
              settings: const RouteSettings(name: 'VideoFolderScreen'),
              builder: (_) =>
                  VideoFolderScreen(folderName: album.name, videos: album),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: style.color.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(style.icon, size: 22, color: style.color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nameless ? HomeStrings.t(lang, 'home_sd_card') : album.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.textH,
                      ),
                    ),
                    FutureBuilder<int>(
                      future: album.assetCountAsync,
                      builder: (_, snap) => Text(
                        snap.hasData
                            ? HomeStrings.t(lang,
                                snap.data == 1 ? 'home_videos_count_one' : 'home_videos_count')
                                .replaceAll('{n}', '${snap.data}')
                            : '',
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 12,
                          color: AppPalette.textS,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded,
                  color: AppPalette.textS, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Premium
// ─────────────────────────────────────────────────────────────────────────────

/// Upgrade card. Gone once premium is owned.
class HomePremiumCard extends StatelessWidget {
  const HomePremiumCard({super.key});

  @override
  Widget build(BuildContext context) {
    if (context.watch<BillingService>().isPremium) {
      return const SizedBox.shrink();
    }
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    return Padding(
      padding: const EdgeInsets.fromLTRB(_hPad, 18, _hPad, 0),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => PaywallScreen.show(context),
          child: Ink(
            padding: const EdgeInsets.fromLTRB(16, 22, 14, 22),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: const LinearGradient(
                colors: [Color(0xFF1E1B4B), Color(0xFF3B0764)],
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(Icons.workspace_premium_rounded,
                      color: Color(0xFF3B0764), size: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        HomeStrings.t(lang, 'home_premium_title'),
                        style: const TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        HomeStrings.t(lang, 'home_premium_sub'),
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 12.5,
                          color: Colors.white.withValues(alpha: 0.75),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    HomeStrings.t(lang, 'home_upgrade'),
                    style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1E1B4B),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Media and Smart tools grids
// ─────────────────────────────────────────────────────────────────────────────

class _GridTile {
  const _GridTile(this.icon, this.color, this.label, this.open);
  final IconData icon;
  final Color color;
  final String label;
  final void Function(BuildContext context) open;
}

class _TileGrid extends StatelessWidget {
  const _TileGrid({required this.tiles, this.singleRow = false});
  final List<_GridTile> tiles;

  /// One line that scrolls sideways instead of wrapping onto more rows.
  final bool singleRow;

  static const double _extent = 92;

  @override
  Widget build(BuildContext context) {
    if (singleRow) {
      // Same tile width as the four-across grid, so a fifth tile peeks in
      // at the edge and says "scroll me".
      final width =
          (MediaQuery.sizeOf(context).width - 2 * _hPad - 3 * 10) / 4;
      return SizedBox(
        height: _extent,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: _hPad),
          itemCount: tiles.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (context, i) =>
              SizedBox(width: width, child: _tile(context, tiles[i])),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _hPad),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        itemCount: tiles.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          mainAxisExtent: _extent,
        ),
        itemBuilder: (context, i) => _tile(context, tiles[i]),
      ),
    );
  }

  Widget _tile(BuildContext context, _GridTile tile) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => tile.open(context),
        child: Ink(
          decoration: _cardDecoration(),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: tile.color.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(tile.icon, color: tile.color, size: 22),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  tile.label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 11.5,
                    height: 1.2,
                    fontWeight: FontWeight.w500,
                    color: AppPalette.textH,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void _push(BuildContext context, String name, Widget page) {
  Navigator.push(
    context,
    MaterialPageRoute(settings: RouteSettings(name: name), builder: (_) => page),
  );
}

/// Switches to a bottom-bar tab, or opens Home on it when this screen is not
/// inside the bar.
void _goToTab(BuildContext context, int tab) {
  if (HomeBottomNavigation.goToTab(context, tab)) return;
  _push(context, 'HomeScreen', HomeBottomNavigation(bottomIndex: tab));
}

/// All Videos, Vault, Status Saver, Network, Music, Files, Cast, Gallery.
class HomeMediaGrid extends StatelessWidget {
  const HomeMediaGrid({super.key, required this.allVideos});

  /// The device-wide video album, for All Videos.
  final AssetPathEntity? allVideos;

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String h(String key) => HomeStrings.t(lang, key);
    final all = allVideos;

    return Column(
      children: [
        HomeSectionHeader(title: h('home_media')),
        _TileGrid(singleRow: true, tiles: [
          if (all != null)
            _GridTile(
              Icons.play_arrow_outlined,
              const Color(0xFFEA580C),
              h('home_cat_all_videos'),
              (c) => _push(c, 'AllVideosScreen',
                  VideoFolderScreen(folderName: 'All Videos', videos: all)),
            ),
          _GridTile(
            Icons.lock_outline_rounded,
            const Color(0xFF16A34A),
            h('home_cat_vault'),
            (c) => _push(c, 'VaultScreen', const VaultScreen()),
          ),
          _GridTile(
            Icons.download_rounded,
            const Color(0xFF059669),
            h('home_cat_status_saver'),
            (c) => _push(c, 'StatusSaverScreen', const StatusSaverHomePage()),
          ),
          _GridTile(
            Icons.language_rounded,
            const Color(0xFF2563EB),
            h('home_cat_network'),
            (c) => _push(c, 'NetworkStreamScreen', const VideoPlayerStream()),
          ),
          _GridTile(
            Icons.music_note_outlined,
            const Color(0xFFDB2777),
            h('home_cat_music'),
            (c) => _goToTab(c, HomeBottomNavigation.musicTab),
          ),
          _GridTile(
            Icons.folder_outlined,
            const Color(0xFF7C3AED),
            AppStrings.t(lang, 'nav_files'),
            (c) => _goToTab(c, HomeBottomNavigation.filesTab),
          ),
          _GridTile(
            Icons.cast_rounded,
            const Color(0xFF0891B2),
            h('home_cast_tv'),
            (c) => openCastSettings(c, lang),
          ),
          _GridTile(
            Icons.photo_outlined,
            const Color(0xFFD97706),
            AppStrings.t(lang, 'nav_gallery'),
            (c) => _goToTab(c, HomeBottomNavigation.galleryTab),
          ),
        ]),
      ],
    );
  }
}

/// Tools the app has: equalizer, duplicates, storage, Wi-Fi transfer,
/// recent files and voice search.
class HomeToolsGrid extends StatelessWidget {
  const HomeToolsGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String h(String key) => HomeStrings.t(lang, key);

    return Column(
      children: [
        HomeSectionHeader(title: h('home_smart_tools')),
        _TileGrid(tiles: [
          _GridTile(
            Icons.tune_rounded,
            const Color(0xFF0E7490),
            EqStrings.t(lang, 'eq_title'),
            (c) => _push(c, 'EqualizerScreen', const EqualizerPage()),
          ),
          _GridTile(
            Icons.copy_all_rounded,
            const Color(0xFFCA8A04),
            h('fb_duplicates'),
            (c) => _push(c, 'DuplicatesScreen', const DuplicatesPage()),
          ),
          _GridTile(
            Icons.pie_chart_outline_rounded,
            const Color(0xFF2563EB),
            h('fb_analyzer'),
            (c) => _push(c, 'StorageAnalyzerScreen', const StorageAnalyzerPage()),
          ),
          _GridTile(
            Icons.wifi_tethering_rounded,
            const Color(0xFF7C3AED),
            h('fb_wireless'),
            (c) => _push(c, 'WirelessTransferScreen', const WirelessTransferPage()),
          ),
          _GridTile(
            Icons.view_week_outlined,
            const Color(0xFF16A34A),
            ToolStrings.t(lang, 'st_tile'),
            (c) => pickVideoForTool(c, VideoTool.statusSplitter),
          ),
          _GridTile(
            Icons.compress_rounded,
            const Color(0xFF8B5CF6),
            ToolStrings.t(lang, 'vc_tile'),
            (c) => pickVideoForTool(c, VideoTool.compressor),
          ),
          _GridTile(
            Icons.history_rounded,
            const Color(0xFFEA580C),
            h('fb_recent'),
            (c) => _push(
              c,
              'RecentFilesScreen',
              MediaListPage(
                kind: MediaKind.all,
                title: h('fb_recent'),
                recentOnly: true,
              ),
            ),
          ),
          _GridTile(
            Icons.mic_none_rounded,
            const Color(0xFFDB2777),
            MiscStrings.t(lang, 'voice_search_title'),
            (c) => _push(c, 'VoiceSearchScreen', const VoiceSearchPage()),
          ),
        ]),
      ],
    );
  }
}

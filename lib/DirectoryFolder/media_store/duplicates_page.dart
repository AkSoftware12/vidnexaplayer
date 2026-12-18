import 'dart:async';

import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';

import '../../NotifyListeners/LanguageProvider/home_strings.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../Utils/app_palette.dart';
import '../../Utils/asset_file.dart';
import '../../VideoPLayer/4kPlayer/4k_player.dart';
import '../../features/cleanup/clean_strings.dart';
import '../../features/cleanup/smart_cleanup_service.dart';
import 'package:videoplayer/ads/ads_manager.dart';
import '../directory_folder.dart' show FullScreenImageViewer;
import '../file_browser/file_kind.dart';
import 'duplicate_scan.dart';
import 'media_permission.dart';
import 'media_store.dart';
import 'media_thumb.dart';

/// Sets of copies of the same file, biggest waste first, with one copy kept
/// as the Original and the rest ready to remove.
///
/// Detection never reads whole files. Pass 1 buckets by size and then by
/// duration (videos and songs), in a background isolate; only buckets with
/// two or more files go on. Pass 2 fingerprints those from three 64 KB
/// samples — start, middle, end — on the platform side
/// (`MediaStorePlugin.partialHashes`). Grouping runs in an isolate too.
///
/// Removing: Android 11+ moves the copies to the system Trash in one request
/// (`MediaStore.createTrashRequest`, through photo_manager's `moveToTrash`,
/// the same path Smart Cleanup and the compressor use) — Android asks the
/// user to confirm and they can be restored for 30 days. Older Android has no
/// Trash: our own confirm says it is permanent, then the existing delete.
class DuplicatesPage extends StatefulWidget {
  const DuplicatesPage({super.key, this.accent = const Color(0xFF6C4DF6)});

  final Color accent;

  @override
  State<DuplicatesPage> createState() => _DuplicatesPageState();
}

const Color _keepGreen = Color(0xFF16A34A);
const Color _removeRed = Color(0xFFDC2626);

class _DuplicatesPageState extends State<DuplicatesPage> {
  static const MethodChannel _channel =
      MethodChannel('com.vidnexa.videoplayer/media_store');

  List<List<MediaFile>> _groups = const [];

  /// Index of the kept copy in each of [_groups].
  List<int> _originals = const [];

  /// Copies the user un-ticked. Everything else that can be removed is
  /// ticked, so a new Original rule never silently drops a choice.
  final Set<int> _unticked = <int>{};

  DupKeepRule _rule = DupKeepRule.oldest;
  String? _folder;

  bool _loading = true;
  bool _denied = false;
  bool _cancelled = false;
  bool _busy = false;
  String _status = '';
  final FeedAdController _feedAds = FeedAdController();

  String get _lang => context.read<LocaleProvider>().locale.languageCode;
  String _t(String key) => HomeStrings.t(_lang, key);
  String _c(String key) => CleanStrings.t(_lang, key);

  @override
  void initState() {
    super.initState();
    _scan();
  }

  @override
  void dispose() {
    _cancelled = true;
    _feedAds.dispose();
    super.dispose();
  }

  // ── Scan ────────────────────────────────────────────────────────────────

  String _progress(int done, int total) => _t('fb_working')
      .replaceAll('{done}', '$done')
      .replaceAll('{total}', '$total');

  Future<void> _scan() async {
    setState(() {
      _loading = true;
      _status = '';
    });

    if (!await ensureMediaPermission()) {
      if (!mounted || _cancelled) return;
      setState(() {
        _loading = false;
        _denied = true;
      });
      return;
    }
    if (_denied && mounted) setState(() => _denied = false);

    final files = await MediaStoreRepo.instance.files(MediaKind.all);
    if (!mounted || _cancelled) return;
    final durations = await _durations();
    if (!mounted || _cancelled) return;

    // Pass 1 — size, then duration.
    final buckets = await compute(
      dupCandidateBuckets,
      DupCandidatesInput(files, durations),
    );
    if (!mounted || _cancelled) return;

    final candidates = <MediaFile>[for (final b in buckets.values) ...b];
    if (candidates.isEmpty) {
      setState(() {
        _groups = const [];
        _originals = const [];
        _loading = false;
      });
      return;
    }

    setState(() => _status = _progress(0, candidates.length));

    // Pass 2 — sampled hashes, in chunks so progress moves.
    final hashes = <String, String>{};
    const chunk = 40;
    for (var i = 0; i < candidates.length; i += chunk) {
      if (!mounted || _cancelled) return;
      final slice = candidates.skip(i).take(chunk).toList();
      try {
        final result = await _channel.invokeMapMethod<String, String>(
          'partialHashes',
          {'uris': slice.map((f) => f.uri).toList()},
        );
        if (result != null) hashes.addAll(result);
      } catch (e) {
        // PlatformException, or MissingPluginException when the native
        // bridge failed to start: this slice simply has no fingerprints.
        debugPrint('partialHashes failed: $e');
      }
      if (!mounted || _cancelled) return;
      setState(() => _status = _progress(i + slice.length, candidates.length));
    }

    final groups = await compute(dupGroups, DupGroupInput(buckets, hashes));
    if (!mounted || _cancelled) return;
    setState(() {
      _groups = groups;
      _pickOriginals();
      _loading = false;
    });
  }

  /// MediaStore id -> duration (ms) for videos and songs; empty on failure,
  /// which only means pass 1 splits by size alone.
  Future<Map<int, int>> _durations() async {
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>('durations');
      final out = <int, int>{};
      raw?.forEach((key, value) {
        final id = int.tryParse(key);
        if (id != null && value is num) out[id] = value.toInt();
      });
      return out;
    } catch (e) {
      debugPrint('durations failed: $e');
      return <int, int>{};
    }
  }

  // ── Selection ───────────────────────────────────────────────────────────

  void _pickOriginals() {
    _originals = [
      for (final g in _groups) pickOriginal(g, _rule, folder: _folder),
    ];
  }

  bool _isCopy(int g, int i) => i != _originals[g];

  bool _canRemove(int g, int i) => _isCopy(g, i) && dupRemovable(_groups[g][i]);

  bool _isChosen(int g, int i) =>
      _canRemove(g, i) && !_unticked.contains(_groups[g][i].id);

  List<MediaFile> get _chosen => [
        for (var g = 0; g < _groups.length; g++)
          for (var i = 0; i < _groups[g].length; i++)
            if (_isChosen(g, i)) _groups[g][i],
      ];

  int get _removableCount {
    var n = 0;
    for (var g = 0; g < _groups.length; g++) {
      for (var i = 0; i < _groups[g].length; i++) {
        if (_canRemove(g, i)) n++;
      }
    }
    return n;
  }

  void _toggle(MediaFile f) {
    setState(() {
      if (!_unticked.remove(f.id)) _unticked.add(f.id);
    });
  }

  void _toggleAll(bool allChosen) {
    setState(() {
      if (allChosen) {
        for (var g = 0; g < _groups.length; g++) {
          for (var i = 0; i < _groups[g].length; i++) {
            if (_canRemove(g, i)) _unticked.add(_groups[g][i].id);
          }
        }
      } else {
        _unticked.clear();
      }
    });
  }

  void _setRule(DupKeepRule rule) {
    if (rule == _rule) return;
    setState(() {
      _rule = rule;
      _pickOriginals();
    });
  }

  String _folderTitle(String path) {
    final trimmed = path.endsWith('/') ? path.substring(0, path.length - 1) : path;
    if (trimmed.isEmpty) return _c('dup_root_folder');
    final slash = trimmed.lastIndexOf('/');
    return slash < 0 ? trimmed : trimmed.substring(slash + 1);
  }

  /// Folders that hold at least one copy, most copies first.
  Future<void> _pickFolder() async {
    final counts = <String, int>{};
    for (final g in _groups) {
      for (final f in g) {
        counts[f.path] = (counts[f.path] ?? 0) + 1;
      }
    }
    final folders = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));

    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppPalette.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * 0.6,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                child: Text(
                  _c('dup_pick_folder'),
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.textH,
                  ),
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: folders.length,
                  itemBuilder: (_, i) {
                    final path = folders[i];
                    return ListTile(
                      leading: Icon(Icons.folder_open_rounded,
                          color: AppPalette.accent),
                      title: Text(
                        _folderTitle(path),
                        style: TextStyle(fontSize: 14, color: AppPalette.textH),
                      ),
                      subtitle: Text(
                        path.isEmpty ? '/' : path,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: AppPalette.textS),
                      ),
                      trailing: Text(
                        '${counts[path]}',
                        style: TextStyle(fontSize: 12, color: AppPalette.textS),
                      ),
                      onTap: () => Navigator.pop(sheet, path),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _rule = DupKeepRule.folder;
      _folder = picked;
      _pickOriginals();
    });
  }

  // ── Actions ─────────────────────────────────────────────────────────────

  /// Plays a video in the app's own player, shows a photo in its viewer, and
  /// hands anything else to the system "Open with".
  Future<void> _open(MediaFile f) async {
    final kind = f.kind;
    if (kind == FileKind.video || kind == FileKind.image) {
      final asset = await AssetEntity.fromId(f.id.toString());
      if (!mounted) return;
      if (asset != null && kind == FileKind.video) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            settings: const RouteSettings(name: 'VideoPlayerScreen'),
            builder: (_) => FullScreenVideoPlayerFixed(videos: [asset]),
          ),
        );
        return;
      }
      if (asset != null) {
        final real = await asset.fileOrNull;
        if (!mounted) return;
        if (real != null) {
          await Navigator.push(
            context,
            MaterialPageRoute(
              settings: const RouteSettings(name: 'FullScreenImageViewer'),
              builder: (_) => FullScreenImageViewer(imagePath: real.path),
            ),
          );
          return;
        }
      }
    }
    final opened = await MediaStoreRepo.instance.openExternally(f);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_t('fb_open_failed'))),
      );
    }
  }

  Future<void> _removeChosen() async {
    final chosen = _chosen;
    if (chosen.isEmpty || _busy) return;

    final bin = await SmartCleanupService.instance.hasRecycleBin();
    if (!mounted) return;
    if (!bin) {
      // No system Trash before Android 11: say plainly it is permanent.
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          backgroundColor: AppPalette.card,
          title: Text(
            _c('dup_perm_title'),
            style: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: AppPalette.textH,
            ),
          ),
          content: Text(
            _c('dup_perm_body').replaceAll('{n}', '${chosen.length}'),
            style: TextStyle(fontSize: 13.5, color: AppPalette.textB),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(_c('dup_cancel'),
                  style: TextStyle(color: AppPalette.textB)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(
                _c('dup_delete'),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: _removeRed,
                ),
              ),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }

    setState(() => _busy = true);

    // photo_manager entities for the chosen rows, a few at a time.
    final assets = <AssetEntity>[];
    for (var i = 0; i < chosen.length; i += 24) {
      final part = await Future.wait(
        chosen.skip(i).take(24).map((f) => AssetEntity.fromId(f.id.toString())),
      );
      assets.addAll(part.whereType<AssetEntity>());
    }

    final done = <String>{};
    try {
      if (bin) {
        // One system confirm per request; batches only for very large sets.
        for (var i = 0; i < assets.length; i += 500) {
          // The confirm is its own Activity: no App Open ad on the way back.
          AdsManager.skipNextAppOpen();
          done.addAll(await PhotoManager.editor.android
              .moveToTrash(assets.skip(i).take(500).toList()));
        }
      } else if (assets.isNotEmpty) {
        AdsManager.skipNextAppOpen();
        done.addAll(await PhotoManager.editor
            .deleteWithIds(assets.map((a) => a.id).toList()));
      }
    } catch (e) {
      debugPrint('Duplicate remove failed: $e');
    }
    if (!mounted) return;

    final removed = chosen.where((f) => done.contains(f.id.toString())).toList();
    final freed = removed.fold<int>(0, (s, f) => s + f.size);
    final skipped = chosen.length - assets.length;

    if (removed.isNotEmpty) {
      MediaStoreRepo.instance.invalidate();
      // Keeps the Home "Clean Up" badge honest.
      unawaited(SmartCleanupService.instance.scan(force: true));
    }

    final gone = removed.map((f) => f.id).toSet();
    setState(() {
      _busy = false;
      _groups = [
        for (final g in _groups) [for (final f in g) if (!gone.contains(f.id)) f],
      ].where((g) => g.length > 1).toList();
      _unticked.removeAll(gone);
      _pickOriginals();
    });

    var message = removed.isEmpty
        ? _c('dup_none_removed')
        : _c(bin ? 'dup_done_bin' : 'dup_done_deleted')
            .replaceAll('{n}', '${removed.length}')
            .replaceAll('{size}', formatBytes(freed));
    if (skipped > 0) {
      message = '$message\n${_c('dup_skipped').replaceAll('{n}', '$skipped')}';
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(behavior: SnackBarBehavior.floating, content: Text(message)),
    );
  }

  int get _wasted => _groups.fold<int>(
        0,
        (sum, g) => sum + g.first.size * (g.length - 1),
      );

  // ── Build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    context.watch<LocaleProvider>();

    return Scaffold(
      backgroundColor: AppPalette.surface,
      appBar: AppBar(
        backgroundColor: AppPalette.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AppPalette.textH,
        titleSpacing: 0,
        title: Text(
          _t('fb_duplicates'),
          style: TextStyle(
            fontFamily: 'Poppins',
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: AppPalette.textH,
          ),
        ),
      ),
      body: _denied && !_loading
          ? MediaPermissionNotice(
              onRetry: () {
                if (mounted) _scan();
              },
            )
          : _loading
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: widget.accent),
                  const SizedBox(height: 14),
                  Text(
                    _status.isEmpty ? _t('fb_searching') : _status,
                    style: TextStyle(fontSize: 12, color: AppPalette.textS),
                  ),
                ],
              ),
            )
          : _groups.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.done_all_rounded,
                        size: 44,
                        color: AppPalette.textS,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _t('fb_no_duplicates'),
                        style: TextStyle(
                          fontSize: 13,
                          color: AppPalette.textS,
                        ),
                      ),
                    ],
                  ),
                )
              : Column(
                  children: [
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: widget.accent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _t('fb_dupes_summary')
                                .replaceAll('{groups}', '${_groups.length}')
                                .replaceAll('{size}', formatBytes(_wasted)),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppPalette.textH,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _c('dup_summary_sub'),
                            style: TextStyle(
                              fontSize: 11,
                              color: AppPalette.textB,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _ruleBar(),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
                        // Native ads among the groups at the FeedAds
                        // positions.
                        itemCount: FeedAds.itemCount(_groups.length),
                        itemBuilder: (context, i) {
                          if (FeedAds.isAd(i)) {
                            return HybridAdSlot(
                              controller: _feedAds,
                              slotKey: i,
                              templateType: TemplateType.small,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            );
                          }
                          final g = FeedAds.contentIndex(i);
                          return _GroupCard(
                            files: _groups[g],
                            original: _originals[g],
                            lang: _lang,
                            canRemove: (index) => _canRemove(g, index),
                            isChosen: (index) => _isChosen(g, index),
                            onToggle: _toggle,
                            onOpen: _open,
                          );
                        },
                      ),
                    ),
                  ],
                ),
      bottomNavigationBar:
          _loading || _denied || _groups.isEmpty ? null : _bottomBar(),
    );
  }

  Widget _ruleBar() {
    Widget chip(String label, bool selected, VoidCallback onTap) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Material(
          color: selected ? AppPalette.accent : AppPalette.raised,
          shape: StadiumBorder(
            side: BorderSide(
              color: selected ? AppPalette.accent : AppPalette.border,
            ),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? AppPalette.onAccent : AppPalette.textH,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final String folderLabel = _rule == DupKeepRule.folder && _folder != null
        ? _c('dup_rule_folder_named').replaceAll('{name}', _folderTitle(_folder!))
        : _c('dup_rule_folder');

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: AppPalette.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _c('dup_rule_title'),
            style: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppPalette.textH,
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                chip(_c('dup_rule_oldest'), _rule == DupKeepRule.oldest,
                    () => _setRule(DupKeepRule.oldest)),
                chip(_c('dup_rule_quality'), _rule == DupKeepRule.bestQuality,
                    () => _setRule(DupKeepRule.bestQuality)),
                chip(folderLabel, _rule == DupKeepRule.folder, _pickFolder),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    final chosen = _chosen;
    final removable = _removableCount;
    final bool allChosen = removable > 0 && chosen.length == removable;
    final int bytes = chosen.fold<int>(0, (s, f) => s + f.size);
    final String label = chosen.length == 1
        ? _c('dup_remove_btn_one').replaceAll('{size}', formatBytes(bytes))
        : _c('dup_remove_btn')
            .replaceAll('{n}', '${chosen.length}')
            .replaceAll('{size}', formatBytes(bytes));

    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: AppPalette.card,
          border: Border(top: BorderSide(color: AppPalette.border)),
        ),
        child: Row(
          children: [
            OutlinedButton(
              onPressed:
                  removable == 0 || _busy ? null : () => _toggleAll(allChosen),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppPalette.textH,
                side: BorderSide(color: AppPalette.border),
                minimumSize: const Size(0, 46),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                allChosen ? _c('dup_select_none') : _c('dup_select_all'),
                style: const TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: chosen.isEmpty || _busy ? null : _removeChosen,
                style: FilledButton.styleFrom(
                  backgroundColor: _removeRed,
                  foregroundColor: const Color(0xFFFFFFFF),
                  minimumSize: const Size(0, 46),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Color(0xFFFFFFFF),
                        ),
                      )
                    : Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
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

/// One set: a header, then the Original (green, "Keep") and every copy (red
/// "Remove" while ticked). Tapping a row plays / opens that file; the round
/// tick on the left is the checkbox.
class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.files,
    required this.original,
    required this.lang,
    required this.canRemove,
    required this.isChosen,
    required this.onToggle,
    required this.onOpen,
  });

  final List<MediaFile> files;
  final int original;
  final String lang;
  final bool Function(int index) canRemove;
  final bool Function(int index) isChosen;
  final void Function(MediaFile file) onToggle;
  final void Function(MediaFile file) onOpen;

  @override
  Widget build(BuildContext context) {
    String c(String k) => CleanStrings.t(lang, k);
    final head = files[original];

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppPalette.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  height: 36,
                  width: 36,
                  child: MediaThumb(file: head, size: 128),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      head.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppPalette.textH,
                      ),
                    ),
                    Text(
                      c('dup_copies_each')
                          .replaceAll('{n}', '${files.length}')
                          .replaceAll('{size}', formatBytes(head.size)),
                      style: TextStyle(fontSize: 10.5, color: AppPalette.textS),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < files.length; i++) _row(c, i),
        ],
      ),
    );
  }

  Widget _row(String Function(String) c, int i) {
    final f = files[i];
    final bool keep = i == original;
    final bool removable = !keep && canRemove(i);
    final bool chosen = !keep && isChosen(i);

    final Color tone = keep
        ? _keepGreen
        : chosen
            ? _removeRed
            : AppPalette.textS;
    final String status = keep
        ? c('dup_original')
        : chosen
            ? c('dup_will_remove')
            : removable
                ? c('dup_will_stay')
                : c('dup_cant_remove');
    final String where = f.path.isEmpty
        ? f.name
        : f.name == files[original].name
            ? f.path
            : '${f.path}${f.name}';

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: keep
            ? _keepGreen.withValues(alpha: 0.10)
            : chosen
                ? _removeRed.withValues(alpha: 0.08)
                : AppPalette.raised,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => onOpen(f),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 2, 10, 2),
            child: Row(
              children: [
                if (keep)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 9, 8, 9),
                    child: Text(
                      c('dup_keep'),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: _keepGreen,
                      ),
                    ),
                  )
                else
                  InkResponse(
                    radius: 20,
                    onTap: removable ? () => onToggle(f) : null,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(
                        chosen
                            ? Icons.check_circle_rounded
                            : removable
                                ? Icons.radio_button_unchecked_rounded
                                : Icons.block_rounded,
                        size: 20,
                        color: chosen ? _removeRed : AppPalette.textS,
                      ),
                    ),
                  ),
                Expanded(
                  child: Text(
                    where,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: keep || chosen ? tone : AppPalette.textB,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  status,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: tone,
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

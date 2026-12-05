import 'dart:async';
import 'dart:io';

import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../VideoPLayer/4kPlayer/4k_player.dart';
import '../../VideoPLayer/4kPlayer/Extras/media_tools.dart';
import '../../VideoPLayer/4kPlayer/Extras/vx_ui.dart';
import '../../ads/ads_manager.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'tool_math.dart';
import 'tool_strings.dart';
import 'tool_ui.dart';

const String _outDir = 'Vidnexa/Compressed';

/// Makes a video smaller with Media3 (lower resolution and bitrate), saves
/// it to Movies/Vidnexa/Compressed/<name>_small.mp4, and — only when asked —
/// moves the original to the Recycle Bin (or deletes it after a confirm on
/// phones without one). Never deletes anything silently.
class VideoCompressorPage extends StatefulWidget {
  const VideoCompressorPage({super.key, required this.path, required this.title, this.asset});

  final String path;
  final String title;

  /// The gallery entry of the original; without it the original is kept.
  final AssetEntity? asset;

  @override
  State<VideoCompressorPage> createState() => _VideoCompressorPageState();
}

class _Result {
  const _Result({required this.before, required this.after, required this.saved, required this.tempPath});
  final int before;
  final int after;
  final Map<String, dynamic> saved;
  final String tempPath;
}

class _VideoCompressorPageState extends State<VideoCompressorPage> with WidgetsBindingObserver {
  ToolVideoInfo? _info;
  CompressPreset _preset = CompressPreset.whatsApp;
  int _customRes = 720;
  double _quality = 0.5;
  bool _keepOriginal = true;
  bool? _hasBin;

  bool _busy = false;
  bool _cancelled = false;
  String? _tempOut;
  _Result? _result;

  String get _lang => context.read<LocaleProvider>().locale.languageCode;
  String _t(String k) => ToolStrings.t(_lang, k);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ToolVideoInfo.load(widget.path).then((i) {
      if (!mounted) return;
      setState(() {
        _info = i;
        // Default to the biggest preset that doesn't upscale.
        for (final p in [CompressPreset.whatsApp, CompressPreset.small]) {
          if (presetEnabled(p, i.shortSide)) {
            _preset = p;
            break;
          }
        }
        final s = i.shortSide;
        if (s != null) {
          _customRes = [1080, 720, 480].firstWhere((r) => r <= s, orElse: () => 480);
        }
      });
    });
    _hasRecycleBin().then((b) {
      if (mounted) setState(() => _hasBin = b);
    });
    _cleanStale();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_busy) _abort();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached && _busy) _abort();
  }

  Future<Directory> _dir() async => Directory('${(await getTemporaryDirectory()).path}/compress');

  Future<void> _cleanStale() async {
    try {
      final d = await _dir();
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
  }

  void _abort() {
    _cancelled = true;
    MediaTools.instance.cancel().catchError((_) {});
    final p = _tempOut;
    if (p != null) File(p).delete().catchError((_) => File(p));
  }

  (int, int) get _target => compressTarget(_preset, customRes: _customRes, quality: _quality);

  int? get _estimate {
    final info = _info;
    if (info == null || info.duration <= Duration.zero) return null;
    return estimateCompressedBytes(info.duration, _target.$2, sourceVideoBps: info.videoBps);
  }

  Future<void> _compress() async {
    final info = _info;
    if (info == null) return;
    final (shortSide, bps) = _target;
    final dir = await _dir();
    await dir.create(recursive: true);
    final out = '${dir.path}/${safeFileName(widget.title)}_small.mp4';
    _tempOut = out;
    if (!mounted) return;

    _cancelled = false;
    setState(() => _busy = true);
    final dialog = showVxProgress(
      context,
      title: _t('vc_working'),
      progress: MediaTools.instance.progress,
      cancelLabel: _t('tool_cancel'),
      onCancel: () {
        _abort();
        Navigator.of(context, rootNavigator: true).pop();
      },
    );

    var ok = false;
    try {
      await MediaTools.instance.export(
        path: widget.path,
        out: out,
        shortSide: shortSide,
        videoBitrate: bps,
      );
      ok = !_cancelled;
    } catch (e) {
      if (!_cancelled) debugPrint('Compress failed: $e');
    } finally {
      if (!_cancelled && mounted) Navigator.of(context, rootNavigator: true).pop();
      await dialog;
      if (mounted) setState(() => _busy = false);
    }
    if (!ok) {
      try {
        await File(out).delete();
      } catch (_) {}
      _toast(_t(_cancelled ? 'tool_cancelled' : 'tool_failed'));
      return;
    }

    try {
      if (!await Gal.hasAccess(toAlbum: true) && !await Gal.requestAccess(toAlbum: true)) {
        _toast(_t('tool_no_permission'));
        return;
      }
      final saved = await MediaTools.instance.saveVideo(
        out,
        dir: _outDir,
        name: '${safeFileName(widget.title)}_small.mp4',
      );
      final before = info.sizeBytes ?? await File(widget.path).length();
      final after = await File(out).length();
      if (!mounted) return;
      setState(() => _result = _Result(before: before, after: after, saved: saved, tempPath: out));
      if (!_keepOriginal && widget.asset != null) await _removeOriginal();
    } catch (e) {
      debugPrint('Compress save failed: $e');
      _toast(_t('tool_failed'));
    }
  }

  /// Recycle Bin on Android 11+ (the system asks to confirm); older phones
  /// get our own confirm first, so nothing is ever deleted silently.
  Future<void> _removeOriginal() async {
    final asset = widget.asset!;
    try {
      if (_hasBin ?? false) {
        final done = await PhotoManager.editor.android.moveToTrash([asset]);
        _toast(_t(done.isNotEmpty ? 'vc_original_binned' : 'vc_original_kept'));
        return;
      }
      if (!mounted) return;
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: VxColors.card,
          title: Text(_t('vc_delete_title'),
              style: const TextStyle(fontFamily: 'Poppins', color: Colors.white, fontWeight: FontWeight.w800)),
          content: Text(_t('vc_delete_body'),
              style: const TextStyle(fontFamily: 'Poppins', color: Colors.white70)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(_t('vc_delete_no'))),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(_t('vc_delete_yes'), style: const TextStyle(color: VxColors.danger)),
            ),
          ],
        ),
      );
      if (yes != true) {
        _toast(_t('vc_original_kept'));
        return;
      }
      final done = await PhotoManager.editor.deleteWithIds([asset.id]);
      _toast(_t(done.isNotEmpty ? 'vc_original_deleted' : 'vc_original_kept'));
    } catch (e) {
      debugPrint('Remove original failed: $e');
      _toast(_t('vc_original_kept'));
    }
  }

  Future<void> _play() async {
    final r = _result;
    if (r == null) return;
    final id = r.saved['id'] as String?;
    final asset = id == null ? null : await AssetEntity.fromId(id);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: 'VideoPlayerScreen'),
        builder: (_) => asset != null
            ? FullScreenVideoPlayerFixed(videos: [asset])
            : FullScreenVideoPlayerFixed(initialUrl: (r.saved['where'] as String?) ?? r.tempPath),
      ),
    );
  }

  Future<void> _share() async {
    final r = _result;
    if (r == null) return;
    AdsManager.skipNextAppOpen();
    await SharePlus.instance.share(ShareParams(files: [XFile(r.tempPath, mimeType: 'video/mp4')]));
  }

  Future<void> _openFolder() async {
    AdsManager.skipNextAppOpen();
    final ok = await MediaTools.instance.openFolder(_outDir);
    if (!ok) _toast(_t('vc_saved_in').replaceAll('{where}', 'Movies/$_outDir'));
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => ToolStrings.t(lang, k);
    final info = _info;
    final src = info?.shortSide;
    final est = _estimate;
    final size = info?.sizeBytes;
    final notSmaller = est != null && size != null && est >= size * 0.9;

    Widget presetCard(CompressPreset p, String title, String sub) {
      final enabled = presetEnabled(p, src);
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: ToolChoiceCard(
          title: title,
          subtitle: enabled ? sub : t('vc_too_big'),
          selected: _preset == p,
          enabled: enabled && !_busy,
          onTap: () => setState(() => _preset = p),
          trailing: Icon(
            _preset == p ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
            color: _preset == p ? VxColors.accent : Colors.white38,
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: VxColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            ToolHeader(title: t('vc_title')),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  ToolPreview(path: widget.path, title: widget.title, info: info, details: true),
                  const SizedBox(height: 14),
                  if (_result != null)
                    _ResultCard(
                      text: _result!.after < _result!.before
                          ? t('vc_done')
                              .replaceAll('{a}', formatBytes(_result!.before))
                              .replaceAll('{b}', formatBytes(_result!.after))
                              .replaceAll('{c}', formatBytes(_result!.before - _result!.after))
                          : t('vc_done_bigger')
                              .replaceAll('{a}', formatBytes(_result!.before))
                              .replaceAll('{b}', formatBytes(_result!.after)),
                      where: t('vc_saved_in').replaceAll('{where}', 'Movies/$_outDir'),
                      playLabel: t('vc_play'),
                      shareLabel: t('vc_share'),
                      folderLabel: t('vc_folder'),
                      onPlay: _play,
                      onShare: _share,
                      onFolder: _openFolder,
                    )
                  else
                    _EstimateBox(
                      now: size == null ? '…' : t('vc_now').replaceAll('{a}', formatBytes(size)),
                      will: est == null ? '' : t('vc_will').replaceAll('{b}', formatBytes(est)),
                      warning: notSmaller ? t('vc_not_smaller') : null,
                    ),
                  const SizedBox(height: 16),
                  VxLabel(t('vc_options')),
                  presetCard(CompressPreset.whatsApp, t('vc_whatsapp'), t('vc_whatsapp_sub')),
                  presetCard(CompressPreset.small, t('vc_small'), t('vc_small_sub')),
                  presetCard(CompressPreset.medium, t('vc_medium'), t('vc_medium_sub')),
                  presetCard(CompressPreset.custom, t('vc_custom'), t('vc_custom_sub')),
                  if (_preset == CompressPreset.custom) ...[
                    const SizedBox(height: 6),
                    VxLabel(t('vc_resolution')),
                    VxSegmented<int>(
                      values: const [480, 720, 1080],
                      selected: _customRes,
                      label: (r) => '${r}p',
                      enabled: (r) => !_busy && (src == null || r <= src || r == 480),
                      onChanged: (r) => setState(() => _customRes = r),
                    ),
                    const SizedBox(height: 12),
                    VxLabel(t('vc_quality')),
                    Row(
                      children: [
                        Text(t('vc_quality_low'),
                            style: const TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 12)),
                        Expanded(
                          child: Slider(
                            value: _quality,
                            activeColor: VxColors.accent,
                            onChanged: _busy ? null : (v) => setState(() => _quality = v),
                          ),
                        ),
                        Text(t('vc_quality_high'),
                            style: const TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 12)),
                      ],
                    ),
                  ],
                  if (widget.asset != null) ...[
                    const SizedBox(height: 8),
                    VxSwitchTile(
                      title: t('vc_keep_original'),
                      subtitle: _keepOriginal
                          ? null
                          : t((_hasBin ?? false) ? 'vc_keep_sub_bin' : 'vc_keep_sub_delete'),
                      value: _keepOriginal,
                      onChanged: (v) => setState(() => _keepOriginal = v),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: VxPrimaryButton(
                icon: Icons.compress_rounded,
                label: t('vc_compress'),
                onPressed: _busy || info == null || info.duration <= Duration.zero
                    ? null
                    : () {
                        setState(() => _result = null);
                        _compress();
                      },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EstimateBox extends StatelessWidget {
  const _EstimateBox({required this.now, required this.will, this.warning});

  final String now;
  final String will;
  final String? warning;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [VxColors.accent.withValues(alpha: 0.30), VxColors.accent.withValues(alpha: 0.10)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: VxColors.accent.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(now, style: const TextStyle(fontFamily: 'Poppins', color: Colors.white70, fontSize: 15)),
          const SizedBox(height: 2),
          Text(
            '→ $will',
            style: const TextStyle(
              fontFamily: 'Poppins',
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (warning != null) ...[
            const SizedBox(height: 6),
            Text(warning!, style: const TextStyle(fontFamily: 'Poppins', color: Color(0xFFFBBF24), fontSize: 12)),
          ],
        ],
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.text,
    required this.where,
    required this.playLabel,
    required this.shareLabel,
    required this.folderLabel,
    required this.onPlay,
    required this.onShare,
    required this.onFolder,
  });

  final String text;
  final String where;
  final String playLabel;
  final String shareLabel;
  final String folderLabel;
  final VoidCallback onPlay;
  final VoidCallback onShare;
  final VoidCallback onFolder;

  @override
  Widget build(BuildContext context) {
    Widget action(IconData icon, String label, VoidCallback onTap) => Expanded(
          child: TextButton.icon(
            onPressed: onTap,
            icon: Icon(icon, color: Colors.white, size: 18),
            label: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 12.5),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF14532D),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF22C55E)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: Color(0xFF4ADE80)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(where, style: const TextStyle(fontFamily: 'Poppins', color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 6),
          Row(
            children: [
              action(Icons.play_arrow_rounded, playLabel, onPlay),
              action(Icons.ios_share_rounded, shareLabel, onShare),
              action(Icons.folder_open_rounded, folderLabel, onFolder),
            ],
          ),
        ],
      ),
    );
  }
}

/// Android 11+ has a system Recycle Bin (MediaStore trash).
Future<bool> _hasRecycleBin() async {
  if (!Platform.isAndroid) return false;
  try {
    return (await DeviceInfoPlugin().androidInfo).version.sdkInt >= 30;
  } catch (_) {
    return false;
  }
}

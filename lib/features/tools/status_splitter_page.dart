import 'dart:async';
import 'dart:io';

import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../VideoPLayer/4kPlayer/Extras/media_tools.dart';
import '../../VideoPLayer/4kPlayer/Extras/vx_ui.dart';
import '../../ads/ads_manager.dart';
import 'tool_math.dart';
import 'tool_strings.dart';
import 'tool_ui.dart';

/// Cuts a video into 30 / 60 / 90-second parts for WhatsApp Status or
/// Instagram, saves them to Movies/Vidnexa/Status/<name>/ and can hand them
/// all to the share sheet at once. Runs while the app is open; leaving the
/// screen or closing the app cancels and removes unfinished parts.
class StatusSplitterPage extends StatefulWidget {
  const StatusSplitterPage({super.key, required this.path, required this.title});

  final String path;
  final String title;

  @override
  State<StatusSplitterPage> createState() => _StatusSplitterPageState();
}

class _StatusSplitterPageState extends State<StatusSplitterPage> with WidgetsBindingObserver {
  static const _prefLen = 'status_split_seconds';

  ToolVideoInfo? _info;
  int _seconds = kStatusPartSeconds.first;
  bool _waQuality = true;

  bool _busy = false;
  bool _cancelled = false;
  Directory? _workDir;

  /// Parts already cut with the current settings, reused by Save after
  /// Share (or the other way round).
  List<String>? _done;
  String? _doneSignature;

  String get _lang => context.read<LocaleProvider>().locale.languageCode;
  String _t(String k) => ToolStrings.t(_lang, k);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SharedPreferences.getInstance().then((p) {
      final s = p.getInt(_prefLen);
      if (s != null && kStatusPartSeconds.contains(s) && mounted) setState(() => _seconds = s);
    }).catchError((_) {});
    ToolVideoInfo.load(widget.path).then((i) {
      if (mounted) setState(() => _info = i);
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
    // App being closed: stop and remove the half-made parts.
    if (state == AppLifecycleState.detached && _busy) _abort();
  }

  Future<Directory> _dir() async =>
      Directory('${(await getTemporaryDirectory()).path}/status_parts');

  /// Parts left over from a run the app was killed in the middle of.
  Future<void> _cleanStale() async {
    try {
      final d = await _dir();
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
  }

  void _abort() {
    _cancelled = true;
    MediaTools.instance.cancel().catchError((_) {});
    final d = _workDir;
    if (d != null) d.delete(recursive: true).catchError((_) => d);
    _done = null;
  }

  List<SplitPart> get _parts =>
      _info == null ? const [] : splitParts(_info!.duration, Duration(seconds: _seconds));

  String get _signature => '$_seconds|$_waQuality';

  String get _baseName => safeFileName(widget.title);

  /// Cuts every part into the cache folder. Null when cancelled or failed.
  Future<List<String>?> _cutAll() async {
    if (_done != null && _doneSignature == _signature && _done!.every((p) => File(p).existsSync())) {
      return _done;
    }
    final parts = _parts;
    if (parts.isEmpty) return null;

    final dir = await _dir();
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    _workDir = dir;
    if (!mounted) return null;

    _cancelled = false;
    setState(() => _busy = true);
    final title = ValueNotifier<String>('');
    final overall = StreamController<double>.broadcast();
    var current = 0;
    final sub = MediaTools.instance.progress.listen((p) {
      overall.add((current + p / 100) / parts.length * 100);
    });
    final dialog = showToolProgress(
      context,
      title: title,
      progress: overall.stream,
      cancelLabel: _t('tool_cancel'),
      onCancel: () {
        _abort();
        Navigator.of(context, rootNavigator: true).pop();
      },
    );

    final outs = <String>[];
    var failed = false;
    try {
      for (final part in parts) {
        if (_cancelled) break;
        current = part.number - 1;
        title.value = _t('st_working').replaceAll('{n}', '${part.number}').replaceAll('{t}', '${parts.length}');
        overall.add(current / parts.length * 100);
        final out = '${dir.path}/$_baseName – Part ${part.number}.mp4';
        await MediaTools.instance.export(
          path: widget.path,
          out: out,
          start: part.start,
          end: part.end,
          // Re-encoded either way: a part starting between keyframes is
          // transcoded by Media3, so it never opens on a black frame.
          shortSide: _waQuality ? kStatusShortSide : null,
          videoBitrate: _waQuality ? kStatusVideoBps : null,
        );
        outs.add(out);
      }
    } catch (e) {
      if (!_cancelled) {
        failed = true;
        debugPrint('Status split failed: $e');
      }
    } finally {
      await sub.cancel();
      if (!_cancelled && mounted) Navigator.of(context, rootNavigator: true).pop();
      await dialog;
      await overall.close();
      if (mounted) setState(() => _busy = false);
    }

    if (_cancelled || failed || outs.length != parts.length) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
      _toast(_t(_cancelled ? 'tool_cancelled' : 'tool_failed'));
      return null;
    }
    _done = outs;
    _doneSignature = _signature;
    SharedPreferences.getInstance().then((p) => p.setInt(_prefLen, _seconds)).catchError((_) => false);
    return outs;
  }

  Future<bool> _saveAll(List<String> files) async {
    try {
      if (!await Gal.hasAccess(toAlbum: true) && !await Gal.requestAccess(toAlbum: true)) {
        _toast(_t('tool_no_permission'));
        return false;
      }
      final dir = 'Vidnexa/Status/$_baseName';
      for (final f in files) {
        await MediaTools.instance.saveVideo(f, dir: dir, name: f.split('/').last);
      }
      _toast(_t('st_saved').replaceAll('{n}', '${files.length}').replaceAll('{where}', 'Movies/$dir'));
      return true;
    } catch (e) {
      debugPrint('Status save failed: $e');
      _toast(_t('tool_failed'));
      return false;
    }
  }

  Future<void> _save() async {
    final files = await _cutAll();
    if (files != null) await _saveAll(files);
  }

  /// Cuts, saves (so the parts are kept) and offers all parts to the share
  /// sheet together; the user picks WhatsApp or anything else.
  Future<void> _cutAndShare() async {
    final files = await _cutAll();
    if (files == null) return;
    if (!await _saveAll(files)) return;
    AdsManager.skipNextAppOpen();
    await SharePlus.instance.share(ShareParams(files: [for (final f in files) XFile(f, mimeType: 'video/mp4')]));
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
    final parts = _parts;
    final total = info?.duration ?? Duration.zero;

    String summary() {
      if (parts.isEmpty) return '';
      if (parts.length == 1 && total < Duration(seconds: _seconds)) return t('st_one_part');
      final last = parts.last.length;
      if (last.inSeconds == _seconds) {
        return t('st_summary_even').replaceAll('{n}', '${parts.length}').replaceAll('{s}', '$_seconds');
      }
      return t('st_summary')
          .replaceAll('{n}', '${parts.length}')
          .replaceAll('{s}', '${(last.inMilliseconds / 1000).round()}');
    }

    return Scaffold(
      backgroundColor: VxColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            ToolHeader(title: t('st_title')),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  ToolPreview(path: widget.path, title: widget.title, info: info),
                  const SizedBox(height: 18),
                  VxLabel(t('st_part_len')),
                  Row(
                    children: [
                      for (final (i, s) in kStatusPartSeconds.indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: ToolChoiceCard(
                            title: '${s}s',
                            subtitle: t(const ['st_old_wa', 'st_new_wa', 'st_insta'][i]),
                            selected: s == _seconds,
                            onTap: _busy ? null : () => setState(() => _seconds = s),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (info != null) ...[
                    Text(
                      summary(),
                      style: const TextStyle(
                        fontFamily: 'Poppins',
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _PartsBar(parts: parts),
                    const SizedBox(height: 12),
                    for (final p in parts)
                      _PartRow(
                        label: t('st_part').replaceAll('{n}', '${p.number}'),
                        range: '${vxTime(p.start)} – ${vxTime(p.end)}',
                        size: '~${formatBytes(estimatePartBytes(
                          p.length,
                          whatsAppQuality: _waQuality,
                          total: total,
                          sourceBytes: info.sizeBytes,
                        ))}',
                        color: _PartsBar.colorFor(p.number),
                      ),
                    const SizedBox(height: 10),
                  ] else
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator(color: VxColors.accent)),
                    ),
                  VxSwitchTile(
                    title: t('st_wa_quality'),
                    subtitle: t('st_wa_quality_sub'),
                    value: _waQuality,
                    onChanged: _busy ? (_) {} : (v) => setState(() => _waQuality = v),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: VxOutlineButton(
                      icon: Icons.download_rounded,
                      label: t('st_save'),
                      onPressed: _busy || parts.isEmpty ? null : _save,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: VxPrimaryButton(
                      icon: Icons.send_rounded,
                      label: t('st_cut_share'),
                      onPressed: _busy || parts.isEmpty ? null : _cutAndShare,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One coloured block per part, as wide as the part is long.
class _PartsBar extends StatelessWidget {
  const _PartsBar({required this.parts});

  final List<SplitPart> parts;

  static const _colors = [
    Color(0xFF8B5CF6),
    Color(0xFF22C55E),
    Color(0xFFF59E0B),
    Color(0xFF06B6D4),
    Color(0xFFEC4899),
  ];

  static Color colorFor(int number) => _colors[(number - 1) % _colors.length];

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        height: 30,
        child: Row(
          children: [
            for (final p in parts)
              Expanded(
                flex: p.length.inMilliseconds.clamp(1, 1 << 30),
                child: Container(
                  margin: const EdgeInsets.only(right: 2),
                  color: colorFor(p.number),
                  alignment: Alignment.center,
                  // Numbers only where they fit (long videos have many parts).
                  child: parts.length <= 24
                      ? FittedBox(
                          child: Text(
                            '${p.number}',
                            style: const TextStyle(
                              fontFamily: 'Poppins',
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        )
                      : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PartRow extends StatelessWidget {
  const _PartRow({required this.label, required this.range, required this.size, required this.color});

  final String label;
  final String range;
  final String size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 12.5);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Poppins',
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(range, style: muted)),
          Text(size, style: muted),
        ],
      ),
    );
  }
}

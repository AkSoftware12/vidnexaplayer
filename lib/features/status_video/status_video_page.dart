import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:on_audio_query_forked/on_audio_query.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../LocalMusic/AudioServiceInit/audio_service_init.dart';
import '../../LocalMusic/MusicLibrary/music_library_store.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../Utils/app_palette.dart';
import '../../VideoPLayer/4kPlayer/Extras/media_tools.dart';
import '../../ads/ads_manager.dart';
import '../gallery/domain/entities/photo_entity.dart';
import '../gallery/domain/repositories/gallery_repository.dart';
import '../gallery/presentation/pages/photo_picker_page.dart';
import '../tools/tool_ui.dart';
import 'status_video_math.dart';
import 'status_video_strings.dart';

/// Gallery → Tools → "Photo से Status video", step 1: the gallery's own
/// photo picker (2–20, numbered in tap order) with "आगे" at the bottom,
/// which replaces itself with the editor.
class StatusVideoPicker extends StatelessWidget {
  const StatusVideoPicker({super.key, required this.repository});

  final GalleryRepository repository;

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    return PhotoPickerPage(
      repository: repository,
      title: StatusVideoStrings.t(lang, 'sv_pick_title'),
      minSelection: kStatusMinPhotos,
      maxSelection: kStatusMaxPhotos,
      nextLabel: StatusVideoStrings.t(lang, 'sv_next'),
      onNext: (ctx, photos) => Navigator.of(ctx).pushReplacement(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'StatusVideoEditorScreen'),
          builder: (_) => StatusVideoPage(repository: repository, photos: photos),
        ),
      ),
    );
  }
}

/// Step 2: the editor. A 9:16 preview (▶ plays the slideshow with the song),
/// the photo strip (drag up to move, hold to remove, + to add), the options
/// (song with its start, seconds per photo, effect, one line of text) and
/// Save / "WhatsApp पर लगाएँ". Never more than 30 s. The video itself is
/// made by Media3 Transformer on the Android side (MediaTools.slideshow).
class StatusVideoPage extends StatefulWidget {
  const StatusVideoPage({super.key, required this.repository, required this.photos});

  final GalleryRepository repository;
  final List<PhotoEntity> photos;

  @override
  State<StatusVideoPage> createState() => _StatusVideoPageState();
}

class _StatusVideoPageState extends State<StatusVideoPage> with SingleTickerProviderStateMixin {
  late List<PhotoEntity> _photos = List.of(widget.photos);
  late int _perPhotoMs = fitPerPhotoMs(widget.photos.length, 3000);
  StatusEffect _effect = StatusEffect.zoom;
  String _text = '';
  SongModel? _song;
  int _songStartMs = 0;
  int _current = 0;

  final Map<String, Uint8List?> _thumbs = {};

  late final AnimationController _play = AnimationController(vsync: this);
  AudioPlayer? _audio;

  bool _busy = false;
  bool _cancelled = false;

  /// The last video made and saved, reused while nothing changed (Save then
  /// WhatsApp makes it once).
  String? _madeSig;
  String? _madePath;
  Map<String, dynamic>? _saved;

  static const Color _whatsAppGreen = Color(0xFF16A34A);

  String get _lang => context.read<LocaleProvider>().locale.languageCode;
  String _t(String k) => StatusVideoStrings.t(_lang, k);

  int get _totalMs => statusTotalMs(_photos.length, _perPhotoMs);
  bool get _tooLong => _totalMs > kStatusMaxMs;

  String get _signature =>
      '${_photos.map((p) => p.id).join(',')}|$_perPhotoMs|${_effect.name}|$_text|${_song?.id}|$_songStartMs';

  @override
  void initState() {
    super.initState();
    _play.addStatusListener((s) {
      if (s == AnimationStatus.completed) _stopPreview();
    });
    _loadThumbs();
  }

  @override
  void dispose() {
    if (_busy) MediaTools.instance.cancel().catchError((_) {});
    _play.dispose();
    _audio?.dispose();
    super.dispose();
  }

  Future<void> _loadThumbs() async {
    for (final p in List.of(_photos)) {
      if (_thumbs.containsKey(p.id)) continue;
      Uint8List? bytes;
      try {
        bytes = await widget.repository.thumbnail(p.id, 540);
      } catch (_) {}
      if (!mounted) return;
      setState(() => _thumbs[p.id] = bytes);
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  // ---------------------------------------------------------------- preview

  Future<void> _togglePreview() async {
    if (_play.isAnimating) {
      _stopPreview();
      return;
    }
    _play.duration = Duration(milliseconds: _totalMs.clamp(1000, 600000));
    unawaited(_play.forward(from: 0));
    final song = _song;
    final uri = song?.uri;
    if (song != null && uri != null) {
      try {
        if (AudioServiceInit.isReady && AudioServiceInit.handler.playbackState.value.playing) {
          await AudioServiceInit.handler.pause();
        }
        final player = _audio ??= AudioPlayer();
        await player.setAudioSource(AudioSource.uri(Uri.parse(uri)));
        await player.seek(Duration(milliseconds: _songStartMs));
        if (_play.isAnimating) unawaited(player.play());
      } catch (e) {
        debugPrint('[status video] preview song failed: $e');
      }
    }
    if (mounted) setState(() {});
  }

  void _stopPreview() {
    _play.stop();
    _play.value = 0;
    _audio?.pause().catchError((_) {});
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------------ photos

  void _move(int from, int to) {
    if (from == to || from < 0 || to < 0 || from >= _photos.length || to >= _photos.length) return;
    _stopPreview();
    setState(() {
      _photos.insert(to, _photos.removeAt(from));
      _current = to;
    });
  }

  void _remove(int i) {
    if (_photos.length <= kStatusMinPhotos) {
      _toast(_t('sv_min_photos'));
      return;
    }
    _stopPreview();
    final removed = _photos[i];
    setState(() {
      _photos.removeAt(i);
      _current = _current.clamp(0, _photos.length - 1);
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(_t('sv_removed')),
        action: SnackBarAction(
          label: _t('sv_undo'),
          onPressed: () {
            if (!mounted || _photos.length >= kStatusMaxPhotos) return;
            setState(() => _photos.insert(i.clamp(0, _photos.length), removed));
          },
        ),
      ));
  }

  Future<void> _add() async {
    final room = kStatusMaxPhotos - _photos.length;
    if (room <= 0) return;
    _stopPreview();
    final picked = await Navigator.of(context).push<List<PhotoEntity>>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'PhotoPickerScreen_StatusVideo'),
        builder: (_) => PhotoPickerPage(
          repository: widget.repository,
          title: _t('sv_pick_title'),
          minSelection: 1,
          maxSelection: room,
        ),
      ),
    );
    if (!mounted || picked == null || picked.isEmpty) return;
    setState(() {
      final have = {for (final p in _photos) p.id};
      _photos.addAll(picked.where((p) => !have.contains(p.id)).take(room));
    });
    unawaited(_loadThumbs());
  }

  // ----------------------------------------------------------------- options

  Future<bool> _audioAccess() async {
    try {
      var sdk = 33;
      if (Platform.isAndroid) sdk = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
      final permission = sdk >= 33 ? Permission.audio : Permission.storage;
      if (await permission.isGranted) return true;
      return (await permission.request()).isGranted;
    } catch (_) {
      return true;
    }
  }

  Future<void> _pickSong() async {
    _stopPreview();
    if (!await _audioAccess()) {
      _toast(_t('sv_song_access'));
      return;
    }
    await MusicLibraryStore.instance.ensureSongs();
    if (!mounted) return;
    final songs = MusicLibraryStore.instance.songs.value ?? const <SongModel>[];
    final choice = await showModalBottomSheet<_SongChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => _SongSheet(songs: songs, lang: _lang, currentId: _song?.id),
    );
    if (!mounted || choice == null) return;
    setState(() {
      _song = choice.song;
      _songStartMs = 0;
    });
  }

  Future<void> _pickSeconds() async {
    _stopPreview();
    final options = [for (final s in kStatusSecondsChoices) s * 1000];
    if (!options.contains(_perPhotoMs)) options.insert(0, _perPhotoMs);
    final picked = await _choiceSheet<int>(
      _t('sv_per_photo'),
      [for (final ms in options) (ms, _t('sv_secs').replaceAll('{n}', secondsLabel(ms)))],
      _perPhotoMs,
    );
    if (picked != null && mounted) setState(() => _perPhotoMs = picked);
  }

  Future<void> _pickEffect() async {
    _stopPreview();
    final picked = await _choiceSheet<StatusEffect>(
      _t('sv_effect'),
      [for (final e in StatusEffect.values) (e, _effectLabel(e))],
      _effect,
    );
    if (picked != null && mounted) setState(() => _effect = picked);
  }

  Future<void> _editText() async {
    _stopPreview();
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _TextDialog(initial: _text, lang: _lang),
    );
    if (text != null && mounted) setState(() => _text = text.trim());
  }

  /// [tr] is passed from build(), where context.read must not be used.
  String _effectLabel(StatusEffect e, [String Function(String)? tr]) {
    final t = tr ?? _t;
    return switch (e) {
      StatusEffect.zoom => t('sv_zoom'),
      StatusEffect.fade => t('sv_fade'),
      StatusEffect.slide => t('sv_slide'),
    };
  }

  Future<T?> _choiceSheet<T>(String title, List<(T, String)> options, T selected) {
    return showModalBottomSheet<T>(
      context: context,
      backgroundColor: AppPalette.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: _style(16, AppPalette.textH, FontWeight.w700)),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final (value, label) in options)
                    _Chip(
                      label: label,
                      selected: value == selected,
                      onTap: () => Navigator.pop(ctx, value),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------- make

  /// Makes the video (or reuses the one already made for these settings).
  Future<String?> _make() async {
    if (_madeSig == _signature && _madePath != null && File(_madePath!).existsSync()) return _madePath;
    if (_tooLong || _photos.length < kStatusMinPhotos) return null;
    _stopPreview();

    final paths = <String>[];
    for (final p in _photos) {
      try {
        final f = await widget.repository.originalFile(p.id);
        if (f != null) paths.add(f.path);
      } catch (_) {}
    }
    if (!mounted) return null;
    if (paths.length < kStatusMinPhotos) {
      _toast(_t('sv_failed'));
      return null;
    }

    final dir = Directory('${(await getTemporaryDirectory()).path}/status_video_out');
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
      await dir.create(recursive: true);
    } catch (_) {}
    if (!mounted) return null;
    final out = '${dir.path}/Vidnexa_Status_${DateTime.now().millisecondsSinceEpoch}.mp4';

    _cancelled = false;
    setState(() => _busy = true);
    final title = ValueNotifier<String>(_t('sv_making'));
    final progress = StreamController<double>.broadcast();
    final sub = MediaTools.instance.progress.listen(progress.add);
    final dialog = showToolProgress(
      context,
      title: title,
      progress: progress.stream,
      cancelLabel: _t('sv_cancel'),
      onCancel: () {
        _cancelled = true;
        MediaTools.instance.cancel().catchError((_) {});
        Navigator.of(context, rootNavigator: true).pop();
      },
    );

    String? made;
    try {
      made = await MediaTools.instance.slideshow(
        photos: paths,
        perPhoto: Duration(milliseconds: _perPhotoMs),
        effect: _effect.name,
        text: _text.isEmpty ? null : _text,
        audio: _song?.uri ?? _song?.data,
        audioStart: Duration(milliseconds: _songStartMs),
        out: out,
        videoBitrate: kStatusVideoBitrate,
      );
    } catch (e) {
      if (!_cancelled) debugPrint('[status video] failed: $e');
      made = null;
    } finally {
      await sub.cancel();
      if (!_cancelled && mounted) Navigator.of(context, rootNavigator: true).pop();
      await dialog;
      await progress.close();
      if (mounted) setState(() => _busy = false);
    }

    if (_cancelled) {
      _toast(_t('sv_cancelled'));
      return null;
    }
    if (made == null) {
      _toast(_t('sv_failed'));
      return null;
    }
    _madeSig = _signature;
    _madePath = made;
    _saved = null;
    return made;
  }

  /// Makes and saves into the gallery album "Vidnexa Status".
  Future<Map<String, dynamic>?> _makeAndSave() async {
    final path = await _make();
    if (path == null || !mounted) return null;
    final already = _saved;
    if (already != null) return already;
    try {
      if (!await Gal.hasAccess(toAlbum: true) && !await Gal.requestAccess(toAlbum: true)) {
        _toast(_t('sv_no_permission'));
        return null;
      }
      final saved = await MediaTools.instance.saveVideo(path, dir: kStatusAlbum, name: path.split('/').last);
      _saved = saved;
      _toast(_t('sv_saved'));
      return saved;
    } catch (e) {
      debugPrint('[status video] save failed: $e');
      _toast(_t('sv_failed'));
      return null;
    }
  }

  Future<void> _save() async {
    await _makeAndSave();
  }

  Future<void> _whatsApp() async {
    final saved = await _makeAndSave();
    final path = _madePath;
    if (saved == null || path == null || !mounted) return;
    AdsManager.skipNextAppOpen();
    final uri = saved['uri'] as String?;
    var sent = false;
    try {
      sent = uri != null && await MediaTools.instance.shareVideoToWhatsApp(uri);
    } catch (_) {}
    if (sent) return;
    _toast(_t('sv_no_whatsapp'));
    await SharePlus.instance.share(ShareParams(files: [XFile(path, mimeType: 'video/mp4')]));
  }

  // ------------------------------------------------------------------ build

  TextStyle _style(double size, Color color, [FontWeight weight = FontWeight.w500]) =>
      TextStyle(fontFamily: 'Poppins', fontSize: size, color: color, fontWeight: weight);

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => StatusVideoStrings.t(lang, k);
    final totalLabel = t('sv_secs').replaceAll('{n}', secondsLabel(_totalMs));
    final canMake = !_busy && !_tooLong && _photos.length >= kStatusMinPhotos;

    return Scaffold(
      backgroundColor: AppPalette.surface,
      body: SafeArea(
        child: Column(
          children: [
            // Header: back, title, total time.
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.maybePop(context),
                    icon: Icon(Icons.arrow_back_rounded, color: AppPalette.textH),
                  ),
                  Expanded(child: Text(t('sv_title'), style: _style(18, AppPalette.textH, FontWeight.w700))),
                  Text(
                    totalLabel,
                    style: _style(13, _tooLong ? const Color(0xFFDC2626) : AppPalette.textS, FontWeight.w600),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                children: [
                  Center(child: _preview(context)),
                  const SizedBox(height: 12),
                  _strip(),
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 10),
                    child: Text(t('sv_strip_hint'), style: _style(11, AppPalette.textS)),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _OptionCard(
                          label: t('sv_song'),
                          value: _song == null ? t('sv_song_pick') : '♪ ${_song!.title}',
                          onTap: _busy ? null : _pickSong,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _OptionCard(
                          label: t('sv_per_photo'),
                          value: t('sv_secs').replaceAll('{n}', secondsLabel(_perPhotoMs)),
                          onTap: _busy ? null : _pickSeconds,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _OptionCard(
                          label: t('sv_effect'),
                          value: _effectLabel(_effect, t),
                          onTap: _busy ? null : _pickEffect,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _OptionCard(
                          label: t('sv_text'),
                          value: _text.isEmpty ? t('sv_text_add') : _text,
                          onTap: _busy ? null : _editText,
                        ),
                      ),
                    ],
                  ),
                  if (_song != null) _songStart(t),
                  if (_tooLong) _tooLongRow(t),
                  const SizedBox(height: 8),
                  Text(t('sv_note'), style: _style(11, AppPalette.textS)),
                ],
              ),
            ),
            // Save / WhatsApp.
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: _Button(
                      label: t('sv_save'),
                      icon: Icons.download_rounded,
                      background: AppPalette.card,
                      foreground: AppPalette.textH,
                      border: AppPalette.border,
                      onTap: canMake ? _save : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 3,
                    child: _Button(
                      label: t('sv_whatsapp'),
                      icon: Icons.send_rounded,
                      background: _whatsAppGreen,
                      foreground: Colors.white,
                      onTap: canMake ? _whatsApp : null,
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

  Widget _songStart(String Function(String) t) {
    final song = _song!;
    final songMs = song.duration ?? 0;
    final maxStart = (songMs - _totalMs).clamp(0, songMs).toInt();
    final start = _songStartMs.clamp(0, maxStart).toInt();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Text(
            t('sv_song_start').replaceAll('{t}', _clock(start)),
            style: _style(12, AppPalette.textB, FontWeight.w600),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: AppPalette.accent,
                inactiveTrackColor: AppPalette.border,
                thumbColor: AppPalette.accent,
                overlayColor: AppPalette.accent.withValues(alpha: 0.15),
                trackHeight: 3,
              ),
              child: Slider(
                value: start.toDouble(),
                min: 0,
                max: maxStart <= 0 ? 1 : maxStart.toDouble(),
                onChanged: maxStart <= 0 || _busy
                    ? null
                    : (v) {
                        _stopPreview();
                        setState(() => _songStartMs = (v ~/ 1000) * 1000);
                      },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tooLongRow(String Function(String) t) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: const Color(0xFFDC2626).withValues(alpha: AppPalette.isDark ? 0.22 : 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              t('sv_too_long').replaceAll('{t}', secondsLabel(_totalMs)),
              style: _style(12, AppPalette.textH),
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _perPhotoMs = fitPerPhotoMs(_photos.length, _perPhotoMs)),
            child: Text(t('sv_fit'), style: _style(12.5, AppPalette.accent, FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  static String _clock(int ms) {
    final s = ms ~/ 1000;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  // The 9:16 preview: the current photo, or the slideshow while ▶ plays.
  Widget _preview(BuildContext context) {
    final height = (MediaQuery.sizeOf(context).height * 0.42).clamp(220.0, 520.0).toDouble();
    return SizedBox(
      height: height,
      width: height * 9 / 16,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: GestureDetector(
          onTap: _togglePreview,
          child: AnimatedBuilder(
            animation: _play,
            builder: (context, _) {
              final playing = _play.isAnimating;
              final n = _photos.length;
              var index = n == 0 ? 0 : _current.clamp(0, n - 1).toInt();
              var local = 0.0;
              if (playing && n > 0) {
                final elapsed = _play.value * _totalMs;
                index = (elapsed ~/ _perPhotoMs).clamp(0, n - 1).toInt();
                local = ((elapsed - index * _perPhotoMs) / _perPhotoMs).clamp(0.0, 1.0).toDouble();
              }
              return Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Colors.black),
                  if (n > 0) _animatedFrame(_photos[index], index, local, playing),
                  if (_text.isNotEmpty)
                    Positioned(
                      left: 10,
                      right: 10,
                      top: height * 0.11,
                      child: Text(
                        _text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'Poppins',
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          shadows: [Shadow(blurRadius: 6, color: Colors.black87)],
                        ),
                      ),
                    ),
                  if (!playing)
                    Center(
                      child: Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.92),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.play_arrow_rounded, size: 34, color: AppPalette.accent),
                      ),
                    ),
                  if (playing)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        value: _play.value,
                        minHeight: 3,
                        backgroundColor: Colors.white24,
                        valueColor: AlwaysStoppedAnimation<Color>(AppPalette.accent),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// One photo as the video will show it (whole, on a blurred fill), with
  /// the chosen motion at [p] (0..1 through its time).
  Widget _animatedFrame(PhotoEntity photo, int index, double p, bool playing) {
    final bytes = _thumbs[photo.id];
    Widget frame = bytes == null
        ? const SizedBox.expand()
        : Stack(
            fit: StackFit.expand,
            children: [
              ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true),
              ),
              const ColoredBox(color: Color(0x73000000)),
              Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true),
            ],
          );
    if (!playing) return frame;
    final ms = _perPhotoMs.toDouble();
    switch (_effect) {
      case StatusEffect.zoom:
        final s = index.isEven ? 1 + 0.12 * p : 1.12 - 0.12 * p;
        frame = Transform.scale(scale: s, child: frame);
      case StatusEffect.fade:
        final edge = (400 / ms).clamp(0.01, 0.34).toDouble();
        final o = [1.0, p / edge, (1 - p) / edge].reduce((a, b) => a < b ? a : b).clamp(0.0, 1.0).toDouble();
        frame = Opacity(opacity: o, child: frame);
      case StatusEffect.slide:
        final q = (p * ms / 450).clamp(0.0, 1.0).toDouble();
        final eased = 1 - (1 - q) * (1 - q) * (1 - q);
        frame = FractionalTranslation(translation: Offset(1 - eased, 0), child: frame);
    }
    return frame;
  }

  // The photo strip: numbered thumbnails, drag up to move onto another
  // slot, hold to remove, "+" to add.
  Widget _strip() {
    const size = 58.0;
    return SizedBox(
      height: size + 8,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _photos.length + (_photos.length < kStatusMaxPhotos ? 1 : 0),
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          if (i == _photos.length) {
            return InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _busy ? null : _add,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppPalette.border, width: 1.5),
                ),
                child: Icon(Icons.add_rounded, color: AppPalette.textS),
              ),
            );
          }
          final photo = _photos[i];
          final thumb = _thumbTile(photo, i, size, selected: i == _current);
          return DragTarget<int>(
            onWillAcceptWithDetails: (d) => d.data != i,
            onAcceptWithDetails: (d) => _move(d.data, i),
            builder: (context, candidates, _) => AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: EdgeInsets.only(left: candidates.isEmpty ? 0 : 6),
              child: Draggable<int>(
                data: i,
                // Sideways drags scroll the strip; dragging up picks a photo up.
                affinity: Axis.vertical,
                feedback: Material(
                  color: Colors.transparent,
                  child: Opacity(opacity: 0.9, child: _thumbTile(photo, i, size, selected: true)),
                ),
                childWhenDragging: Opacity(opacity: 0.3, child: thumb),
                child: GestureDetector(
                  onTap: () {
                    _stopPreview();
                    setState(() => _current = i);
                  },
                  onLongPress: _busy ? null : () => _remove(i),
                  child: thumb,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _thumbTile(PhotoEntity photo, int i, double size, {required bool selected}) {
    final bytes = _thumbs[photo.id];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: selected ? AppPalette.accent : Colors.transparent, width: 2.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: Stack(
          fit: StackFit.expand,
          children: [
            bytes == null
                ? ColoredBox(color: AppPalette.raised)
                : Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true),
            Positioned(
              top: 3,
              left: 3,
              child: Container(
                width: 18,
                height: 18,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppPalette.accent, shape: BoxShape.circle),
                child: Text(
                  '${i + 1}',
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.onAccent,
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

/// One of the four option boxes (Song, Each photo, Effect, Text).
class _OptionCard extends StatelessWidget {
  const _OptionCard({required this.label, required this.value, required this.onTap});

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppPalette.card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppPalette.border),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: 'Poppins', fontSize: 10.5, color: AppPalette.textS),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppPalette.textH,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppPalette.accent : AppPalette.raised,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: selected ? AppPalette.onAccent : AppPalette.textH,
            ),
          ),
        ),
      ),
    );
  }
}

class _Button extends StatelessWidget {
  const _Button({
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onTap,
    this.border,
  });

  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;
  final Color? border;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: border == null ? null : Border.all(color: border!),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: foreground),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: foreground,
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

/// What the song sheet returned: a song, or "no song" (null [song]).
class _SongChoice {
  const _SongChoice(this.song);
  final SongModel? song;
}

class _SongSheet extends StatelessWidget {
  const _SongSheet({required this.songs, required this.lang, required this.currentId});

  final List<SongModel> songs;
  final String lang;
  final int? currentId;

  @override
  Widget build(BuildContext context) {
    String t(String k) => StatusVideoStrings.t(lang, k);
    final height = MediaQuery.sizeOf(context).height * 0.7;
    TextStyle style(double size, Color color, [FontWeight w = FontWeight.w500]) =>
        TextStyle(fontFamily: 'Poppins', fontSize: size, color: color, fontWeight: w);
    return SafeArea(
      top: false,
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
              child: Row(
                children: [
                  Expanded(child: Text(t('sv_song'), style: style(16, AppPalette.textH, FontWeight.w700))),
                  TextButton(
                    onPressed: () => Navigator.pop(context, const _SongChoice(null)),
                    child: Text(t('sv_song_none'), style: style(13, AppPalette.accent, FontWeight.w600)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: songs.isEmpty
                  ? Center(child: Text(t('sv_no_songs'), style: style(13, AppPalette.textS)))
                  : ListView.builder(
                      itemCount: songs.length,
                      itemBuilder: (context, i) {
                        final s = songs[i];
                        final selected = s.id == currentId;
                        return ListTile(
                          leading: Icon(Icons.music_note_rounded,
                              color: selected ? AppPalette.accent : AppPalette.textS),
                          title: Text(
                            s.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style(13.5, selected ? AppPalette.accent : AppPalette.textH, FontWeight.w600),
                          ),
                          subtitle: Text(
                            s.artist ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style(11.5, AppPalette.textS),
                          ),
                          onTap: () => Navigator.pop(context, _SongChoice(s)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One line of text, owned controller (disposed with the dialog).
class _TextDialog extends StatefulWidget {
  const _TextDialog({required this.initial, required this.lang});

  final String initial;
  final String lang;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    String t(String k) => StatusVideoStrings.t(widget.lang, k);
    return AlertDialog(
      backgroundColor: AppPalette.card,
      title: Text(
        t('sv_text'),
        style: TextStyle(fontFamily: 'Poppins', color: AppPalette.textH, fontWeight: FontWeight.w700),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 40,
        maxLines: 1,
        style: TextStyle(fontFamily: 'Poppins', color: AppPalette.textH),
        decoration: InputDecoration(
          hintText: t('sv_text_hint'),
          hintStyle: TextStyle(fontFamily: 'Poppins', color: AppPalette.textS),
        ),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(t('sv_done'), style: TextStyle(fontFamily: 'Poppins', color: AppPalette.accent)),
        ),
      ],
    );
  }
}

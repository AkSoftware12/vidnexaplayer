import 'dart:async';
import 'dart:io';

import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../NotifyListeners/LanguageProvider/feature_strings.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../ads/ads_manager.dart';
import '../common/nf_ui.dart';
import 'ringtone_service.dart';

/// Sets [r] as the default [kind] sound. When "Modify system settings" is
/// missing it opens that system screen and finishes the job on return
/// (through [RingtoneSetter.resume]).
class RingtoneSetter {
  RingtoneSetter(this.onResult);

  /// Called with the strings key of the outcome.
  final void Function(String key) onResult;

  SavedRingtone? _pending;
  RingtoneKind? _pendingKind;

  Future<void> set(SavedRingtone r, RingtoneKind kind) async {
    final svc = RingtoneService.instance;
    try {
      if (await svc.canWriteSettings()) {
        final ok = await svc.setAs(r, kind);
        onResult(ok ? _doneKey(kind) : 'rt_set_failed');
        return;
      }
      _pending = r;
      _pendingKind = kind;
      AdsManager.skipNextAppOpen();
      await svc.requestWriteSettings();
    } catch (_) {
      // No settings screen (Android TV) or the call failed: nothing will
      // come back on resume, so drop the pending request.
      _pending = null;
      _pendingKind = null;
      onResult('rt_set_failed');
    }
  }

  /// Call from didChangeAppLifecycleState(resumed).
  Future<void> resume() async {
    final r = _pending;
    final kind = _pendingKind;
    if (r == null || kind == null) return;
    _pending = null;
    _pendingKind = null;
    final svc = RingtoneService.instance;
    if (!await svc.canWriteSettings()) {
      onResult('rt_perm_denied');
      return;
    }
    final ok = await svc.setAs(r, kind);
    onResult(ok ? _doneKey(kind) : 'rt_set_failed');
  }

  static String _doneKey(RingtoneKind k) => switch (k) {
        RingtoneKind.ringtone => 'rt_set_ringtone_done',
        RingtoneKind.notification => 'rt_set_notification_done',
        RingtoneKind.alarm => 'rt_set_alarm_done',
      };
}

Future<void> shareRingtone(SavedRingtone r, {String? tempPath}) async {
  final path = tempPath != null && File(tempPath).existsSync() ? tempPath : r.path;
  AdsManager.skipNextAppOpen();
  try {
    await SharePlus.instance.share(ShareParams(files: [XFile(path, name: r.name)], subject: r.name));
  } catch (_) {}
}

class RingtoneSavedPage extends StatefulWidget {
  const RingtoneSavedPage({super.key, required this.ringtone, required this.kind, this.tempPath});
  final SavedRingtone ringtone;
  final RingtoneKind kind;
  final String? tempPath;

  @override
  State<RingtoneSavedPage> createState() => _RingtoneSavedPageState();
}

class _RingtoneSavedPageState extends State<RingtoneSavedPage> with WidgetsBindingObserver {
  late final RingtoneSetter _setter = RingtoneSetter(_toast);
  final AudioPlayer _player = AudioPlayer();
  bool _playing = false;
  StreamSubscription<PlayerState>? _sub;
  String _lang = 'en';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sub = _player.playerStateStream.listen((s) {
      final p = s.playing && s.processingState != ProcessingState.completed;
      if (s.processingState == ProcessingState.completed) _player.pause();
      if (mounted && p != _playing) setState(() => _playing = p);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _setter.resume();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _player.dispose();
    super.dispose();
  }

  void _toast(String key) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(FeatureStrings.t(_lang, key), style: const TextStyle(fontFamily: kNfFont)),
      ));
  }

  Future<void> _listen() async {
    if (_playing) {
      await _player.pause();
      return;
    }
    final path = widget.tempPath != null && File(widget.tempPath!).existsSync()
        ? widget.tempPath!
        : widget.ringtone.path;
    try {
      await _player.setFilePath(path);
      await _player.seek(Duration.zero);
      unawaited(_player.play());
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    _lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => FeatureStrings.t(_lang, k);
    final r = widget.ringtone;
    final secs = (r.length.inMilliseconds / 1000).round();

    Widget setButton(RingtoneKind k, IconData icon, String key) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: k == widget.kind
              ? NfPrimaryButton(label: t(key), icon: icon, onTap: () => _setter.set(r, k))
              : NfOutlineButton(label: t(key), icon: icon, onTap: () => _setter.set(r, k)),
        );

    return Scaffold(
      backgroundColor: NfColors.bg,
      appBar: nfAppBar(context, t('rt_title')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          const SizedBox(height: 12),
          Center(
            child: Container(
              width: 76,
              height: 76,
              decoration: const BoxDecoration(color: NfColors.greenBg, shape: BoxShape.circle),
              child: const Icon(Icons.check_rounded, color: NfColors.greenFg, size: 42),
            ),
          ),
          const SizedBox(height: 14),
          Text(t('rt_saved_title'), textAlign: TextAlign.center, style: nfText(20, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            '${r.name} · ${t('rt_seconds').replaceAll('{n}', '$secs')} · ${nfBytes(r.bytes)}',
            textAlign: TextAlign.center,
            style: nfText(12.5, color: NfColors.muted),
          ),
          Text(t('rt_saved_where'), textAlign: TextAlign.center, style: nfText(12, color: NfColors.muted)),
          const SizedBox(height: 22),
          setButton(RingtoneKind.ringtone, Icons.ring_volume_rounded, 'rt_set_ringtone'),
          setButton(RingtoneKind.notification, Icons.notifications_active_outlined, 'rt_set_notification'),
          setButton(RingtoneKind.alarm, Icons.alarm_rounded, 'rt_set_alarm'),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: NfOutlineButton(
                  label: t('rt_listen'),
                  icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  onTap: _listen,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: NfOutlineButton(
                  label: t('rt_share'),
                  icon: Icons.share_rounded,
                  onTap: () => shareRingtone(r, tempPath: widget.tempPath),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: NfOutlineButton(
                  label: t('rt_mine_short'),
                  icon: Icons.library_music_outlined,
                  onTap: () => Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(
                      settings: const RouteSettings(name: 'MyRingtonesScreen'),
                      builder: (_) => const MyRingtonesPage(),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(t('rt_perm_note'), textAlign: TextAlign.center, style: nfText(11.5, color: NfColors.muted)),
        ],
      ),
    );
  }
}

/// Every ringtone cut in the app, newest first.
class MyRingtonesPage extends StatefulWidget {
  const MyRingtonesPage({super.key});

  @override
  State<MyRingtonesPage> createState() => _MyRingtonesPageState();
}

class _MyRingtonesPageState extends State<MyRingtonesPage> with WidgetsBindingObserver {
  late final RingtoneSetter _setter = RingtoneSetter(_toast);
  final AudioPlayer _player = AudioPlayer();
  String? _playingUri;
  StreamSubscription<PlayerState>? _sub;
  String _lang = 'en';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    RingtoneService.instance.load();
    _sub = _player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed || !s.playing) {
        if (s.processingState == ProcessingState.completed) _player.pause();
        if (mounted && _playingUri != null && !s.playing) setState(() => _playingUri = null);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _setter.resume();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _player.dispose();
    super.dispose();
  }

  void _toast(String key) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(FeatureStrings.t(_lang, key), style: const TextStyle(fontFamily: kNfFont)),
      ));
  }

  Future<void> _toggle(SavedRingtone r) async {
    if (_playingUri == r.uri) {
      await _player.pause();
      setState(() => _playingUri = null);
      return;
    }
    try {
      await _player.setFilePath(r.path);
      setState(() => _playingUri = r.uri);
      unawaited(_player.play());
    } catch (_) {
      _toast('rt_play_failed');
    }
  }

  Future<void> _menu(SavedRingtone r) async {
    String t(String k) => FeatureStrings.t(_lang, k);
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: NfColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final e in const [
              ('ringtone', Icons.ring_volume_rounded, 'rt_set_ringtone'),
              ('notification', Icons.notifications_active_outlined, 'rt_set_notification'),
              ('alarm', Icons.alarm_rounded, 'rt_set_alarm'),
              ('share', Icons.share_rounded, 'rt_share'),
              ('forget', Icons.playlist_remove_rounded, 'rt_forget'),
            ])
              ListTile(
                leading: Icon(e.$2, color: NfColors.text),
                title: Text(t(e.$3), style: nfText(14)),
                onTap: () => Navigator.pop(c, e.$1),
              ),
          ],
        ),
      ),
    );
    switch (choice) {
      case 'ringtone':
        await _setter.set(r, RingtoneKind.ringtone);
      case 'notification':
        await _setter.set(r, RingtoneKind.notification);
      case 'alarm':
        await _setter.set(r, RingtoneKind.alarm);
      case 'share':
        await shareRingtone(r);
      case 'forget':
        await RingtoneService.instance.forget(r);
    }
  }

  @override
  Widget build(BuildContext context) {
    _lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => FeatureStrings.t(_lang, k);
    return Scaffold(
      backgroundColor: NfColors.bg,
      appBar: nfAppBar(context, t('rt_mine')),
      body: ValueListenableBuilder<List<SavedRingtone>>(
        valueListenable: RingtoneService.instance.saved,
        builder: (_, list, __) {
          if (list.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Text(t('rt_mine_empty'), textAlign: TextAlign.center, style: nfText(13.5, color: NfColors.muted)),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final r = list[i];
              final playing = _playingUri == r.uri;
              return Material(
                color: NfColors.card,
                borderRadius: BorderRadius.circular(14),
                child: ListTile(
                  onTap: () => _toggle(r),
                  leading: CircleAvatar(
                    backgroundColor: NfColors.violetBg,
                    child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: NfColors.violetFg),
                  ),
                  title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: nfText(13.5, weight: FontWeight.w600)),
                  subtitle: Text(
                    '${t('rt_seconds').replaceAll('{n}', '${(r.length.inMilliseconds / 1000).round()}')} · ${nfBytes(r.bytes)}',
                    style: nfText(11.5, color: NfColors.muted),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.more_vert_rounded, color: NfColors.text),
                    onPressed: () => _menu(r),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

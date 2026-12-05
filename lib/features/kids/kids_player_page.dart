import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';
import 'package:volume_controller/volume_controller.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../VideoPLayer/safe_player_dispose.dart';
import 'kids_clock.dart';
import 'kids_home_page.dart';
import 'kids_mode.dart';
import 'kids_pin.dart';
import 'kids_strings.dart';

/// The child's player: play/pause, ±10 s, volume (within the parent's
/// cap) and full screen — nothing else. Counts watch time and stops gently
/// when today's time is used up.
class KidsPlayerPage extends StatefulWidget {
  const KidsPlayerPage({super.key, required this.videos, required this.index});

  final List<AssetEntity> videos;
  final int index;

  @override
  State<KidsPlayerPage> createState() => _KidsPlayerPageState();
}

class _KidsPlayerPageState extends State<KidsPlayerPage> {
  late final Player _player = Player();
  late final VideoController _controller = VideoController(_player);
  late final int _index = widget.index;
  Timer? _tick;
  int _unsaved = 0;
  bool _controls = true;
  bool _full = false;
  bool _timeUp = false;
  double _volume = 0.5;
  StreamSubscription<double>? _volSub;

  KidsSettings get _s => KidsMode.instance.settings.value;

  @override
  void initState() {
    super.initState();
    _initVolume();
    if (KidsMode.instance.today.timeUp(_s.limitMinutes)) {
      _timeUp = true;
    } else {
      _open();
    }
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  Future<void> _initVolume() async {
    try {
      VolumeController.instance.showSystemUI = false;
      final v = await VolumeController.instance.getVolume();
      await _setVolume(v);
      // Hardware volume keys can't go past the cap either.
      _volSub = VolumeController.instance.addListener((v) {
        final c = capVolume(v, capOn: _s.volumeCapOn, cap: _s.volumeCap);
        if (c < v - 0.01) VolumeController.instance.setVolume(c);
        if (mounted) setState(() => _volume = c);
      }, fetchInitialVolume: false);
    } catch (_) {}
  }

  Future<void> _setVolume(double v) async {
    final c = capVolume(v, capOn: _s.volumeCapOn, cap: _s.volumeCap);
    if (mounted) setState(() => _volume = c);
    try {
      await VolumeController.instance.setVolume(c);
    } catch (_) {}
  }

  Future<void> _open() async {
    final file = await widget.videos[_index].file;
    if (file == null || !mounted) return;
    await _player.open(Media(file.path));
  }

  void _onTick() {
    if (_timeUp || !_player.state.playing) return;
    _unsaved++;
    if (_unsaved >= 10) _flush();
    final left = KidsMode.instance.today.remainingSeconds(_s.limitMinutes);
    if (left != null && left - _unsaved <= 0) _stopForToday();
  }

  void _flush() {
    if (_unsaved == 0) return;
    KidsMode.instance.addWatched(_unsaved);
    _unsaved = 0;
  }

  /// Fades the sound out over ~3 s, then pauses and shows "time's up".
  Future<void> _stopForToday() async {
    _timeUp = true;
    _flush();
    for (var v = 100.0; v > 0; v -= 10) {
      await _player.setVolume(v);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    await _player.pause();
    await _player.setVolume(100);
    if (mounted) setState(() {});
  }

  Future<void> _addTime(String lang) async {
    if (!await askKidsPin(context, lang)) return;
    await KidsMode.instance.addBonus();
    if (!mounted) return;
    setState(() => _timeUp = false);
    if (_player.state.playlist.medias.isEmpty) {
      await _open();
    } else {
      await _player.play();
    }
  }

  Future<void> _setFull(bool on) async {
    setState(() => _full = on);
    await SystemChrome.setPreferredOrientations(on
        ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
        : [DeviceOrientation.portraitUp]);
    await SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    _tick?.cancel();
    _flush();
    _volSub?.cancel();
    disposePlayerSafely(_player);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    if (_timeUp) return _TimeUpView(lang: lang, onMore: () => _addTime(lang));

    Widget round(IconData icon, VoidCallback onTap, {double size = 34}) => Material(
          color: Colors.white24,
          shape: const CircleBorder(),
          child: IconButton(iconSize: size, color: Colors.white, icon: Icon(icon), onPressed: onTap),
        );

    return PopScope(
      canPop: !_full,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _full) _setFull(false);
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _controls = !_controls),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Video(controller: _controller, controls: null, fill: Colors.black),
              if (_controls) ...[
                if (!_full)
                  Positioned(
                    top: MediaQuery.paddingOf(context).top + 8,
                    left: 8,
                    child: round(Icons.arrow_back_rounded, () => Navigator.maybePop(context), size: 28),
                  ),
                Center(
                  child: StreamBuilder<bool>(
                    stream: _player.stream.playing,
                    builder: (_, s) {
                      final playing = s.data ?? false;
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          round(Icons.replay_10_rounded,
                              () => _player.seek(_player.state.position - const Duration(seconds: 10))),
                          const SizedBox(width: 24),
                          round(playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              () => playing ? _player.pause() : _player.play(),
                              size: 56),
                          const SizedBox(width: 24),
                          round(Icons.forward_10_rounded,
                              () => _player.seek(_player.state.position + const Duration(seconds: 10))),
                        ],
                      );
                    },
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: MediaQuery.paddingOf(context).bottom + 12,
                  child: Row(
                    children: [
                      const Icon(Icons.volume_up_rounded, color: Colors.white),
                      Expanded(
                        child: Slider(
                          value: _volume,
                          // The slider itself stops at the parent's cap.
                          max: _s.volumeCapOn ? _s.volumeCap : 1,
                          activeColor: kKidsYellow,
                          onChanged: _setVolume,
                        ),
                      ),
                      round(_full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                          () => _setFull(!_full), size: 28),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// "Time's up for today! See you tomorrow" — more time only with the PIN.
class _TimeUpView extends StatelessWidget {
  const _TimeUpView({required this.lang, required this.onMore});

  final String lang;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    String t(String k) => KidsStrings.t(lang, k);
    return Scaffold(
      backgroundColor: kKidsCream,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.nightlight_round, color: kKidsPurple, size: 96),
                const SizedBox(height: 18),
                Text(t('kd_timeup_title'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontFamily: 'Poppins', fontSize: 28, fontWeight: FontWeight.w800, color: kKidsPurple)),
                const SizedBox(height: 8),
                Text(t('kd_timeup_sub'),
                    style: const TextStyle(fontFamily: 'Poppins', fontSize: 20, color: Colors.black87)),
                const SizedBox(height: 36),
                OutlinedButton.icon(
                  onPressed: onMore,
                  icon: const Icon(Icons.lock_rounded),
                  label: Text(t('kd_timeup_more').replaceAll('{n}', '$kKidsBonusMinutes')),
                ),
                TextButton(
                  onPressed: () => exitKidsMode(context, lang),
                  child: Text(t('kd_timeup_exit')),
                ),
                TextButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: const Icon(Icons.arrow_back_rounded, color: kKidsPurple),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

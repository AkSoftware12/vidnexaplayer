import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';
import 'package:volume_controller/volume_controller.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../VideoPLayer/4kPlayer/4k_player.dart';
import 'kids_clock.dart';
import 'kids_home_page.dart';
import 'kids_mode.dart';
import 'kids_pin.dart';
import 'kids_strings.dart';

/// Plays [videos] from [index] in the app's own player, limited for a
/// child (see FullScreenVideoPlayerFixed.kidsMode). If today's time is
/// already used up, the "time's up" screen comes instead.
Future<void> playForKids(BuildContext context, List<AssetEntity> videos, int index) {
  final s = KidsMode.instance.settings.value;
  final page = KidsMode.instance.today.timeUp(s.limitMinutes)
      ? const KidsTimeUpPage()
      : FullScreenVideoPlayerFixed(videos: videos, initialIndex: index, kidsMode: true);
  return Navigator.push(
    context,
    MaterialPageRoute(settings: const RouteSettings(name: 'KidsPlayerScreen'), builder: (_) => page),
  );
}

/// Runs inside the player while Kids Mode is on: counts watching time,
/// keeps the volume under the parent's cap (keys and swipes too), and when
/// the day's time runs out fades the sound, pauses and calls [onTimeUp].
class KidsWatchClock {
  KidsWatchClock(this.player, {required this.onTimeUp}) {
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    // Bring the volume under the cap now; the player itself keeps it there
    // (VolumeController allows only ONE listener, and the player owns it).
    VolumeController.instance.getVolume().then(_capVolume).catchError((_) {});
  }

  final Player player;
  final VoidCallback onTimeUp;
  Timer? _tick;
  int _unsaved = 0;
  bool _done = false;

  KidsSettings get _s => KidsMode.instance.settings.value;

  /// The highest volume allowed (0..100), or null with no cap.
  static double? get capPercent {
    final s = KidsMode.instance.settings.value;
    return s.volumeCapOn ? s.volumeCap * 100 : null;
  }

  void _capVolume(double v) {
    final c = capVolume(v, capOn: _s.volumeCapOn, cap: _s.volumeCap);
    if (c < v - 0.01) VolumeController.instance.setVolume(c);
  }

  void _onTick() {
    if (_done || !player.state.playing) return;
    _unsaved++;
    if (_unsaved >= 10) _flush();
    final left = KidsMode.instance.today.remainingSeconds(_s.limitMinutes);
    if (left != null && left - _unsaved <= 0) _stop();
  }

  void _flush() {
    if (_unsaved == 0) return;
    KidsMode.instance.addWatched(_unsaved);
    _unsaved = 0;
  }

  /// Fades the sound out over ~3 s, then pauses.
  Future<void> _stop() async {
    _done = true;
    _flush();
    final v0 = player.state.volume;
    for (var i = 9; i >= 0; i--) {
      await player.setVolume(v0 * i / 10);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    await player.pause();
    await player.setVolume(v0);
    onTimeUp();
  }

  void dispose() {
    _tick?.cancel();
    _flush();
  }
}

/// "Time's up for today! See you tomorrow" — more time only with the PIN.
class KidsTimeUpPage extends StatelessWidget {
  const KidsTimeUpPage({super.key});

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => KidsStrings.t(lang, k);
    return Scaffold(
      backgroundColor: kKidsBg,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.nightlight_round, color: kKidsBlue, size: 96),
                const SizedBox(height: 18),
                Text(t('kd_timeup_title'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontFamily: 'Poppins', fontSize: 28, fontWeight: FontWeight.w800, color: kKidsBlue)),
                const SizedBox(height: 8),
                Text(t('kd_timeup_sub'),
                    style: const TextStyle(fontFamily: 'Poppins', fontSize: 20, color: Colors.black87)),
                const SizedBox(height: 36),
                OutlinedButton.icon(
                  onPressed: () async {
                    if (!await askKidsPin(context, lang)) return;
                    await KidsMode.instance.addBonus();
                    if (context.mounted) Navigator.maybePop(context);
                  },
                  icon: const Icon(Icons.lock_rounded),
                  label: Text(t('kd_timeup_more').replaceAll('{n}', '$kKidsBonusMinutes')),
                ),
                TextButton(
                  onPressed: () => exitKidsMode(context, lang),
                  child: Text(t('kd_timeup_exit')),
                ),
                TextButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: const Icon(Icons.arrow_back_rounded, color: kKidsBlue),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

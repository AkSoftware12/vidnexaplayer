import 'dart:async';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';

import 'package:videoplayer/ads/ads_manager.dart';
import 'package:videoplayer/app_globals.dart';
import 'package:videoplayer/features/bt_delay/bt_delay.dart';
import 'package:videoplayer/features/bt_delay/bt_delay_ui.dart';
import 'package:videoplayer/NotifyListeners/LanguageProvider/language_provider.dart';
import 'package:videoplayer/NotifyListeners/LanguageProvider/video_strings.dart';

/// How the player moves on when a video ends.
enum VideoPlayMode {
  /// Next video in the list; stop after the last one (the old behaviour).
  inOrder,

  /// Same video again, forever (mpv `loop-file`).
  repeatOne,

  /// Whole list, back to the first after the last.
  repeatAll,

  /// A random other video from the list.
  shuffle,
}

/// The 4K player's extra controls: sleep timer, play mode, A-B repeat, mute,
/// audio / subtitle sync, mirror and decoder.
///
/// Kept out of the player screen (already ~4,000 lines). Most of these are
/// plain mpv properties on the player's native backend; anything that has to
/// survive a new file (mute, audio delay, decoder, loop) is an mpv option and
/// persists on its own, while per-file state (A-B points, subtitle delay) is
/// reset in [onNewMedia].
class VideoExtras extends ChangeNotifier {
  VideoExtras(this.player) {
    _posSub = player.stream.position.listen(_onPosition);
    _watchEarphones();
  }

  final Player player;
  StreamSubscription<Duration>? _posSub;

  NativePlayer? get _native {
    final p = player.platform;
    return p is NativePlayer ? p : null;
  }

  Future<void> _set(String property, String value) async {
    try {
      await _native?.setProperty(property, value);
    } catch (e) {
      debugPrint('mpv $property=$value failed: $e');
    }
  }

  // ---------------- Sleep timer ----------------

  Timer? _sleepTimer;
  Timer? _sleepTicker;
  DateTime? _sleepAt;

  /// Pause when the current video reaches its end.
  bool sleepAtEnd = false;

  /// Time left on the sleep timer, or null when it is off / end-of-video.
  Duration? get sleepLeft {
    final at = _sleepAt;
    if (at == null) return null;
    final left = at.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  bool get sleepActive => _sleepAt != null || sleepAtEnd;

  void setSleepTimer(Duration d) {
    cancelSleep(notify: false);
    _sleepAt = DateTime.now().add(d);
    _sleepTimer = Timer(d, () {
      _pause();
      cancelSleep();
    });
    // Ticks so the label's minutes count down while a sheet shows it.
    _sleepTicker = Timer.periodic(const Duration(seconds: 30), (_) => notifyListeners());
    notifyListeners();
  }

  void setSleepAtEnd() {
    cancelSleep(notify: false);
    sleepAtEnd = true;
    notifyListeners();
  }

  void cancelSleep({bool notify = true}) {
    _sleepTimer?.cancel();
    _sleepTicker?.cancel();
    _sleepTimer = null;
    _sleepTicker = null;
    _sleepAt = null;
    sleepAtEnd = false;
    if (notify) notifyListeners();
  }

  void _onPosition(Duration pos) {
    if (!sleepAtEnd) return;
    final dur = player.state.duration;
    // Just before the end, so it also works with Repeat one (where the file
    // loops and "completed" never fires).
    if (dur > Duration.zero && pos >= dur - const Duration(milliseconds: 600)) {
      _pause();
      cancelSleep();
    }
  }

  void _pause() {
    try {
      player.pause();
    } catch (_) {}
  }

  // ---------------- Play mode ----------------

  VideoPlayMode mode = VideoPlayMode.inOrder;
  final math.Random _random = math.Random();

  Future<void> setMode(VideoPlayMode m) async {
    mode = m;
    await _set('loop-file', m == VideoPlayMode.repeatOne ? 'inf' : 'no');
    notifyListeners();
  }

  /// Index to play once video [current] of [count] has ended, or null to
  /// stop.
  int? nextAfterEnd(int current, int count) {
    if (count <= 0) return null;
    switch (mode) {
      case VideoPlayMode.inOrder:
        return current < count - 1 ? current + 1 : null;
      case VideoPlayMode.repeatOne:
        return current;
      case VideoPlayMode.repeatAll:
        return (current + 1) % count;
      case VideoPlayMode.shuffle:
        return randomOther(current, count);
    }
  }

  int randomOther(int current, int count) {
    if (count <= 1) return current;
    var i = _random.nextInt(count - 1);
    if (i >= current) i++;
    return i;
  }

  // ---------------- A-B repeat ----------------

  Duration? pointA;
  Duration? pointB;

  bool get abActive => pointA != null && pointB != null;

  /// First tap marks A, second marks B and starts looping, third clears.
  /// Returns the strings-key of the message to show.
  Future<String> tapAb() async {
    final pos = player.state.position;
    if (pointA == null) {
      pointA = pos;
      notifyListeners();
      return 'x_ab_a_set';
    }
    if (pointB == null) {
      if (pos <= pointA! + const Duration(milliseconds: 500)) {
        return 'x_ab_too_short';
      }
      pointB = pos;
      await _set('ab-loop-a', _secs(pointA!));
      await _set('ab-loop-b', _secs(pointB!));
      // Start the loop from A right away rather than at the next pass.
      try {
        await player.seek(pointA!);
      } catch (_) {}
      notifyListeners();
      return 'x_ab_on';
    }
    await clearAb();
    return 'x_ab_off';
  }

  Future<void> clearAb({bool notify = true}) async {
    pointA = null;
    pointB = null;
    await _set('ab-loop-a', 'no');
    await _set('ab-loop-b', 'no');
    if (notify) notifyListeners();
  }

  static String _secs(Duration d) => (d.inMilliseconds / 1000).toStringAsFixed(3);

  // ---------------- Mute ----------------

  bool muted = false;

  Future<void> toggleMute() async {
    muted = !muted;
    await _set('mute', muted ? 'yes' : 'no');
    notifyListeners();
  }

  // ---------------- Sync ----------------

  /// Milliseconds; positive plays the sound / shows the subtitle later.
  int audioDelayMs = 0;
  int subDelayMs = 0;

  static const int maxDelayMs = 5000;

  /// The user's own change: also remembered for the connected earphone.
  Future<void> setAudioDelay(int ms) async {
    await _applyAudioDelay(ms);
    final bt = BtDelayService.instance;
    unawaited(bt.remember(bt.route.value, audioDelayMs));
  }

  Future<void> _applyAudioDelay(int ms) async {
    audioDelayMs = ms.clamp(-maxDelayMs, maxDelayMs);
    await _set('audio-delay', (audioDelayMs / 1000).toStringAsFixed(3));
    notifyListeners();
  }

  // ---------------- Earphone delay ----------------

  /// Applies the remembered Audio sync of whatever is connected — now, and
  /// whenever an earphone connects or goes away (then the speaker's value,
  /// 0 unless set).
  void _watchEarphones() {
    final bt = BtDelayService.instance;
    bt.route.addListener(_onRoute);
    bt.load().then((_) => _onRoute());
  }

  void _onRoute() {
    final bt = BtDelayService.instance;
    if (!bt.enabled.value) return;
    final route = bt.route.value;
    final ms = delayFor(route, bt.devices.value);
    if (ms == audioDelayMs) return;
    unawaited(_applyAudioDelay(ms));
    final known = bt.devices.value[route.key];
    if (route.isSpeaker || known == null) return;
    // "Audio sync −180 ms applied for Galaxy Buds2" · Change, for 3 s.
    final ctx = globalContext;
    final messenger = ctx == null ? null : ScaffoldMessenger.maybeOf(ctx);
    if (ctx == null || messenger == null) return;
    final lang = Provider.of<LocaleProvider>(ctx, listen: false).locale.languageCode;
    messenger.showSnackBar(SnackBar(
      duration: const Duration(seconds: 3),
      content: Text(BtStrings.t(lang, 'bt_applied').replaceAll('{name}', known.name).replaceAll('{ms}', formatDelay(ms))),
      action: SnackBarAction(
        label: BtStrings.t(lang, 'bt_change'),
        onPressed: () {
          final c = globalContext;
          if (c != null) showAudioSyncSheet(c, this, (k) => VideoStrings.t(lang, k));
        },
      ),
    ));
  }

  Future<void> setSubDelay(int ms) async {
    subDelayMs = ms.clamp(-maxDelayMs, maxDelayMs);
    await _set('sub-delay', (subDelayMs / 1000).toStringAsFixed(3));
    notifyListeners();
  }

  // ---------------- Mirror ----------------

  bool mirrored = false;

  void toggleMirror() {
    mirrored = !mirrored;
    notifyListeners();
  }

  // ---------------- Decoder ----------------

  /// Hardware decoding (`hwdec=auto-safe`, media_kit's default on a real
  /// device) or software (`hwdec=no`) for files the hardware decoder garbles
  /// or refuses.
  bool hardwareDecoding = true;

  Future<void> setHardwareDecoding(bool on) async {
    hardwareDecoding = on;
    await _set('hwdec', on ? 'auto-safe' : 'no');
    notifyListeners();
  }

  // ---------------- Tracks ----------------

  /// Real tracks only — mpv also lists the "auto" and "no" pseudo-tracks.
  List<AudioTrack> get audioTracks => player.state.tracks.audio
      .where((t) => t.id != 'auto' && t.id != 'no')
      .toList();

  List<SubtitleTrack> get subtitleTracks => player.state.tracks.subtitle
      .where((t) => t.id != 'auto' && t.id != 'no')
      .toList();

  Future<void> selectAudio(AudioTrack t) async {
    try {
      await player.setAudioTrack(t);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> selectSubtitle(SubtitleTrack t) async {
    try {
      await player.setSubtitleTrack(t);
    } catch (_) {}
    notifyListeners();
  }

  static const Set<String> subtitleExtensions = {'srt', 'ass', 'ssa', 'vtt', 'sub'};

  /// Path of the subtitle file loaded last through the picker (Learning
  /// Mode reads every line from it).
  String? lastSubtitleFile;

  /// Lets the user pick a subtitle file and loads it. Returns the
  /// strings-key of the result message, or null when the picker was closed.
  Future<String?> loadSubtitleFile() async {
    AdsManager.skipNextAppOpen();
    // FileType.any: Android has no MIME type for .ass/.ssa, so a custom
    // extension filter can reject or hide them.
    final result = await FilePicker.pickFiles(type: FileType.any);
    final path = result?.files.single.path;
    if (path == null) return null;
    final ext = path.split('.').last.toLowerCase();
    if (!subtitleExtensions.contains(ext)) return 'x_sub_bad_file';
    final name = path.split(RegExp(r'[\\/]')).last;
    await selectSubtitle(SubtitleTrack.uri(Uri.file(path).toString(), title: name));
    lastSubtitleFile = path;
    return 'x_sub_loaded';
  }

  /// Per-file state that must not carry over to the next video.
  Future<void> onNewMedia() async {
    await clearAb(notify: false);
    if (subDelayMs != 0) await setSubDelay(0);
    notifyListeners();
  }

  @override
  void dispose() {
    BtDelayService.instance.route.removeListener(_onRoute);
    _posSub?.cancel();
    _sleepTimer?.cancel();
    _sleepTicker?.cancel();
    super.dispose();
  }
}

// ===========================================================================
// Sheets
// ===========================================================================

typedef VideoT = String Function(String key);

const Color _accent = Color(0xFF8B5CF6);

/// Dark sheet matching the player's own controls sheets.
Future<T?> _showVideoSheet<T>(
  BuildContext context, {
  required IconData icon,
  required String title,
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final h = MediaQuery.of(ctx).size.height;
      return SafeArea(
        child: Container(
          constraints: BoxConstraints(maxHeight: h * 0.85, maxWidth: 560),
          margin: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                height: 5,
                width: 45,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(50),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
                child: Row(
                  children: [
                    Icon(icon, color: _accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close, color: Colors.white70),
                    ),
                  ],
                ),
              ),
              Divider(color: Colors.white.withValues(alpha: 0.12), height: 1),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: builder(ctx),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Widget _option(
  String label, {
  String? subtitle,
  required bool selected,
  required VoidCallback onTap,
  IconData? icon,
}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: selected
          ? _accent.withValues(alpha: 0.16)
          : Colors.white.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, color: selected ? _accent : Colors.white70, size: 20),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        color: selected ? _accent : Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: const TextStyle(color: Colors.white54, fontSize: 11.5),
                      ),
                  ],
                ),
              ),
              if (selected) const Icon(Icons.check_circle, color: _accent, size: 20),
            ],
          ),
        ),
      ),
    ),
  );
}

String formatSleepLeft(Duration d) {
  final m = d.inMinutes;
  if (m >= 60) return '${m ~/ 60}h ${m % 60}m';
  if (m >= 1) return '${m}m';
  return '${d.inSeconds}s';
}

Future<void> showSleepTimerSheet(
  BuildContext context,
  VideoExtras x,
  VideoT t, {
  required ValueChanged<String> toast,
}) {
  const presets = [15, 30, 45, 60, 90, 120];
  return _showVideoSheet(
    context,
    icon: Icons.bedtime_rounded,
    title: t('x_sleep'),
    builder: (ctx) => ListenableBuilder(
      listenable: x,
      builder: (ctx, _) {
        void done(String msg) {
          Navigator.pop(ctx);
          toast(msg);
        }

        return Column(
          children: [
            for (final m in presets)
              _option(
                m >= 60 && m % 60 == 0 ? '${m ~/ 60} h' : '$m ${t('x_min')}',
                icon: Icons.timer_outlined,
                selected: false,
                onTap: () {
                  x.setSleepTimer(Duration(minutes: m));
                  done(t('x_sleep_set')
                      .replaceAll('{t}', formatSleepLeft(Duration(minutes: m))));
                },
              ),
            _option(
              t('x_sleep_end'),
              icon: Icons.stop_circle_outlined,
              selected: x.sleepAtEnd,
              onTap: () {
                x.setSleepAtEnd();
                done(t('x_sleep_end_set'));
              },
            ),
            if (x.sleepActive)
              _option(
                t('x_sleep_off'),
                subtitle: x.sleepLeft == null
                    ? null
                    : t('x_sleep_set').replaceAll('{t}', formatSleepLeft(x.sleepLeft!)),
                icon: Icons.timer_off_outlined,
                selected: false,
                onTap: () {
                  x.cancelSleep();
                  Navigator.pop(ctx);
                },
              ),
          ],
        );
      },
    ),
  );
}

String playModeLabel(VideoPlayMode m, VideoT t) => switch (m) {
      VideoPlayMode.inOrder => t('x_mode_order'),
      VideoPlayMode.repeatOne => t('x_mode_one'),
      VideoPlayMode.repeatAll => t('x_mode_all'),
      VideoPlayMode.shuffle => t('x_mode_shuffle'),
    };

IconData playModeIcon(VideoPlayMode m) => switch (m) {
      VideoPlayMode.inOrder => Icons.low_priority_rounded,
      VideoPlayMode.repeatOne => Icons.repeat_one_rounded,
      VideoPlayMode.repeatAll => Icons.repeat_rounded,
      VideoPlayMode.shuffle => Icons.shuffle_rounded,
    };

Future<void> showPlayModeSheet(
  BuildContext context,
  VideoExtras x,
  VideoT t, {
  required bool hasList,
}) {
  return _showVideoSheet(
    context,
    icon: Icons.repeat_rounded,
    title: t('x_play_mode'),
    builder: (ctx) => ListenableBuilder(
      listenable: x,
      builder: (ctx, _) => Column(
        children: [
          for (final m in VideoPlayMode.values)
            // A single link has no list to walk through or shuffle.
            if (hasList || m == VideoPlayMode.inOrder || m == VideoPlayMode.repeatOne)
              _option(
                playModeLabel(m, t),
                icon: playModeIcon(m),
                selected: x.mode == m,
                onTap: () async {
                  await x.setMode(m);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
        ],
      ),
    ),
  );
}

/// −/+ buttons and a slider for a delay in milliseconds.
Widget _delayEditor({
  required int valueMs,
  required ValueChanged<int> onChanged,
  required String hint,
  required String resetLabel,
}) {
  final secs = valueMs / 1000;
  final label = '${secs > 0 ? '+' : ''}${secs.toStringAsFixed(2)} s';

  Widget step(String text, int delta) => Expanded(
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
            padding: const EdgeInsets.symmetric(vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: () => onChanged(valueMs + delta),
          child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
      );

  return Column(
    children: [
      Text(
        label,
        style: const TextStyle(
          color: _accent,
          fontSize: 34,
          fontWeight: FontWeight.w900,
        ),
      ),
      Slider(
        value: valueMs.toDouble(),
        min: -VideoExtras.maxDelayMs.toDouble(),
        max: VideoExtras.maxDelayMs.toDouble(),
        divisions: VideoExtras.maxDelayMs * 2 ~/ 50,
        activeColor: _accent,
        inactiveColor: Colors.white24,
        onChanged: (v) => onChanged(v.round()),
      ),
      Row(
        children: [
          step('−0.5s', -500),
          const SizedBox(width: 6),
          step('−0.1s', -100),
          const SizedBox(width: 6),
          step('+0.1s', 100),
          const SizedBox(width: 6),
          step('+0.5s', 500),
        ],
      ),
      const SizedBox(height: 12),
      Text(hint, style: const TextStyle(color: Colors.white54, fontSize: 11.5)),
      const SizedBox(height: 4),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          onPressed: valueMs == 0 ? null : () => onChanged(0),
          child: Text(resetLabel, style: const TextStyle(color: _accent)),
        ),
      ),
    ],
  );
}

Future<void> showAudioSyncSheet(BuildContext context, VideoExtras x, VideoT t) {
  return _showVideoSheet(
    context,
    icon: Icons.multitrack_audio_rounded,
    title: t('x_audio_sync'),
    builder: (ctx) => ListenableBuilder(
      listenable: x,
      builder: (ctx, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _delayEditor(
            valueMs: x.audioDelayMs,
            onChanged: x.setAudioDelay,
            hint: t('x_sync_hint_audio'),
            resetLabel: t('common_reset'),
          ),
          // Remembered earphones (per-device Audio sync).
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: RememberedEarphones(
              lang: Provider.of<LocaleProvider>(ctx, listen: false).locale.languageCode,
              onResetCurrent: () => x._applyAudioDelay(0),
            ),
          ),
        ],
      ),
    ),
  );
}

Future<void> showSubtitleSyncSheet(BuildContext context, VideoExtras x, VideoT t) {
  return _showVideoSheet(
    context,
    icon: Icons.subtitles_outlined,
    title: t('x_sub_sync'),
    builder: (ctx) => ListenableBuilder(
      listenable: x,
      builder: (ctx, _) => _delayEditor(
        valueMs: x.subDelayMs,
        onChanged: x.setSubDelay,
        hint: t('x_sync_hint_sub'),
        resetLabel: t('common_reset'),
      ),
    ),
  );
}

String _trackName(String? title, String? language, int index, VideoT t) {
  final parts = [
    if (title != null && title.trim().isNotEmpty) title.trim(),
    if (language != null && language.trim().isNotEmpty) language.trim().toUpperCase(),
  ];
  return parts.isEmpty ? t('x_track_n').replaceAll('{n}', '${index + 1}') : parts.join(' · ');
}

Future<void> showAudioTrackSheet(BuildContext context, VideoExtras x, VideoT t) {
  return _showVideoSheet(
    context,
    icon: Icons.audiotrack_rounded,
    title: t('x_audio_track'),
    builder: (ctx) => StreamBuilder<Track>(
      stream: x.player.stream.track,
      builder: (ctx, _) {
        final tracks = x.audioTracks;
        final current = x.player.state.track.audio.id;
        if (tracks.length <= 1) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              t('x_only_one_track'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
          );
        }
        return Column(
          children: [
            for (var i = 0; i < tracks.length; i++)
              _option(
                _trackName(tracks[i].title, tracks[i].language, i, t),
                subtitle: tracks[i].codec,
                icon: Icons.audiotrack_rounded,
                selected: tracks[i].id == current,
                onTap: () => x.selectAudio(tracks[i]),
              ),
          ],
        );
      },
    ),
  );
}

Future<void> showSubtitlesSheet(
  BuildContext context,
  VideoExtras x,
  VideoT t, {
  required ValueChanged<String> toast,
}) {
  return _showVideoSheet(
    context,
    icon: Icons.closed_caption_rounded,
    title: t('x_subtitles'),
    builder: (ctx) => StreamBuilder<Track>(
      stream: x.player.stream.track,
      builder: (ctx, _) {
        final tracks = x.subtitleTracks;
        final current = x.player.state.track.subtitle.id;
        final off = current == 'no' || current == 'auto' && tracks.isEmpty;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _option(
              t('x_sub_load'),
              subtitle: t('x_sub_load_hint'),
              icon: Icons.file_open_rounded,
              selected: false,
              onTap: () async {
                final msg = await x.loadSubtitleFile();
                if (msg != null) toast(t(msg));
              },
            ),
            const SizedBox(height: 6),
            _option(
              t('x_sub_off'),
              icon: Icons.subtitles_off_outlined,
              selected: off,
              onTap: () => x.selectSubtitle(SubtitleTrack.no()),
            ),
            if (tracks.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: Text(
                  t('x_sub_none'),
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 8),
                child: Text(
                  t('x_sub_in_video'),
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              for (var i = 0; i < tracks.length; i++)
                _option(
                  _trackName(tracks[i].title, tracks[i].language, i, t),
                  icon: Icons.subtitles_outlined,
                  selected: tracks[i].id == current,
                  onTap: () => x.selectSubtitle(tracks[i]),
                ),
            ],
            const SizedBox(height: 4),
            _option(
              t('x_sub_sync'),
              icon: Icons.av_timer_rounded,
              selected: false,
              onTap: () {
                Navigator.pop(ctx);
                showSubtitleSyncSheet(context, x, t);
              },
            ),
          ],
        );
      },
    ),
  );
}

Future<void> showDecoderSheet(BuildContext context, VideoExtras x, VideoT t) {
  return _showVideoSheet(
    context,
    icon: Icons.memory_rounded,
    title: t('x_decoder'),
    builder: (ctx) => ListenableBuilder(
      listenable: x,
      builder: (ctx, _) => Column(
        children: [
          _option(
            t('x_hw_title'),
            subtitle: t('x_hw_sub'),
            icon: Icons.bolt_rounded,
            selected: x.hardwareDecoding,
            onTap: () async {
              await x.setHardwareDecoding(true);
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
          _option(
            t('x_sw_title'),
            subtitle: t('x_sw_sub'),
            icon: Icons.developer_board_rounded,
            selected: !x.hardwareDecoding,
            onTap: () async {
              await x.setHardwareDecoding(false);
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
        ],
      ),
    ),
  );
}

Future<void> showBrightnessSheet(
  BuildContext context,
  VideoT t, {
  required double initial,
  required ValueChanged<double> onChanged,
}) {
  var value = initial.clamp(0.0, 1.0);
  return _showVideoSheet(
    context,
    icon: Icons.brightness_6_rounded,
    title: t('x_brightness'),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => Column(
        children: [
          Text(
            '${(value * 100).round()}%',
            style: const TextStyle(
              color: _accent,
              fontSize: 34,
              fontWeight: FontWeight.w900,
            ),
          ),
          Row(
            children: [
              const Icon(Icons.brightness_low_rounded, color: Colors.white54),
              Expanded(
                child: Slider(
                  value: value,
                  activeColor: _accent,
                  inactiveColor: Colors.white24,
                  onChanged: (v) {
                    setLocal(() => value = v);
                    onChanged(v);
                  },
                ),
              ),
              const Icon(Icons.brightness_high_rounded, color: Colors.white54),
            ],
          ),
        ],
      ),
    ),
  );
}

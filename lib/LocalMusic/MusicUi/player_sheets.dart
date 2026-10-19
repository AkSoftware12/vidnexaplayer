import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../NotifyListeners/LanguageProvider/music_strings.dart';
import '../../ads/ads_manager.dart';
import '../AUDIOCONTROLLER/global_audio_controller.dart';
import 'music_ui.dart';
import 'player_themes.dart';

/// Sleep timer, speed and volume sheets for the full player, drawn in the
/// player's current theme ([palette]) instead of the old dark dialogs.

// ---------------------------------------------------------------------------
// Share
// ---------------------------------------------------------------------------

/// Shares the song's audio file. A library song's [MediaItem.id] is its
/// MediaStore id, not a path — the old code handed that number to
/// `XFile`, so sharing failed or sent the wrong thing. The real path comes
/// from the matching [SongModel] in the queue. Songs opened from another app
/// ("Open with") have no file of ours, so only their title is shared.
Future<void> shareMediaItem(MediaItem item) async {
  final audio = GlobalAudioController();
  final text = [item.title, if ((item.artist ?? '').isNotEmpty) item.artist].join('\n');

  String? path;
  for (final s in audio.currentSongs.value) {
    if (s.id.toString() == item.id) {
      path = s.data;
      break;
    }
  }

  AdsManager.skipNextAppOpen();
  try {
    if (path != null && path.isNotEmpty) {
      await SharePlus.instance.share(
        ShareParams(files: [XFile(path)], text: text, subject: item.title),
      );
      return;
    }
  } catch (_) {
    // Fall through to sharing the title.
  }
  await SharePlus.instance.share(ShareParams(text: text, subject: item.title));
}

// ---------------------------------------------------------------------------
// Shared frame
// ---------------------------------------------------------------------------

Future<void> _showThemedSheet(
  BuildContext context,
  MusicPalette palette,
  WidgetBuilder builder,
) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => MusicPaletteScope(palette: palette, child: Builder(builder: builder)),
  );
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final IconData icon;
  final String title;
  final Widget subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = MusicPalette.of(context);
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: p.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: p.border,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    gradient: p.play,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          color: p.ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      subtitle,
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            child,
          ],
        ),
      ),
    );
  }
}

TextStyle _sub(MusicPalette p, {Color? color}) => TextStyle(
      fontFamily: 'Poppins',
      color: color ?? p.muted,
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
    );

/// Pill used for presets; filled with the theme gradient when [selected].
class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MusicPalette.of(context);
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          gradient: selected ? p.play : null,
          color: selected ? null : p.softTint,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? Colors.transparent : p.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Poppins',
            color: selected ? Colors.white : p.ink,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

Widget _grid(List<Widget> children, {int columns = 4}) {
  final rows = <Widget>[];
  for (var i = 0; i < children.length; i += columns) {
    final slice = children.sublist(i, (i + columns).clamp(0, children.length));
    rows.add(Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          for (var j = 0; j < columns; j++) ...[
            if (j > 0) const SizedBox(width: 10),
            Expanded(child: j < slice.length ? slice[j] : const SizedBox()),
          ],
        ],
      ),
    ));
  }
  return Column(children: rows);
}

SliderThemeData _sliderTheme(BuildContext context, MusicPalette p) =>
    SliderTheme.of(context).copyWith(
      trackHeight: 8,
      trackShape: GradientSliderTrack(gradient: p.seekGradient, inactive: p.track),
      thumbColor: Colors.white,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 11, elevation: 4),
      overlayColor: p.accent.withValues(alpha: 0.14),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 22),
    );

// ---------------------------------------------------------------------------
// Sleep timer
// ---------------------------------------------------------------------------

String formatSleepRemaining(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds % 60;
  if (m >= 60) return '${m ~/ 60}h ${m % 60}m';
  return '${m}m ${s.toString().padLeft(2, '0')}s';
}

Future<void> showSleepTimerSheet(BuildContext context, MusicPalette palette) {
  final lang = context.read<LocaleProvider>().locale.languageCode;
  final audio = GlobalAudioController();
  const presets = [5, 10, 15, 30, 45, 60, 90, 120];

  return _showThemedSheet(context, palette, (ctx) {
    final p = MusicPalette.of(ctx);

    Future<void> set(Duration d) async {
      await audio.setSleepTimer(d);
      if (ctx.mounted) Navigator.pop(ctx);
    }

    return ValueListenableBuilder<Duration?>(
      valueListenable: audio.sleepRemaining,
      builder: (ctx, remaining, _) {
        final active = remaining != null && remaining > Duration.zero;
        return _SheetFrame(
          icon: Icons.bedtime_rounded,
          title: MusicStrings.t(lang, 'music_sleep_timer'),
          subtitle: Text(
            active
                ? MusicStrings.t(lang, 'music_timer_sub_active')
                    .replaceAll('{t}', formatSleepRemaining(remaining))
                : MusicStrings.t(lang, 'music_timer_sub_idle'),
            style: _sub(p, color: active ? p.accent : null),
          ),
          child: Column(
            children: [
              _grid([
                for (final m in presets)
                  _Chip(
                    label: m >= 60 && m % 60 == 0
                        ? '${m ~/ 60} h'
                        : '$m ${MusicStrings.t(lang, 'music_min_short')}',
                    selected: false,
                    onTap: () => set(Duration(minutes: m)),
                  ),
              ]),
              // Stops when the playing song ends.
              _wideButton(
                p,
                icon: Icons.music_off_rounded,
                label: MusicStrings.t(lang, 'music_end_of_song'),
                onTap: () {
                  final dur = audio.player.duration;
                  if (dur == null) return;
                  final left = dur - audio.player.position;
                  set(left > const Duration(seconds: 1) ? left : const Duration(seconds: 1));
                },
              ),
              if (active) ...[
                const SizedBox(height: 10),
                _wideButton(
                  p,
                  icon: Icons.timer_off_rounded,
                  label: MusicStrings.t(lang, 'music_turn_off'),
                  danger: true,
                  onTap: () async {
                    await audio.cancelSleepTimer();
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  });
}

Widget _wideButton(
  MusicPalette p, {
  required IconData icon,
  required String label,
  required VoidCallback onTap,
  bool danger = false,
}) {
  final fg = danger ? const Color(0xFFEF4444) : p.ink;
  return Material(
    color: danger ? const Color(0xFFEF4444).withValues(alpha: 0.10) : p.softTint,
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Poppins',
                color: fg,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Speed
// ---------------------------------------------------------------------------

String speedLabel(double speed) {
  var t = speed.toStringAsFixed(2);
  if (t.endsWith('0')) t = t.substring(0, t.length - 1);
  return '$t×';
}

Future<void> showSpeedSheet(BuildContext context, MusicPalette palette) {
  final lang = context.read<LocaleProvider>().locale.languageCode;
  final player = GlobalAudioController().player;
  const presets = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  return _showThemedSheet(context, palette, (ctx) {
    final p = MusicPalette.of(ctx);
    return StreamBuilder<double>(
      stream: player.speedStream,
      builder: (ctx, s) {
        final speed = s.data ?? player.speed;
        return _SheetFrame(
          icon: Icons.speed_rounded,
          title: MusicStrings.t(lang, 'music_playback_speed'),
          subtitle: Text(
            speed == 1.0
                ? MusicStrings.t(lang, 'music_normal')
                : MusicStrings.t(lang, 'music_speed_sub'),
            style: _sub(p),
          ),
          child: Column(
            children: [
              Text(
                speedLabel(speed),
                style: TextStyle(
                  fontFamily: 'Poppins',
                  color: p.accent,
                  fontSize: 40,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Row(
                children: [
                  Text('0.5×', style: _sub(p)),
                  Expanded(
                    child: SliderTheme(
                      data: _sliderTheme(ctx, p),
                      child: Slider(
                        min: 0.5,
                        max: 2.0,
                        divisions: 30,
                        value: speed.clamp(0.5, 2.0),
                        onChanged: (v) =>
                            player.setSpeed(double.parse(v.toStringAsFixed(2))),
                      ),
                    ),
                  ),
                  Text('2×', style: _sub(p)),
                ],
              ),
              const SizedBox(height: 8),
              _grid(
                [
                  for (final v in presets)
                    _Chip(
                      label: v == 1.0 ? MusicStrings.t(lang, 'music_normal') : speedLabel(v),
                      selected: (speed - v).abs() < 0.001,
                      onTap: () => player.setSpeed(v),
                    ),
                ],
                columns: 3,
              ),
            ],
          ),
        );
      },
    );
  });
}

// ---------------------------------------------------------------------------
// Volume
// ---------------------------------------------------------------------------

Future<void> showVolumeSheet(BuildContext context, MusicPalette palette) {
  final lang = context.read<LocaleProvider>().locale.languageCode;
  final player = GlobalAudioController().player;
  // Restored by the mute button's second tap.
  var beforeMute = player.volume > 0 ? player.volume : 1.0;

  return _showThemedSheet(context, palette, (ctx) {
    final p = MusicPalette.of(ctx);
    return StreamBuilder<double>(
      stream: player.volumeStream,
      builder: (ctx, s) {
        final volume = (s.data ?? player.volume).clamp(0.0, 1.0);
        final pct = (volume * 100).round();
        final icon = volume == 0
            ? Icons.volume_off_rounded
            : volume < 0.5
                ? Icons.volume_down_rounded
                : Icons.volume_up_rounded;
        return _SheetFrame(
          icon: icon,
          title: MusicStrings.t(lang, 'music_volume'),
          subtitle: Text(MusicStrings.t(lang, 'music_volume_sub'), style: _sub(p)),
          child: Column(
            children: [
              Text(
                '$pct%',
                style: TextStyle(
                  fontFamily: 'Poppins',
                  color: p.accent,
                  fontSize: 40,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Row(
                children: [
                  Icon(Icons.volume_mute_rounded, color: p.muted, size: 20),
                  Expanded(
                    child: SliderTheme(
                      data: _sliderTheme(ctx, p),
                      child: Slider(
                        min: 0,
                        max: 1,
                        value: volume,
                        onChanged: (v) {
                          if (v > 0) beforeMute = v;
                          player.setVolume(v);
                        },
                      ),
                    ),
                  ),
                  Icon(Icons.volume_up_rounded, color: p.muted, size: 20),
                ],
              ),
              const SizedBox(height: 8),
              _grid(
                [
                  _Chip(
                    label: MusicStrings.t(lang, volume == 0 ? 'music_unmute' : 'music_mute'),
                    selected: volume == 0,
                    onTap: () => player.setVolume(volume == 0 ? beforeMute : 0),
                  ),
                  _Chip(
                    label: '50%',
                    selected: pct == 50,
                    onTap: () => player.setVolume(0.5),
                  ),
                  _Chip(
                    label: '100%',
                    selected: pct == 100,
                    onTap: () => player.setVolume(1.0),
                  ),
                ],
                columns: 3,
              ),
            ],
          ),
        );
      },
    );
  });
}

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';

import '../../NotifyListeners/LanguageProvider/feature_strings.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../ads/ads_manager.dart';
import '../common/nf_ui.dart';
import 'audio_language.dart';

List<AudioTrack> realAudioTracks(Player p) =>
    p.state.tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();

String audioTrackName(AudioTrack t, int index) {
  final l = languageOfTrack(t);
  if (l != null) return l.label;
  final title = (t.title ?? '').trim();
  if (title.isNotEmpty) return title;
  final lang = (t.language ?? '').trim();
  return lang.isNotEmpty ? lang : 'Audio ${index + 1}';
}

/// Badge for the current track ("TAM"), or null when it has no language.
String? currentAudioBadge(Player p) {
  final id = p.state.track.audio.id;
  for (final t in realAudioTracks(p)) {
    if (t.id == id) return languageOfTrack(t)?.badge;
  }
  return null;
}

/// The 🎧 button on the player's top bar. Only there for 2+ languages, with
/// the current language as a badge.
class AudioLanguageButton extends StatelessWidget {
  const AudioLanguageButton({super.key, required this.player, required this.onTap, this.size = 40});
  final Player player;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Tracks>(
      stream: player.stream.tracks,
      builder: (context, _) => StreamBuilder<Track>(
        stream: player.stream.track,
        builder: (context, _) {
          if (realAudioTracks(player).length < 2) return const SizedBox.shrink();
          final badge = currentAudioBadge(player);
          return Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Tooltip(
              message: FeatureStrings.t(
                  Provider.of<LocaleProvider>(context, listen: false).locale.languageCode, 'audio_title'),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: onTap,
                child: SizedBox(
                  width: size + 6,
                  height: size,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: size,
                        height: size,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: 0.08),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                        ),
                        child: Icon(Icons.headphones_rounded, color: Colors.white, size: size * 0.5),
                      ),
                      if (badge != null)
                        Positioned(
                          right: -2,
                          bottom: -2,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: NfColors.accent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(badge,
                                style: nfText(8.5, weight: FontWeight.w700, color: Colors.white)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// "Audio language" sheet: every audio track by language name (own script +
/// English) and format, "Add audio file", remembered per video.
Future<void> showAudioLanguageSheet(
  BuildContext context, {
  required Player player,
  String? videoKey,
  void Function(String message)? toast,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheet) {
      final lang = Provider.of<LocaleProvider>(sheet, listen: false).locale.languageCode;
      String t(String k) => FeatureStrings.t(lang, k);
      final h = MediaQuery.of(sheet).size.height;
      return SafeArea(
        child: Container(
          constraints: BoxConstraints(maxHeight: h * 0.85, maxWidth: 520),
          margin: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: NfColors.bg.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: NfColors.border),
          ),
          child: StreamBuilder<Track>(
            stream: player.stream.track,
            builder: (ctx, _) {
              final tracks = realAudioTracks(player);
              final current = player.state.track.audio.id;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 8, 2),
                    child: Row(
                      children: [
                        const Icon(Icons.headphones_rounded, color: NfColors.accentSoft),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(t('audio_title'), style: nfText(16, weight: FontWeight.w700)),
                              Text(
                                  tracks.length == 1
                                      ? t('audio_count_one')
                                      : t('audio_count').replaceAll('{n}', '${tracks.length}'),
                                  style: nfText(11.5, color: NfColors.muted)),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(sheet),
                          icon: const Icon(Icons.close_rounded, color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      children: [
                        for (var i = 0; i < tracks.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Material(
                              color: tracks[i].id == current ? NfColors.violetBg : NfColors.card,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: BorderSide(
                                    color: tracks[i].id == current ? NfColors.accentSoft : Colors.transparent),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () async {
                                  try {
                                    await player.setAudioTrack(tracks[i]);
                                  } catch (_) {}
                                  if (videoKey != null && !tracks[i].uri) {
                                    await AudioLangPrefs.instance.rememberChoice(
                                      videoKey,
                                      lang: languageOfTrack(tracks[i])?.code,
                                      index: i,
                                    );
                                  }
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(audioTrackName(tracks[i], i),
                                                style: nfText(14.5, weight: FontWeight.w600)),
                                            if (trackFormat(tracks[i]).isNotEmpty)
                                              Text(trackFormat(tracks[i]), style: nfText(11.5, color: NfColors.muted)),
                                          ],
                                        ),
                                      ),
                                      if (tracks[i].id == current)
                                        const Icon(Icons.check_circle_rounded, color: NfColors.accentSoft),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Material(
                          color: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: const BorderSide(color: NfColors.border),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () async {
                              AdsManager.skipNextAppOpen();
                              final r = await FilePicker.pickFiles(type: FileType.audio);
                              final path = r?.files.single.path;
                              if (path == null) return;
                              final name = path.split(RegExp(r'[\\/]')).last;
                              try {
                                await player.setAudioTrack(AudioTrack.uri(Uri.file(path).toString(), title: name));
                                toast?.call(t('audio_added'));
                              } catch (_) {
                                toast?.call(t('audio_add_failed'));
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              child: Row(
                                children: [
                                  const Icon(Icons.add_rounded, color: NfColors.accentSoft),
                                  const SizedBox(width: 10),
                                  Text(t('audio_add_file'), style: nfText(14, weight: FontWeight.w600)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                    child: Text(t('audio_remembered'),
                        textAlign: TextAlign.center, style: nfText(11.5, color: NfColors.muted)),
                  ),
                ],
              );
            },
          ),
        ),
      );
    },
  );
}

/// Settings → preferred audio language. Every movie with that language
/// then opens in it.
Future<void> showPreferredAudioLanguageSheet(BuildContext context) async {
  await AudioLangPrefs.instance.ensureLoaded();
  if (!context.mounted) return;
  final lang = Provider.of<LocaleProvider>(context, listen: false).locale.languageCode;
  String t(String k) => FeatureStrings.t(lang, k);
  final current = AudioLangPrefs.instance.preferred.value;
  final picked = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: NfColors.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (sheet) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(sheet).size.height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 2),
              child: Text(t('audio_pref_title'), style: nfText(16, weight: FontWeight.w700)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(t('audio_pref_sub'), style: nfText(12, color: NfColors.muted)),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    title: Text(t('audio_pref_none'), style: nfText(14)),
                    trailing: current == null ? const Icon(Icons.check_rounded, color: NfColors.accentSoft) : null,
                    onTap: () => Navigator.pop(sheet, ''),
                  ),
                  for (final l in kAudioLanguages)
                    ListTile(
                      title: Text(l.label, style: nfText(14)),
                      trailing: current == l.code ? const Icon(Icons.check_rounded, color: NfColors.accentSoft) : null,
                      onTap: () => Navigator.pop(sheet, l.code),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (picked == null) return;
  await AudioLangPrefs.instance.setPreferred(picked.isEmpty ? null : picked);
}

/// "Dual" on a video thumbnail when it has more than one audio language.
class DualAudioBadge extends StatelessWidget {
  const DualAudioBadge({super.key, required this.id, this.title});
  final String id;
  final String? title;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: AudioLangPrefs.instance.dualIds,
      builder: (context, _, __) {
        if (!AudioLangPrefs.instance.isDual(id, title)) return const SizedBox.shrink();
        final lang = Provider.of<LocaleProvider>(context, listen: false).locale.languageCode;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(color: NfColors.accent, borderRadius: BorderRadius.circular(4)),
          child: Text(FeatureStrings.t(lang, 'audio_dual'),
              style: nfText(9, weight: FontWeight.w700, color: Colors.white)),
        );
      },
    );
  }
}

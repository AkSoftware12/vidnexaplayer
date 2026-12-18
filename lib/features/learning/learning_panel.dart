import 'dart:io';

import 'package:android_intent_plus/android_intent.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../NotifyListeners/LanguageProvider/feature_strings.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../ads/ads_manager.dart';
import '../common/nf_ui.dart';
import 'learning_controller.dart';
import 'subtitle_parser.dart';

/// Opens Google Translate (app or site) for [text], into the app language.
Future<void> openTranslate(String text, String appLang) async {
  final target = appLang == 'en' ? 'hi' : appLang;
  final uri = Uri.https('translate.google.com', '/', {
    'sl': 'auto',
    'tl': target,
    'text': text,
    'op': 'translate',
  });
  AdsManager.skipNextAppOpen();
  // The Translate app takes the word through PROCESS_TEXT (its "Translate"
  // entry in the text-selection menu); a translate.google.com link opens
  // the app too, but with an empty box.
  if (Platform.isAndroid) {
    try {
      final intent = AndroidIntent(
        action: 'android.intent.action.PROCESS_TEXT',
        package: 'com.google.android.apps.translate',
        type: 'text/plain',
        arguments: <String, dynamic>{
          'android.intent.extra.PROCESS_TEXT': text,
          'android.intent.extra.PROCESS_TEXT_READONLY': true,
        },
      );
      if (await intent.canResolveActivity() ?? false) {
        await intent.launch();
        return;
      }
    } catch (_) {}
  }
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
}

bool? _sdk33;

Future<bool> _systemShowsCopyToast() async {
  if (_sdk33 != null) return _sdk33!;
  if (!Platform.isAndroid) return _sdk33 = false;
  try {
    return _sdk33 = (await DeviceInfoPlugin().androidInfo).version.sdkInt >= 33;
  } catch (_) {
    return _sdk33 = false;
  }
}

String _clock(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// The strip under the video in Learning Mode: the line as tappable words,
/// its translation, and line controls.
class LearningPanel extends StatefulWidget {
  const LearningPanel({
    super.key,
    required this.controller,
    required this.onClose,
    required this.onPickSubtitle,
  });

  final LearningController controller;
  final VoidCallback onClose;

  /// Opens the player's subtitles sheet (no line yet / load a file).
  final VoidCallback onPickSubtitle;

  @override
  State<LearningPanel> createState() => _LearningPanelState();
}

class _LearningPanelState extends State<LearningPanel> {
  int? _word;
  String _lineFor = '';

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => FeatureStrings.t(lang, k);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        if (_lineFor != c.text) {
          _lineFor = c.text;
          _word = null;
        }
        final words = c.text.split(' ').where((w) => w.isNotEmpty).toList();
        final hasLine = words.isNotEmpty;

        Widget chip(String label, {IconData? icon, VoidCallback? onTap, VoidCallback? onLongPress, bool on = false}) =>
            Material(
              color: on ? NfColors.violetBg : Colors.white.withValues(alpha: 0.08),
              shape: StadiumBorder(side: BorderSide(color: on ? NfColors.accentSoft : Colors.white12)),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: onTap,
                onLongPress: onLongPress,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 16, color: on ? NfColors.violetFg : Colors.white),
                        const SizedBox(width: 5),
                      ],
                      Text(label, style: nfText(12, weight: FontWeight.w600, color: on ? NfColors.violetFg : Colors.white)),
                    ],
                  ),
                ),
              ),
            );

        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 10),
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
          decoration: BoxDecoration(
            color: NfColors.bg.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: NfColors.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.school_rounded, size: 16, color: NfColors.accentSoft),
                  const SizedBox(width: 6),
                  Text(t('learn_title'), style: nfText(12, weight: FontWeight.w700, color: NfColors.accentSoft)),
                  const Spacer(),
                  if (hasLine)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: t('learn_save_line'),
                      onPressed: c.toggleSaveCurrent,
                      icon: Icon(c.currentSaved ? Icons.star_rounded : Icons.star_border_rounded,
                          color: c.currentSaved ? NfColors.amberFg : Colors.white70),
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: t('learn_close'),
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  ),
                ],
              ),
              if (!hasLine)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          c.tracks.isEmpty ? t('learn_no_subs') : t('learn_wait_line'),
                          style: nfText(12.5, color: NfColors.muted),
                        ),
                      ),
                      TextButton(
                        onPressed: widget.onPickSubtitle,
                        child: Text(t('learn_pick_sub'),
                            style: nfText(12.5, weight: FontWeight.w700, color: NfColors.accentSoft)),
                      ),
                    ],
                  ),
                )
              else ...[
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (var i = 0; i < words.length; i++)
                      GestureDetector(
                        onTap: () => setState(() => _word = _word == i ? null : i),
                        onLongPress: () => openTranslate(_bare(words[i]), lang),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          decoration: BoxDecoration(
                            color: _word == i ? NfColors.accent : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(words[i], style: nfText(17, weight: FontWeight.w600)),
                        ),
                      ),
                  ],
                ),
                if (_word != null && _word! < words.length)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        chip(t('learn_copy'), icon: Icons.copy_rounded, onTap: () async {
                          await Clipboard.setData(ClipboardData(text: _bare(words[_word!])));
                          // Android 13+ shows its own "Copied" toast.
                          if (await _systemShowsCopyToast() || !context.mounted) return;
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
                            behavior: SnackBarBehavior.floating,
                            duration: const Duration(seconds: 1),
                            content: Text(t('learn_copied'), style: const TextStyle(fontFamily: kNfFont)),
                          ));
                        }),
                        const SizedBox(width: 8),
                        chip(t('learn_translate'), icon: Icons.translate_rounded,
                            onTap: () => openTranslate(_bare(words[_word!]), lang)),
                      ],
                    ),
                  ),
                if (c.translation.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 6),
                    child: Text(c.translation, style: nfText(13.5, color: const Color(0xFFD6D0EE))),
                  ),
              ],
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    IconButton(
                      tooltip: t('learn_prev'),
                      onPressed: c.previousLine,
                      icon: const Icon(Icons.skip_previous_rounded, color: Colors.white),
                    ),
                    chip(
                      '${t('learn_repeat')} · ${c.repeatCount}×',
                      icon: Icons.replay_rounded,
                      onTap: c.repeatLine,
                      onLongPress: c.cycleRepeatCount,
                      on: c.repeatCount > 1,
                    ),
                    IconButton(
                      tooltip: t('learn_next'),
                      onPressed: c.nextLine,
                      icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
                    ),
                    chip('${c.speed == 1.0 ? '1' : c.speed}×', icon: Icons.speed_rounded, onTap: c.cycleSpeed, on: c.speed != 1.0),
                    const SizedBox(width: 6),
                    chip(c.autoPause ? t('learn_autopause_on') : t('learn_autopause_off'),
                        icon: Icons.pause_circle_outline_rounded, onTap: c.toggleAutoPause, on: c.autoPause),
                    const SizedBox(width: 6),
                    chip(c.secondaryId == null ? t('learn_dual') : t('learn_dual_on'),
                        icon: Icons.subtitles_outlined,
                        onTap: () => showSecondarySubtitleSheet(context, c),
                        on: c.secondaryId != null),
                    const SizedBox(width: 6),
                    chip(t('learn_lines'), icon: Icons.format_list_bulleted_rounded,
                        onTap: () => showTranscriptSheet(context, c, onLoadFile: widget.onPickSubtitle)),
                    const SizedBox(width: 6),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static String _bare(String w) => w.replaceAll(RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true), '');
}

String _trackLabel(SubtitleTrack t, int i) {
  final parts = [
    if ((t.title ?? '').isNotEmpty) t.title!,
    if ((t.language ?? '').isNotEmpty) t.language!,
  ];
  return parts.isEmpty ? 'Track ${i + 1}' : parts.join(' · ');
}

/// Picks the second-language subtitle (shown under the line).
Future<void> showSecondarySubtitleSheet(BuildContext context, LearningController c) {
  final lang = Provider.of<LocaleProvider>(context, listen: false).locale.languageCode;
  String t(String k) => FeatureStrings.t(lang, k);
  final tracks = c.tracks;
  final primary = c.player.state.track.subtitle.id;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: NfColors.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Text(t('learn_dual_title'), style: nfText(15, weight: FontWeight.w700)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(t('learn_dual_sub'), style: nfText(12, color: NfColors.muted)),
          ),
          ListTile(
            leading: const Icon(Icons.subtitles_off_outlined, color: NfColors.text),
            title: Text(t('learn_dual_off'), style: nfText(14)),
            trailing: c.secondaryId == null ? const Icon(Icons.check_rounded, color: NfColors.accentSoft) : null,
            onTap: () {
              Navigator.pop(sheet);
              c.setSecondary(null);
            },
          ),
          for (var i = 0; i < tracks.length; i++)
            if (tracks[i].id != primary)
              ListTile(
                leading: const Icon(Icons.subtitles_outlined, color: NfColors.text),
                title: Text(_trackLabel(tracks[i], i), style: nfText(14)),
                trailing:
                    c.secondaryId == tracks[i].id ? const Icon(Icons.check_rounded, color: NfColors.accentSoft) : null,
                onTap: () {
                  Navigator.pop(sheet);
                  c.setSecondary(tracks[i]);
                },
              ),
          if (tracks.length < 2)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Text(t('learn_dual_need_two'), style: nfText(12, color: NfColors.muted)),
            ),
        ],
      ),
    ),
  );
}

/// All lines of the subtitle file, and the lines saved with ⭐.
Future<void> showTranscriptSheet(BuildContext context, LearningController c, {required VoidCallback onLoadFile}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: NfColors.bg,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (sheet) => _TranscriptSheet(controller: c, onLoadFile: onLoadFile),
  );
}

class _TranscriptSheet extends StatefulWidget {
  const _TranscriptSheet({required this.controller, required this.onLoadFile});
  final LearningController controller;
  final VoidCallback onLoadFile;

  @override
  State<_TranscriptSheet> createState() => _TranscriptSheetState();
}

class _TranscriptSheetState extends State<_TranscriptSheet> {
  bool _savedTab = false;

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => FeatureStrings.t(lang, k);
    final c = widget.controller;
    final h = MediaQuery.of(context).size.height;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final lines = c.lines ?? const <SubLine>[];
        final tr = c.translationLines;
        String? trFor(SubLine l) {
          if (tr == null) return null;
          for (final x in tr) {
            if (x.end < l.start) continue;
            if (x.start <= l.start + const Duration(milliseconds: 400)) return x.text;
            break;
          }
          return null;
        }

        Widget tab(String label, bool selected, VoidCallback onTap) => Expanded(
              child: Material(
                color: selected ? NfColors.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: onTap,
                  child: SizedBox(
                    height: 38,
                    child: Center(
                      child: Text(label,
                          style: nfText(12.5,
                              weight: selected ? FontWeight.w600 : FontWeight.w400,
                              color: selected ? Colors.white : NfColors.muted)),
                    ),
                  ),
                ),
              ),
            );

        Widget row(Duration at, String text, String? translation, {VoidCallback? onStar, bool starred = false}) {
          final current = c.lineStart == at;
          return Material(
            color: current ? NfColors.cardHi : NfColors.card,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                Navigator.pop(context);
                c.seekTo(at);
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 46, child: Text(_clock(at), style: nfText(11.5, color: NfColors.accentSoft))),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(text, style: nfText(13.5)),
                          if ((translation ?? '').isNotEmpty)
                            Text(translation!, style: nfText(12, color: NfColors.muted)),
                        ],
                      ),
                    ),
                    if (onStar != null)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: onStar,
                        icon: Icon(starred ? Icons.star_rounded : Icons.star_border_rounded,
                            color: starred ? NfColors.amberFg : NfColors.muted, size: 20),
                      ),
                  ],
                ),
              ),
            ),
          );
        }

        Widget body;
        if (_savedTab) {
          body = c.saved.isEmpty
              ? Center(child: Text(t('learn_saved_empty'), textAlign: TextAlign.center, style: nfText(13, color: NfColors.muted)))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  itemCount: c.saved.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) => row(c.saved[i].start, c.saved[i].text, c.saved[i].translation),
                );
        } else if (lines.isEmpty) {
          body = Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(t('learn_lines_need_file'), textAlign: TextAlign.center, style: nfText(13, color: NfColors.muted)),
                  const SizedBox(height: 12),
                  NfOutlineButton(
                    label: t('learn_load_file'),
                    icon: Icons.file_open_outlined,
                    onTap: () {
                      Navigator.pop(context);
                      widget.onLoadFile();
                    },
                  ),
                ],
              ),
            ),
          );
        } else {
          final savedStarts = c.saved.map((s) => s.start).toSet();
          body = ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            itemCount: lines.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (_, i) => row(lines[i].start, lines[i].text, trFor(lines[i]),
                starred: savedStarts.contains(lines[i].start)),
          );
        }

        return SizedBox(
          height: h * 0.8,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 5,
                decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(10)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                child: Row(
                  children: [
                    Expanded(child: Text(t('learn_lines_title'), style: nfText(17, weight: FontWeight.w700))),
                    if (lines.isNotEmpty)
                      Text(t('learn_lines_n').replaceAll('{n}', '${lines.length}'),
                          style: nfText(12, color: NfColors.muted)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: NfColors.card, borderRadius: BorderRadius.circular(14)),
                  child: Row(
                    children: [
                      tab(t('learn_tab_all'), !_savedTab, () => setState(() => _savedTab = false)),
                      tab(t('learn_tab_saved').replaceAll('{n}', '${c.saved.length}'), _savedTab,
                          () => setState(() => _savedTab = true)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(child: body),
            ],
          ),
        );
      },
    );
  }
}

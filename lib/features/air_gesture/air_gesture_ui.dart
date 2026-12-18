import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../NotifyListeners/LanguageProvider/feature_strings.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../common/nf_ui.dart';
import 'air_gesture_service.dart';

String airActionLabel(String lang, AirAction a) => FeatureStrings.t(lang, 'air_a_${a.name}');

String airGestureLabel(String lang, AirGesture g) => FeatureStrings.t(lang, 'air_g_${g.name}');

String airGestureShort(String lang, AirGesture g) => FeatureStrings.t(lang, 'air_gs_${g.name}');

String airDoneLabel(String lang, AirGesture g) => FeatureStrings.t(lang, 'air_done_${g.name}');

IconData airGestureIcon(AirGesture g) => switch (g) {
      AirGesture.wave => Icons.waving_hand_rounded,
      AirGesture.doubleWave => Icons.back_hand_rounded,
      AirGesture.hold => Icons.pan_tool_rounded,
      AirGesture.flip => Icons.screen_rotation_alt_rounded,
    };

IconData airActionIcon(AirAction a) => switch (a) {
      AirAction.playPause => Icons.play_arrow_rounded,
      AirAction.next => Icons.skip_next_rounded,
      AirAction.previous => Icons.skip_previous_rounded,
      AirAction.back10 => Icons.replay_10_rounded,
      AirAction.forward10 => Icons.forward_10_rounded,
      AirAction.pause => Icons.pause_rounded,
      AirAction.none => Icons.block_rounded,
    };

void openAirGestureSettings(BuildContext context) {
  Navigator.push(
    context,
    MaterialPageRoute(
      settings: const RouteSettings(name: 'AirGestureSettingsScreen'),
      builder: (_) => const AirGestureSettingsPage(),
    ),
  );
}

class AirGestureSettingsPage extends StatefulWidget {
  const AirGestureSettingsPage({super.key});

  @override
  State<AirGestureSettingsPage> createState() => _AirGestureSettingsPageState();
}

class _AirGestureSettingsPageState extends State<AirGestureSettingsPage> {
  final AirGestureService _svc = AirGestureService.instance;
  AirCaps? _caps;

  @override
  void initState() {
    super.initState();
    _svc.capabilities().then((c) {
      if (mounted) setState(() => _caps = c);
    });
    _svc.load();
  }

  Future<void> _pickAction(String lang, AirGesture g) async {
    final s = _svc.settings.value;
    final options = g == AirGesture.flip
        ? const [AirAction.pause, AirAction.playPause, AirAction.none]
        : AirAction.values;
    final picked = await showModalBottomSheet<AirAction>(
      context: context,
      backgroundColor: NfColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
              child: Text(airGestureLabel(lang, g), style: nfText(15, weight: FontWeight.w700)),
            ),
            for (final a in options)
              ListTile(
                leading: Icon(airActionIcon(a), color: NfColors.text),
                title: Text(airActionLabel(lang, a), style: nfText(14)),
                trailing: s.actionFor(g) == a
                    ? const Icon(Icons.check_circle_rounded, color: NfColors.accentSoft)
                    : null,
                onTap: () => Navigator.pop(c, a),
              ),
          ],
        ),
      ),
    );
    if (picked != null) await _svc.update(s.withAction(g, picked));
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => FeatureStrings.t(lang, k);
    final caps = _caps;
    final hasProx = caps?.proximity ?? true;

    return Scaffold(
      backgroundColor: NfColors.bg,
      appBar: nfAppBar(context, t('air_title')),
      body: ValueListenableBuilder<AirGestureSettings>(
        valueListenable: _svc.settings,
        builder: (_, s, __) {
          final gestures = hasProx ? AirGesture.values : const [AirGesture.flip];
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFF1E4D3A), Color(0xFF1B1530)]),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: NfColors.greenFg.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(Icons.waving_hand_rounded, color: NfColors.greenFg, size: 28),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t('air_title'), style: nfText(17, weight: FontWeight.w700)),
                          Text(t('air_tagline'), style: nfText(12.5, color: NfColors.muted)),
                          const SizedBox(height: 4),
                          Text(hasProx ? t('air_how') : t('air_no_proximity'),
                              style: nfText(11.5, color: NfColors.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _SwitchRow(
                title: t('air_enable'),
                value: s.enabled,
                onChanged: (v) => _svc.update(s.copyWith(enabled: v)),
              ),
              const SizedBox(height: 18),
              Text(t('air_section'), style: nfText(11.5, weight: FontWeight.w700, color: NfColors.muted)),
              const SizedBox(height: 8),
              Opacity(
                opacity: s.enabled ? 1 : 0.5,
                child: Container(
                  decoration: BoxDecoration(color: NfColors.card, borderRadius: BorderRadius.circular(16)),
                  child: Column(
                    children: [
                      for (var i = 0; i < gestures.length; i++) ...[
                        if (i > 0) const Divider(height: 1, color: NfColors.border, indent: 60),
                        ListTile(
                          enabled: s.enabled,
                          onTap: () => _pickAction(lang, gestures[i]),
                          leading: Icon(airGestureIcon(gestures[i]), color: NfColors.accentSoft),
                          title: Text(airGestureLabel(lang, gestures[i]), style: nfText(13.5, weight: FontWeight.w600)),
                          subtitle: Text(airGestureShort(lang, gestures[i]), style: nfText(11, color: NfColors.muted)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(airActionLabel(lang, s.actionFor(gestures[i])),
                                  style: nfText(12.5, color: NfColors.accentSoft, weight: FontWeight.w600)),
                              const Icon(Icons.chevron_right_rounded, color: NfColors.muted),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _SwitchRow(
                title: t('air_resume_flip'),
                value: s.resumeOnFlipBack,
                onChanged: s.enabled ? (v) => _svc.update(s.copyWith(resumeOnFlipBack: v)) : null,
              ),
              const SizedBox(height: 8),
              _SwitchRow(
                title: t('air_haptics'),
                value: s.haptics,
                onChanged: s.enabled ? (v) => _svc.update(s.copyWith(haptics: v)) : null,
              ),
              const SizedBox(height: 14),
              NfOutlineButton(
                label: t('air_tutorial'),
                icon: Icons.school_outlined,
                onTap: () => showAirGestureTutorial(context, hasProximity: hasProx),
              ),
              const SizedBox(height: 14),
              Text(t('air_footnote'), textAlign: TextAlign.center, style: nfText(11.5, color: NfColors.muted)),
            ],
          );
        },
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({required this.title, required this.value, required this.onChanged});
  final String title;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(color: NfColors.card, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          Expanded(child: Text(title, style: nfText(14, weight: FontWeight.w600))),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: NfColors.accent,
          ),
        ],
      ),
    );
  }
}

/// Steps plus a live test: while the sheet is open, gestures are detected
/// and named here (nothing is played or paused).
Future<void> showAirGestureTutorial(BuildContext context, {required bool hasProximity}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: NfColors.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => _Tutorial(hasProximity: hasProximity),
  );
}

class _Tutorial extends StatefulWidget {
  const _Tutorial({required this.hasProximity});
  final bool hasProximity;

  @override
  State<_Tutorial> createState() => _TutorialState();
}

class _TutorialState extends State<_Tutorial> {
  VoidCallback? _detach;
  AirGesture? _last;
  bool _forcedOn = false;

  @override
  void initState() {
    super.initState();
    final svc = AirGestureService.instance;
    // The test works even before the switch is on; put it back after.
    if (!svc.settings.value.enabled) {
      _forcedOn = true;
      svc.settings.value = svc.settings.value.copyWith(enabled: true);
    }
    _detach = svc.attach(AirGestureHandler(
      onAction: (_) async {
        if (mounted) setState(() => _last = svc.feedback.value?.gesture);
      },
      onResume: () async {},
    ));
  }

  @override
  void dispose() {
    _detach?.call();
    if (_forcedOn) {
      final svc = AirGestureService.instance;
      svc.settings.value = svc.settings.value.copyWith(enabled: false);
      svc.update(svc.settings.value);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => FeatureStrings.t(lang, k);
    final steps = widget.hasProximity
        ? const ['air_tut_1', 'air_tut_2', 'air_tut_3', 'air_tut_4']
        : const ['air_tut_4'];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('air_tutorial'), style: nfText(17, weight: FontWeight.w700)),
            const SizedBox(height: 12),
            for (var i = 0; i < steps.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 12,
                      backgroundColor: NfColors.violetBg,
                      child: Text('${i + 1}', style: nfText(12, weight: FontWeight.w700, color: NfColors.violetFg)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(t(steps[i]), style: nfText(13))),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: NfColors.bg, borderRadius: BorderRadius.circular(16)),
              child: Column(
                children: [
                  Icon(_last == null ? Icons.sensors_rounded : airGestureIcon(_last!),
                      color: _last == null ? NfColors.muted : NfColors.greenFg, size: 36),
                  const SizedBox(height: 8),
                  Text(
                    _last == null ? t('air_test_wait') : airDoneLabel(lang, _last!),
                    style: nfText(14, weight: FontWeight.w600, color: _last == null ? NfColors.muted : NfColors.greenFg),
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

/// Over the player: a small "Air Gesture on" chip, and a centred pill for a
/// second after each gesture ("Hand waved · Paused").
class AirGestureOverlay extends StatefulWidget {
  const AirGestureOverlay({super.key, required this.showChip, this.chipTop = 12});
  final bool showChip;
  final double chipTop;

  @override
  State<AirGestureOverlay> createState() => _AirGestureOverlayState();
}

class _AirGestureOverlayState extends State<AirGestureOverlay> {
  /// What the pill shows: icon, small line, big line.
  (IconData, String, String)? _shown;
  Timer? _hide;
  String _lang = 'en';

  @override
  void initState() {
    super.initState();
    AirGestureService.instance.feedback.addListener(_onFeedback);
  }

  @override
  void dispose() {
    AirGestureService.instance.feedback.removeListener(_onFeedback);
    _hide?.cancel();
    super.dispose();
  }

  void _onFeedback() {
    final f = AirGestureService.instance.feedback.value;
    if (f == null) return;
    _show((airGestureIcon(f.gesture), airDoneLabel(_lang, f.gesture), airActionLabel(_lang, f.action)));
  }

  void _show((IconData, String, String) p) {
    if (!mounted) return;
    setState(() => _shown = p);
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 1300), () {
      if (mounted) setState(() => _shown = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    _lang = lang;
    final f = _shown;
    return IgnorePointer(
      child: Stack(
        children: [
          if (widget.showChip)
            ValueListenableBuilder<bool>(
              valueListenable: AirGestureService.instance.active,
              builder: (_, air, __) {
                if (!air) return const SizedBox.shrink();
                return Positioned(
                      top: widget.chipTop,
                      right: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: NfColors.greenFg.withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.waving_hand_rounded, color: NfColors.greenFg, size: 14),
                            const SizedBox(width: 6),
                            Text(FeatureStrings.t(lang, 'air_on_chip'),
                                style: nfText(11, weight: FontWeight.w600, color: NfColors.greenFg)),
                          ],
                        ),
                      ),
                    );
              },
            ),
          if (f != null)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(f.$1, color: NfColors.greenFg, size: 26),
                    const SizedBox(width: 10),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(f.$2, style: nfText(12, color: NfColors.muted)),
                        Text(f.$3, style: nfText(15, weight: FontWeight.w700)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}


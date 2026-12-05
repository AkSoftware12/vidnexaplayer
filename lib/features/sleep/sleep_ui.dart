import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../VideoPLayer/4kPlayer/Extras/vx_ui.dart';
import 'sleep_detector.dart';
import 'sleep_service.dart';

/// Sleep Detect strings (en + hi; others fall back to English).
class SleepStrings {
  static const Map<String, Map<String, String>> _values = {
    'en': {
      'sd_setting': 'Pause when I fall asleep',
      'sd_setting_sub': 'Asks if you\'re still watching when the phone hasn\'t moved',
      'sd_when': 'When',
      'sd_night': 'Night only (10 PM – 6 AM)',
      'sd_always': 'Always',
      'sd_idle': 'Still for',
      'sd_min_n': '{n} min',
      'sd_ask_title': 'Are you still watching?',
      'sd_ask_sub': 'The phone hasn\'t moved for {n} minutes. The video will stop if there\'s no answer.',
      'sd_yes': 'Yes, watching',
      'sd_stop': 'Stop now',
      'sd_resume_title': 'You fell asleep last time',
      'sd_resume_sub': 'Fell asleep at {t}',
      'sd_resume_from': 'Play from {t}',
      'sd_resume_start': 'From the start',
    },
    'hi': {
      'sd_setting': 'सोते समय अपने आप रोकें',
      'sd_setting_sub': 'Phone देर तक न हिले तो पूछेगा कि आप देख रहे हैं या नहीं',
      'sd_when': 'कब',
      'sd_night': 'सिर्फ़ रात में (10 PM – 6 AM)',
      'sd_always': 'हमेशा',
      'sd_idle': 'कितनी देर बिना हलचल के',
      'sd_min_n': '{n} मिनट',
      'sd_ask_title': 'क्या आप अभी भी देख रहे हैं?',
      'sd_ask_sub': '{n} मिनट से phone नहीं हिला। जवाब न मिला तो video रुक जाएगी।',
      'sd_yes': 'हाँ, देख रहा हूँ',
      'sd_stop': 'अभी रोकें',
      'sd_resume_title': 'कल रात आप सो गए थे',
      'sd_resume_sub': '{t} पर नींद आई थी',
      'sd_resume_from': '{t} से चलाएँ',
      'sd_resume_start': 'शुरू से',
    },
  };

  static String t(String lang, String key) => _values[lang]?[key] ?? _values['en']![key] ?? key;
  static Iterable<String> get keys => _values['en']!.keys;
  static bool hasHindi(String key) => _values['hi']!.containsKey(key);
}

String sleepTime(Duration d) {
  final h = d.inHours, m = (d.inMinutes % 60).toString().padLeft(2, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// "Are you still watching?" with a 30-second bar running out.
class SleepAskCard extends StatelessWidget {
  const SleepAskCard({
    super.key,
    required this.lang,
    required this.idleMinutes,
    required this.left,
    required this.onYes,
    required this.onStop,
  });

  final String lang;
  final int idleMinutes;

  /// 1 → 0 over the 30 seconds.
  final double left;
  final VoidCallback onYes;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    String t(String k) => SleepStrings.t(lang, k);
    return Center(
      child: Container(
        width: 340,
        margin: const EdgeInsets.all(20),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        decoration: BoxDecoration(color: const Color(0xF0181820), borderRadius: BorderRadius.circular(24)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.bedtime_rounded, color: Color(0xFFFBBF24), size: 40),
            const SizedBox(height: 10),
            Text(t('sd_ask_title'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontFamily: 'Poppins', color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(t('sd_ask_sub').replaceAll('{n}', '$idleMinutes'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Poppins', color: Colors.white70, fontSize: 13)),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: left.clamp(0.0, 1.0),
                minHeight: 6,
                color: const Color(0xFF8B5CF6),
                backgroundColor: Colors.white12,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: onStop,
                    child: Text(t('sd_stop'), style: const TextStyle(color: Colors.white70)),
                  ),
                ),
                Expanded(
                  child: FilledButton(
                    onPressed: onYes,
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B5CF6)),
                    child: Text(t('sd_yes')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown at the bottom when a video was left while asleep.
class SleepResumeCard extends StatelessWidget {
  const SleepResumeCard({
    super.key,
    required this.lang,
    required this.at,
    required this.onResume,
    required this.onStart,
  });

  final String lang;
  final Duration at;
  final VoidCallback onResume;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    String t(String k) => SleepStrings.t(lang, k);
    final time = sleepTime(at);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      constraints: const BoxConstraints(maxWidth: 520),
      decoration: BoxDecoration(color: const Color(0xF0181820), borderRadius: BorderRadius.circular(20)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.nightlight_round, color: Color(0xFFFBBF24), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${t('sd_resume_title')} · ${t('sd_resume_sub').replaceAll('{t}', time)}',
                    style: const TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 13.5)),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: onStart,
                child: Text(t('sd_resume_start'), style: const TextStyle(color: Colors.white70)),
              ),
              FilledButton(
                onPressed: onResume,
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B5CF6)),
                child: Text(t('sd_resume_from').replaceAll('{t}', time)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Player menu → Player settings: on/off, night only / always, idle time.
/// Debug builds also offer 1 minute, for testing.
class SleepSettingsTile extends StatelessWidget {
  const SleepSettingsTile({super.key, required this.lang});

  final String lang;

  @override
  Widget build(BuildContext context) {
    String t(String k) => SleepStrings.t(lang, k);
    const label = TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 12);
    final svc = SleepService.instance;
    svc.load();
    return ValueListenableBuilder<SleepSettings>(
      valueListenable: svc.settings,
      builder: (_, s, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VxSwitchTile(
            title: t('sd_setting'),
            subtitle: t('sd_setting_sub'),
            value: s.enabled,
            onChanged: (v) => svc.saveSettings(s.copyWith(enabled: v)),
          ),
          if (s.enabled) ...[
            const SizedBox(height: 8),
            Text(t('sd_when'), style: label),
            const SizedBox(height: 4),
            VxSegmented<bool>(
              values: const [true, false],
              selected: s.nightOnly,
              label: (n) => n ? t('sd_night') : t('sd_always'),
              onChanged: (n) => svc.saveSettings(s.copyWith(nightOnly: n)),
            ),
            const SizedBox(height: 8),
            Text(t('sd_idle'), style: label),
            const SizedBox(height: 4),
            VxSegmented<int>(
              values: const [if (kDebugMode) 1, ...kSleepIdleChoices],
              selected: s.idleMinutes,
              label: (m) => t('sd_min_n').replaceAll('{n}', '$m'),
              onChanged: (m) => svc.saveSettings(s.copyWith(idleMinutes: m)),
            ),
          ],
        ],
      ),
    );
  }
}

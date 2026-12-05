import 'package:material_ui/material_ui.dart';

import 'bt_delay.dart';

/// Strings for remembered earphone delays (en + hi).
class BtStrings {
  static const Map<String, Map<String, String>> _values = {
    'en': {
      'bt_applied': 'Audio sync {ms} applied for {name}',
      'bt_change': 'Change',
      'bt_remember': 'Remember delay per earphone',
      'bt_remembered': 'Remembered earphones',
      'bt_reset': 'Reset to 0',
      'bt_forget': 'Forget',
      'bt_rename': 'Rename',
      'bt_now': 'Connected',
      'bt_speaker': 'Phone speaker',
    },
    'hi': {
      'bt_applied': '{name} के लिए audio sync {ms} लगाया',
      'bt_change': 'बदलें',
      'bt_remember': 'Earphone की delay याद रखें',
      'bt_remembered': 'याद रखे गए earphones',
      'bt_reset': '0 करें',
      'bt_forget': 'हटाएँ',
      'bt_rename': 'नाम बदलें',
      'bt_now': 'जुड़ा है',
      'bt_speaker': 'Phone का speaker',
    },
  };

  static String t(String lang, String key) => _values[lang]?[key] ?? _values['en']![key] ?? key;
  static Iterable<String> get keys => _values['en']!.keys;
  static bool hasHindi(String key) => _values['hi']!.containsKey(key);
}

/// "−180 ms", "+120 ms", "0 ms".
String formatDelay(int ms) => ms == 0 ? '0 ms' : (ms < 0 ? '−${-ms} ms' : '+$ms ms');

/// Extra part of the Audio sync sheet: the on/off setting and the list of
/// remembered earphones, each with reset / rename / forget.
class RememberedEarphones extends StatelessWidget {
  const RememberedEarphones({super.key, required this.lang, required this.onResetCurrent});

  final String lang;

  /// The connected device was reset: set the live delay to 0 too.
  final VoidCallback onResetCurrent;

  @override
  Widget build(BuildContext context) {
    String t(String k) => BtStrings.t(lang, k);
    final svc = BtDelayService.instance;
    const white = TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 13.5);
    const muted = TextStyle(fontFamily: 'Poppins', color: Colors.white60, fontSize: 12);

    Future<void> rename(String key, String current) async {
      final c = TextEditingController(text: current);
      final name = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(t('bt_rename')),
          content: TextField(controller: c, autofocus: true, maxLength: 40),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('✕')),
            FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('OK')),
          ],
        ),
      );
      if (name != null) await svc.rename(key, name);
    }

    return ValueListenableBuilder<bool>(
      valueListenable: svc.enabled,
      builder: (_, on, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: on,
            onChanged: svc.setEnabled,
            title: Text(t('bt_remember'), style: white),
          ),
          if (on)
            ValueListenableBuilder<Map<String, RememberedDevice>>(
              valueListenable: svc.devices,
              builder: (_, devices, _) {
                if (devices.isEmpty) return const SizedBox.shrink();
                final current = svc.route.value.key;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t('bt_remembered'), style: muted),
                    for (final e in devices.entries)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        leading: Icon(
                          e.key == 'speaker' ? Icons.phone_android_rounded : Icons.headphones_rounded,
                          color: Colors.white70,
                        ),
                        title: Text(e.key == 'speaker' ? t('bt_speaker') : e.value.name, style: white),
                        subtitle: Text(
                          [formatDelay(e.value.delayMs), if (e.key == current) t('bt_now')].join(' · '),
                          style: muted,
                        ),
                        trailing: PopupMenuButton<String>(
                          icon: const Icon(Icons.more_vert, color: Colors.white70),
                          onSelected: (v) async {
                            if (v == 'reset') {
                              await svc.reset(e.key);
                              if (e.key == current) onResetCurrent();
                            } else if (v == 'rename') {
                              await rename(e.key, e.value.name);
                            } else if (v == 'forget') {
                              await svc.forget(e.key);
                              if (e.key == current) onResetCurrent();
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(value: 'reset', child: Text(t('bt_reset'))),
                            if (e.key != 'speaker') PopupMenuItem(value: 'rename', child: Text(t('bt_rename'))),
                            PopupMenuItem(value: 'forget', child: Text(t('bt_forget'))),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

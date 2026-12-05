import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'kids_clock.dart';
import 'kids_mode.dart';
import 'kids_strings.dart';

/// Kids Mode colours: the Home screen's blues with a sunny yellow accent.
const kKidsBlue = Color(0xFF025FED);
const kKidsBlueDark = Color(0xFF064DC8);
const kKidsSky = Color(0xFF539DFD);
const kKidsBg = Color(0xFFEEF5FF);
const kKidsGradient = LinearGradient(
  colors: [kKidsBlueDark, kKidsBlue, Color(0xFF1274FD)],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);
const kKidsYellow = Color(0xFFFBBF24);

/// Asks a parent for the exit PIN (or fingerprint, when allowed).
/// True when it was right.
Future<bool> askKidsPin(BuildContext context, String lang) async {
  final s = KidsMode.instance.settings.value;
  if (s.biometricExit) {
    try {
      final auth = LocalAuthentication();
      if (await auth.isDeviceSupported() && await auth.canCheckBiometrics) {
        final ok = await auth.authenticate(
          localizedReason: KidsStrings.t(lang, 'kd_bio_reason'),
          biometricOnly: true,
        );
        if (ok) return true;
      }
    } catch (_) {}
  }
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _PinDialog(lang: lang, mode: _PinMode.check),
  );
  return ok ?? false;
}

/// Sets a new PIN (typed twice). True when saved.
Future<bool> setKidsPin(BuildContext context, String lang) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _PinDialog(lang: lang, mode: _PinMode.create),
  );
  return ok ?? false;
}

enum _PinMode { check, create }

class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.lang, required this.mode});
  final String lang;
  final _PinMode mode;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  String _pin = '';
  String? _first;
  String? _error;

  String t(String k) => KidsStrings.t(widget.lang, k);

  Future<void> _digit(String d) async {
    if (_pin.length >= 4) return;
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length < 4) return;
    if (widget.mode == _PinMode.check) {
      final ok = await KidsMode.instance.verifyPin(_pin);
      if (!mounted) return;
      if (ok) return Navigator.pop(context, true);
      setState(() {
        _pin = '';
        _error = t('kd_pin_wrong');
      });
      return;
    }
    if (_first == null) {
      setState(() {
        _first = _pin;
        _pin = '';
      });
      return;
    }
    if (_pin != _first || !isValidKidsPin(_pin)) {
      setState(() {
        _first = null;
        _pin = '';
        _error = t('kd_pin_mismatch');
      });
      return;
    }
    await KidsMode.instance.setPin(_pin);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.mode == _PinMode.check
        ? t('kd_pin_enter')
        : (_first == null ? t('kd_pin_new') : t('kd_pin_again'));

    Widget key(String label, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.all(6),
          child: Material(
            color: kKidsBlue.withValues(alpha: 0.08),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(
                width: 64,
                height: 64,
                child: Center(
                  child: Text(label,
                      style: const TextStyle(
                          fontFamily: 'Poppins', fontSize: 24, fontWeight: FontWeight.w700, color: kKidsBlue)),
                ),
              ),
            ),
          ),
        );

    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Column(
        children: [
          const Icon(Icons.lock_rounded, color: kKidsBlue),
          const SizedBox(height: 6),
          Text(title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w800, color: Colors.black87)),
          Text(t('kd_pin_parent'),
              style: const TextStyle(fontFamily: 'Poppins', fontSize: 12, color: Colors.black45)),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < 4; i++)
                Container(
                  margin: const EdgeInsets.all(7),
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < _pin.length ? kKidsBlue : Colors.black12,
                  ),
                ),
            ],
          ),
          SizedBox(
            height: 22,
            child: Text(_error ?? '',
                style: const TextStyle(fontFamily: 'Poppins', color: Colors.red, fontSize: 12.5)),
          ),
          for (final row in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
          ])
            Row(mainAxisSize: MainAxisSize.min, children: [for (final d in row) key(d, () => _digit(d))]),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              key('✕', () => Navigator.pop(context, false)),
              key('0', () => _digit('0')),
              key('⌫', () => setState(() => _pin = _pin.isEmpty ? '' : _pin.substring(0, _pin.length - 1))),
            ],
          ),
        ],
      ),
    );
  }
}

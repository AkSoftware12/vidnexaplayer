import 'package:flutter_test/flutter_test.dart';
import 'package:videoplayer/features/bt_delay/bt_delay.dart';
import 'package:videoplayer/features/bt_delay/bt_delay_ui.dart';

void main() {
  const buds = AudioRoute(kind: 'bluetooth', productName: 'Galaxy Buds2');
  const boat = AudioRoute(kind: 'bluetooth', productName: 'boAt Rockerz 450');
  const wired = AudioRoute(kind: 'wired', productName: '');
  const unnamed = AudioRoute(kind: 'bluetooth', productName: '');

  test('device key is kind + product name, case-insensitive', () {
    expect(buds.key, 'bluetooth:galaxy buds2');
    expect(const AudioRoute(kind: 'bluetooth', productName: ' GALAXY BUDS2 ').key, buds.key);
    expect(const AudioRoute(kind: 'ble', productName: 'Galaxy Buds2').key, isNot(buds.key));
    expect(AudioRoute.speaker.key, 'speaker');
  });

  test('from the native map; anything odd is the speaker', () {
    final r = AudioRoute.fromMap({'kind': 'bluetooth', 'name': 'Galaxy Buds2'});
    expect(r.key, buds.key);
    expect(AudioRoute.fromMap(null).isSpeaker, isTrue);
  });

  test('each earphone gets its own remembered value', () {
    final known = {
      buds.key: const RememberedDevice(name: 'Galaxy Buds2', delayMs: -180),
      boat.key: const RememberedDevice(name: 'boAt Rockerz 450', delayMs: 120),
    };
    expect(delayFor(buds, known), -180);
    expect(delayFor(boat, known), 120);
  });

  test('unknown device and the speaker fall back to 0', () {
    expect(delayFor(wired, const {}), 0);
    expect(delayFor(AudioRoute.speaker, const {}), 0);
    expect(delayFor(AudioRoute.speaker, {'speaker': const RememberedDevice(name: 'Speaker', delayMs: 40)}), 40);
  });

  test('names: real product name kept, otherwise "Bluetooth device N"', () {
    expect(displayNameFor(buds, const {}), 'Galaxy Buds2');
    expect(displayNameFor(unnamed, const {}), 'Bluetooth device 1');
    final one = {buds.key: const RememberedDevice(name: 'Galaxy Buds2', delayMs: 0)};
    expect(displayNameFor(unnamed, one), 'Bluetooth device 2');
    // Already known (maybe renamed by the user): keeps that name.
    final renamed = {unnamed.key: const RememberedDevice(name: 'Dad\'s earphones', delayMs: 0)};
    expect(displayNameFor(unnamed, renamed), 'Dad\'s earphones');
    expect(displayNameFor(wired, const {}), 'Wired headphones');
  });

  test('"−180 ms" message text', () {
    expect(formatDelay(-180), '−180 ms');
    expect(formatDelay(120), '+120 ms');
    expect(formatDelay(0), '0 ms');
    expect(BtStrings.keys.where((k) => !BtStrings.hasHindi(k)), isEmpty);
  });
}

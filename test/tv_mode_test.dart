import 'package:flutter_test/flutter_test.dart';
import 'package:videoplayer/ads/ad_config.dart';
import 'package:videoplayer/features/tv/tv_mode.dart';
import 'package:videoplayer/features/tv/tv_ui.dart';

void main() {
  tearDown(() => TvMode.debugIsTv = false);

  test('phone: ads allowed as before', () {
    TvMode.debugIsTv = false;
    Ads.config
      ..isPremium = false
      ..kidsMode = false;
    expect(Ads.config.adsAllowed, isTrue);
  });

  test('TV: no ads at all (AdsManager.init and consent never start)', () {
    TvMode.debugIsTv = true;
    Ads.config
      ..isPremium = false
      ..kidsMode = false;
    expect(Ads.config.adsAllowed, isFalse);
  });

  test('phone features are hidden on TV and shown on a phone', () {
    for (final f in PhoneFeature.values) {
      expect(featureAvailable(f, tv: true), isFalse, reason: '$f on TV');
      expect(featureAvailable(f, tv: false), isTrue, reason: '$f on phone');
    }
    // The list the TV spec names.
    expect(PhoneFeature.values, containsAll([
      PhoneFeature.airGesture,
      PhoneFeature.ringtoneCutter,
      PhoneFeature.statusSaver,
      PhoneFeature.statusSplitter,
      PhoneFeature.liveWallpaper,
      PhoneFeature.kidsScreenPinning,
      PhoneFeature.recapShare,
      PhoneFeature.screenshot,
      PhoneFeature.sleepDetect,
      PhoneFeature.pip,
    ]));
  });

  test('defaults to phone until the platform says otherwise', () {
    expect(TvMode.isTv, isFalse);
  });

  test('every TV string has Hindi', () {
    expect(TvStrings.keys.where((k) => !TvStrings.hasHindi(k)), isEmpty);
  });
}

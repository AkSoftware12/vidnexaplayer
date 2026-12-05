// App Open + Interstitial, Google ke official Preloader API se
// (google_mobile_ads 9.1+). Pehli Kotlin app bhi yahi Preloader use karti hai.
//
// Preloader buffer mein ad ready rakhta hai, aur jaise hi ek ad nikalte ho
// wo khud agla load karta hai. Ad memory mein hai, isliye process zinda rahe
// to net band hone par bhi dikh jata hai.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ad_config.dart';

/// Fail hue preloader ko dobara start karne ke beech kam se kam gap. Restart
/// matlab nayi ad request: pehle har foreground aur har khali pollAd par
/// restart hota tha, to no-fill mein fail hone wali requests ki line lag jaati.
const Duration _preloaderRestartGap = Duration(minutes: 2);

bool _restartTooSoon(DateTime? last) =>
    last != null && DateTime.now().difference(last) < _preloaderRestartGap;

// ============================================================================
// APP OPEN
// ============================================================================
class AppOpenManager {
  AppOpenManager._();
  static final AppOpenManager instance = AppOpenManager._();

  static const String _preloadId = 'app_open_main';
  static const String _tag = 'AppOpen';

  bool _started = false;
  bool _lastPreloadFailed = false;
  bool _splashDone = false;
  DateTime? _lastShown;
  DateTime? _lastRestart;
  DateTime? _backgroundAt;
  DateTime? _suppressUntil;
  StreamSubscription<AppState>? _sub;

  /// Naam jo aap navigator observer se set karo (excluded screens ke liye).
  String? currentScreen;

  AdConfig get _c => Ads.config;

  Future<void> start() async {
    if (_started || !_c.adsAllowed || !_c.appOpenEnabled) return;
    _started = true;
    _lastPreloadFailed = false;
    Ads.log(_tag, 'Preloader start (buffer=${_c.appOpenBufferSize})');
    try {
      await AppOpenAdPreloader.start(
        preloadId: _preloadId,
        preloadConfiguration: PreloadConfiguration(
          adUnitId: _c.appOpenUnitId,
          request: Ads.request(),
          bufferSize: _c.appOpenBufferSize,
        ),
        callback: PreloadCallback(
          onAdPreloaded: (_, __) {
            _lastPreloadFailed = false;
            Ads.log(_tag, 'Ad ready in buffer');
          },
          onAdsExhausted: (_) => Ads.log(_tag, 'Buffer khali'),
          onAdFailedToPreload: (_, e) {
            _lastPreloadFailed = true;
            Ads.log(_tag, 'Preload failed: ${e.message}');
          },
        ),
      );
    } catch (e) {
      _started = false;
      Ads.log(_tag, 'Preloader start error: $e');
    }
  }

  /// Premium: preloader band, taaki background mein koi ad request na jaye.
  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    try {
      await AppOpenAdPreloader.destroy(_preloadId);
    } catch (_) {}
  }

  /// "Open with" se video aaya: is foreground par App Open nahi.
  ///
  /// A time window rather than a one-shot flag because the foreground event
  /// and the intent reach Dart in either order — Android delivers onNewIntent
  /// after onStart for a stopped activity — and [show] only checks after it
  /// has waited for `resumed`, by which point both have arrived.
  void suppressForExternalOpen() {
    _suppressUntil = DateTime.now().add(const Duration(seconds: 5));
  }

  /// Preload fail hua tha (jaise offline) aur buffer khali hai -> dobara start.
  Future<void> _restartIfNeeded() async {
    if (!_started) return start();
    if (!_lastPreloadFailed || _restartTooSoon(_lastRestart)) return;
    if (await AppOpenAdPreloader.isAdAvailable(_preloadId)) return;
    _lastRestart = DateTime.now();
    Ads.log(_tag, 'Preloader restart');
    try {
      await AppOpenAdPreloader.destroy(_preloadId);
    } catch (_) {}
    _started = false;
    await start();
  }

  /// Screens that never get an App Open ad, whatever the remote config
  /// says: the Monthly Recap is ad-free.
  static const Set<String> _alwaysExcluded = {'RecapScreen', 'RecapListScreen'};

  bool _excludedScreen(String? screen) =>
      screen != null && (_alwaysExcluded.contains(screen) || _c.appOpenExcludedScreens.contains(screen));

  /// Background -> foreground par App Open dikhana.
  void listenAppForeground() {
    _sub ??= AppStateEventNotifier.appStateStream.listen((state) {
      if (state == AppState.background) {
        _backgroundAt = DateTime.now();
        return;
      }
      if (state != AppState.foreground) return;
      final backgroundAt = _backgroundAt;
      _backgroundAt = null;
      // Offline mein fail hue preloaders/pools net aane ke baad yahan se phir
      // chalu honge (backoff/throttle ke andar). Rewarded nahi: wo sirf unlock
      // prompt par load hota hai.
      unawaited(InterstitialManager.instance.refresh());
      for (final hook in Ads.foregroundHooks) {
        hook();
      }
      if (!_splashDone) return; // splash khud dikhayega
      if (Ads.skipNextResume) {
        Ads.skipNextResume = false;
        return;
      }
      // A quick switch to another app and back isn't a real "return".
      if (backgroundAt == null ||
          DateTime.now().difference(backgroundAt).inSeconds < _c.appOpenMinBackgroundSec) {
        Ads.log(_tag, 'Background too short');
        return;
      }
      show(onDone: () {});
    });
    AppStateEventNotifier.startListening();
  }

  /// Splash se: `fromSplash: true`. onDone hamesha ek hi baar chalta hai.
  Future<void> show({bool fromSplash = false, required VoidCallback onDone}) async {
    var finished = false;
    void finish() {
      if (finished) return;
      finished = true;
      if (fromSplash) _splashDone = true;
      onDone();
    }

    if (!_c.adsAllowed || !_c.appOpenEnabled || Ads.fullscreenShowing) return finish();

    // audio_service can boot this isolate with no Activity (push with the app
    // closed). The plugin's show() then just logs "activity was not bound" and
    // never calls back, so the splash would wait forever. The foreground event
    // itself arrives on onStart, a moment before Flutter reports `resumed`,
    // hence the short wait rather than an immediate check.
    if (!await _waitForResumed()) {
      Ads.log(_tag, 'No foreground activity (${WidgetsBinding.instance.lifecycleState})');
      return finish();
    }

    if (!fromSplash) {
      final now = DateTime.now();
      if (_suppressUntil != null && now.isBefore(_suppressUntil!)) {
        Ads.log(_tag, 'Opened from another app');
        return finish();
      }
      if (_excludedScreen(currentScreen)) {
        Ads.log(_tag, 'Excluded screen: $currentScreen');
        return finish();
      }
      if (_lastShown != null &&
          now.difference(_lastShown!).inSeconds < _c.appOpenCooldownSec) {
        Ads.log(_tag, 'Cooldown');
        return finish();
      }
      if (Ads.lastFullscreenAt != null &&
          now.difference(Ads.lastFullscreenAt!).inSeconds < 5) {
        Ads.log(_tag, '5s hard gap');
        return finish();
      }
    }

    AppOpenAd? ad;
    try {
      if (!await AppOpenAdPreloader.isAdAvailable(_preloadId)) {
        // Splash par thoda ruk ke dekho, shayad abhi load ho raha ho
        if (fromSplash && _started && !_lastPreloadFailed) {
          final deadline = DateTime.now().add(Duration(milliseconds: _c.splashWaitMs));
          while (DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 250));
            if (await AppOpenAdPreloader.isAdAvailable(_preloadId)) break;
          }
        }
      }
      ad = await AppOpenAdPreloader.pollAd(_preloadId);
    } catch (e) {
      Ads.log(_tag, 'pollAd error: $e');
    }

    if (ad == null) {
      Ads.log(_tag, 'Koi ad ready nahi');
      unawaited(_restartIfNeeded());
      return finish();
    }

    _attachAndShow(ad, finish);
  }

  void _attachAndShow(AppOpenAd ad, VoidCallback finish) {
    Ads.fullscreenShowing = true;
    // Backstop for a show() that never appears (the Activity went away
    // meanwhile): without it the splash and fullscreenShowing stay stuck.
    final showTimeout = Timer(const Duration(seconds: 5), () {
      Ads.log(_tag, 'Never appeared, giving up');
      Ads.fullscreenShowing = false;
      ad.dispose();
      finish();
    });
    ad.fullScreenContentCallback = FullScreenContentCallback<AppOpenAd>(
      onAdShowedFullScreenContent: (_) {
        showTimeout.cancel();
        _lastShown = DateTime.now();
        Ads.lastFullscreenAt = _lastShown;
        Ads.log(_tag, 'Shown');
      },
      onAdClicked: (_) => Ads.skipNextResume = true,
      onAdDismissedFullScreenContent: (a) {
        showTimeout.cancel();
        Ads.fullscreenShowing = false;
        Ads.lastFullscreenAt = DateTime.now();
        a.dispose();
        finish();
      },
      onAdFailedToShowFullScreenContent: (a, e) {
        showTimeout.cancel();
        Ads.fullscreenShowing = false;
        Ads.log(_tag, 'Show failed: ${e.message}');
        a.dispose();
        finish();
      },
    );
    ad.show();
  }

  static Future<bool> _waitForResumed() async {
    bool resumed() => WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    for (var i = 0; i < 15 && !resumed(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return resumed();
  }

  /// Splash nahi hai to ise call karo, taaki foreground wala ad chalu ho jaye.
  void markSplashDone() => _splashDone = true;
}

// ============================================================================
// INTERSTITIAL
// ============================================================================
class InterstitialManager {
  InterstitialManager._();
  static final InterstitialManager instance = InterstitialManager._();

  static const String _preloadId = 'interstitial_main';
  static const String _tag = 'Interstitial';

  bool _started = false;
  bool _lastPreloadFailed = false;
  int _actionCount = 0;
  int _shownThisSession = 0;
  DateTime? _lastShown;
  DateTime? _lastRestart;

  AdConfig get _c => Ads.config;

  Future<void> start() async {
    if (_started || !_c.adsAllowed || !_c.interstitialEnabled) return;
    _started = true;
    _lastPreloadFailed = false;
    Ads.log(_tag, 'Preloader start (buffer=${_c.interstitialBufferSize})');
    try {
      await InterstitialAdPreloader.start(
        preloadId: _preloadId,
        preloadConfiguration: PreloadConfiguration(
          adUnitId: _c.interstitialUnitId,
          request: Ads.request(),
          bufferSize: _c.interstitialBufferSize,
        ),
        callback: PreloadCallback(
          onAdPreloaded: (_, __) {
            _lastPreloadFailed = false;
            Ads.log(_tag, 'Ad ready in buffer');
          },
          onAdFailedToPreload: (_, e) {
            _lastPreloadFailed = true;
            Ads.log(_tag, 'Preload failed: ${e.message}');
          },
        ),
      );
    } catch (e) {
      _started = false;
      Ads.log(_tag, 'Preloader start error: $e');
    }
  }

  Future<void> _restartIfNeeded() async {
    if (!_started) return start();
    if (!_lastPreloadFailed || _restartTooSoon(_lastRestart)) return;
    if (await InterstitialAdPreloader.isAdAvailable(_preloadId)) return;
    _lastRestart = DateTime.now();
    try {
      await InterstitialAdPreloader.destroy(_preloadId);
    } catch (_) {}
    _started = false;
    await start();
  }

  /// Kisi action par call karo (screen kholna, video band karna, etc.).
  /// Rules pass hue aur ad ready hai to dikhayega; warna turant onDone.
  /// [force] = rules ignore (sirf premium/enabled check).
  /// [ignoreActionCount] = "har 3rd action" wala rule chhodo; time gaps aur
  /// session cap lagu rahenge. "Open with" video se back karke app mein aana
  /// wahi pehla moment hai jab ad dikh sakta hai.
  Future<void> showIfEligible({
    required VoidCallback onDone,
    bool force = false,
    bool ignoreActionCount = false,
  }) async {
    var finished = false;
    void finish() {
      if (finished) return;
      finished = true;
      onDone();
    }

    if (!_c.adsAllowed || !_c.interstitialEnabled || Ads.fullscreenShowing) return finish();

    if (!force) {
      _actionCount++;
      final now = DateTime.now();
      if (!ignoreActionCount && _actionCount < _c.interstitialScreenIntervalCount) {
        Ads.log(_tag, 'Action $_actionCount/${_c.interstitialScreenIntervalCount}');
        return finish();
      }
      if (_lastShown != null &&
          now.difference(_lastShown!).inSeconds < _c.interstitialIntervalSec) {
        Ads.log(_tag, 'Interval');
        return finish();
      }
      if (Ads.lastFullscreenAt != null &&
          now.difference(Ads.lastFullscreenAt!).inSeconds < _c.fullscreenHardCooldownSec) {
        Ads.log(_tag, 'Hard cooldown');
        return finish();
      }
      if (_c.interstitialSessionCap > 0 && _shownThisSession >= _c.interstitialSessionCap) {
        Ads.log(_tag, 'Session cap');
        return finish();
      }
    }

    InterstitialAd? ad;
    try {
      ad = await InterstitialAdPreloader.pollAd(_preloadId);
    } catch (e) {
      Ads.log(_tag, 'pollAd error: $e');
    }
    if (ad == null) {
      unawaited(_restartIfNeeded());
      return finish();
    }

    Ads.fullscreenShowing = true;
    ad.fullScreenContentCallback = FullScreenContentCallback<InterstitialAd>(
      onAdShowedFullScreenContent: (_) {
        _lastShown = DateTime.now();
        Ads.lastFullscreenAt = _lastShown;
        _actionCount = 0;
        _shownThisSession++;
      },
      onAdClicked: (_) => Ads.skipNextResume = true,
      onAdDismissedFullScreenContent: (a) {
        Ads.fullscreenShowing = false;
        Ads.lastFullscreenAt = DateTime.now();
        a.dispose();
        finish();
      },
      onAdFailedToShowFullScreenContent: (a, e) {
        Ads.fullscreenShowing = false;
        a.dispose();
        finish();
      },
    );
    ad.show();
  }

  /// Net wapas aane par / app foreground par call kar sakte ho.
  Future<void> refresh() => _restartIfNeeded();

  /// Premium: preloader band, taaki background mein koi ad request na jaye.
  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    try {
      await InterstitialAdPreloader.destroy(_preloadId);
    } catch (_) {}
  }
}

// ============================================================================
// REWARDED (feature unlock: Enhance, Filters, ...)
// ============================================================================
//
// Preloader nahi, seedha RewardedAd.load: ad tabhi maanga jaata hai jab
// unlock prompt khulta hai. Pehle har session mein startup par ek rewarded
// load hota tha jo zyada tar kabhi nahi dikhta, aur Preloader dikhne ke baad
// agla khud load kar leta tha, jabki 30 min ke unlock window mein uski
// zaroorat nahi padti.
class RewardedManager {
  RewardedManager._();
  static final RewardedManager instance = RewardedManager._();

  static const String _tag = 'Rewarded';

  /// Rewarded ads 1 ghante baad expire ho jaate hain.
  static const Duration _expiry = Duration(minutes: 55);

  /// Load fail hone ke baad itni der nayi request nahi.
  static const Duration _failPause = Duration(seconds: 30);

  RewardedAd? _ad;
  DateTime? _loadedAt;
  bool _loading = false;
  DateTime? _blockedUntil;

  /// Prompt ka "Watch ad" button isko sunta hai.
  /// null = load ho raha hai, true = ready, false = abhi nahi mila.
  final ValueNotifier<bool?> availability = ValueNotifier<bool?>(null);

  AdConfig get _c => Ads.config;

  void _dropExpired() {
    final at = _loadedAt;
    if (_ad != null && at != null && DateTime.now().difference(at) > _expiry) {
      _ad!.dispose();
      _ad = null;
      _loadedAt = null;
    }
  }

  /// Unlock prompt khulte hi call karo. Ek hi ad load karta hai (pehle se ready
  /// ho ya load chal raha ho to kuch nahi).
  void prepare() {
    if (!_c.adsAllowed || !_c.rewardedEnabled || !Ads.sdkReady) {
      availability.value = false;
      return;
    }
    _dropExpired();
    if (_ad != null) {
      availability.value = true;
      return;
    }
    if (_loading) return;
    final blocked = _blockedUntil;
    if (blocked != null && DateTime.now().isBefore(blocked)) {
      availability.value = false;
      return;
    }
    _loading = true;
    availability.value = null;
    Ads.log(_tag, 'Load');
    RewardedAd.load(
      adUnitId: _c.rewardedUnitId,
      request: Ads.request(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _loading = false;
          // Premium bought while it loaded.
          if (!_c.adsAllowed) {
            ad.dispose();
            return;
          }
          _ad = ad;
          _loadedAt = DateTime.now();
          _blockedUntil = null;
          availability.value = true;
        },
        onAdFailedToLoad: (e) {
          _loading = false;
          _blockedUntil = DateTime.now().add(_failPause);
          Ads.log(_tag, 'Load failed: ${e.message}');
          availability.value = false;
        },
      ),
    );
  }

  /// Premium: rakha hua ad hatao.
  Future<void> stop() async {
    _ad?.dispose();
    _ad = null;
    _loadedAt = null;
    availability.value = null;
  }

  /// "Watch ad" button enable karne ke liye.
  Future<bool> isReady() async {
    if (!_c.adsAllowed) return true;
    _dropExpired();
    return _ad != null;
  }

  /// Ad dikhata hai. true = user ne poora dekha, feature unlock karo.
  /// Premium user ke liye seedha true (bina ad ke unlock).
  /// false = ad ready nahi tha / beech mein band kiya -> "Ad abhi available nahi" dikhao.
  Future<bool> show() async {
    if (!_c.adsAllowed) return true;
    if (!_c.rewardedEnabled || Ads.fullscreenShowing) return false;

    _dropExpired();
    final ad = _ad;
    if (ad == null) {
      prepare();
      return false;
    }
    // Agla ad yahan load nahi hota: agli baar prompt khulne par.
    _ad = null;
    _loadedAt = null;
    availability.value = null;

    final result = Completer<bool>();
    var earned = false;
    Ads.fullscreenShowing = true;
    ad.fullScreenContentCallback = FullScreenContentCallback<RewardedAd>(
      onAdShowedFullScreenContent: (_) => Ads.lastFullscreenAt = DateTime.now(),
      onAdClicked: (_) => Ads.skipNextResume = true,
      onAdDismissedFullScreenContent: (a) {
        Ads.fullscreenShowing = false;
        Ads.lastFullscreenAt = DateTime.now();
        a.dispose();
        if (!result.isCompleted) result.complete(earned);
      },
      onAdFailedToShowFullScreenContent: (a, e) {
        Ads.fullscreenShowing = false;
        Ads.log(_tag, 'Show failed: ${e.message}');
        a.dispose();
        if (!result.isCompleted) result.complete(false);
      },
    );
    await ad.show(onUserEarnedReward: (_, __) => earned = true);
    return result.future;
  }
}

/// Ek line mein foreground par fullscreen preloaders ko jagane ke liye.
/// Rewarded yahan nahi: wo sirf unlock prompt par load hota hai.
Future<void> refreshFullscreenPreloaders() async {
  await AppOpenManager.instance._restartIfNeeded();
  await InterstitialManager.instance.refresh();
}

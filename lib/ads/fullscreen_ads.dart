// App Open + Interstitial + Rewarded.
//
// WHY NOT THE PRELOADER ANY MORE
// The Preloader API kept one ad loaded at all times and loaded the next one
// the moment an ad was taken. With this app's caps (interstitial every 3rd
// action, 150s apart, 6 per session; App Open skipped on the player, after
// gallery/billing hand-offs, on quick switches) most of those ads were never
// allowed to show: the console showed interstitial show rate 18.8% and App
// Open 29.2%, i.e. 3–5 matched ads per impression.
//
// Now each format holds at most ONE ad, loaded only when a show is likely:
//  * Interstitial: after the action that comes just before an eligible one,
//    and only once the time gaps are nearly over (or when a video was opened
//    from another app, whose exit is a guaranteed break).
//  * App Open: once for the splash, then only when the app goes to the
//    background in a state whose return will actually show it.
// Nothing reloads straight after a show. Failed loads back off (30s, 60s, …
// up to 10 min) and retry only at the next natural trigger, never on a timer
// — retrying a no-fill quickly only adds unmatched requests.

import 'dart:async';

import 'package:flutter/gestures.dart' show GestureBinding;
import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ad_config.dart';
import 'ad_stats.dart';

// ---------------------------------------------------------------------------
// Tap-safe pause before an interstitial / rewarded ad.
//
// Both used to show on the same frame as the tap that triggered them (a list
// item, the player's back button, "Watch ad" closing its sheet). A double tap,
// or a finger still on the glass, then landed on the ad: interstitial CTR 15%
// and rewarded 16.7% are accidental-click numbers. Before showing we now wait
// until no pointer is down and the screen has been untouched for [_quietFor],
// never less than [_minPause] (lets a route/sheet transition settle) and never
// more than [_maxPause] (the flow must not stall).
// ---------------------------------------------------------------------------
const Duration _minPause = Duration(milliseconds: 600);
const Duration _quietFor = Duration(milliseconds: 400);
const Duration _maxPause = Duration(milliseconds: 2000);

int _pointersDown = 0;
DateTime _lastPointerAt = DateTime.fromMillisecondsSinceEpoch(0);
bool _pointerTrackerOn = false;

void _trackPointers() {
  if (_pointerTrackerOn) return;
  _pointerTrackerOn = true;
  GestureBinding.instance.pointerRouter.addGlobalRoute((PointerEvent e) {
    _lastPointerAt = DateTime.now();
    if (e is PointerDownEvent) _pointersDown++;
    if (e is PointerUpEvent || e is PointerCancelEvent) {
      _pointersDown = _pointersDown > 0 ? _pointersDown - 1 : 0;
    }
  });
}

Future<void> _tapSafePause() async {
  _trackPointers();
  final start = DateTime.now();
  await Future<void>.delayed(_minPause);
  while (DateTime.now().difference(start) < _maxPause) {
    final quiet = _pointersDown == 0 &&
        DateTime.now().difference(_lastPointerAt) >= _quietFor;
    if (quiet) return;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

// ---------------------------------------------------------------------------
// One-ad holder: load guard, expiry, failure backoff.
// ---------------------------------------------------------------------------
class _SingleAd<T extends AdWithoutView> {
  _SingleAd(this.tag, this.expiry);

  final String tag;
  final Duration expiry;

  T? _ad;
  DateTime? _loadedAt;
  bool loading = false;
  int _failStreak = 0;
  DateTime? _blockedUntil;

  static const Duration _baseBackoff = Duration(seconds: 30);
  static const Duration _maxBackoff = Duration(minutes: 10);

  void _dropExpired() {
    final at = _loadedAt;
    if (_ad != null && at != null && DateTime.now().difference(at) > expiry) {
      Ads.log(tag, 'Expired unshown, dropped');
      _ad!.dispose();
      _ad = null;
      _loadedAt = null;
    }
  }

  bool get hasAd {
    _dropExpired();
    return _ad != null;
  }

  bool get _blocked {
    final b = _blockedUntil;
    return b != null && DateTime.now().isBefore(b);
  }

  /// True when a new request may go out right now.
  bool get canLoad => !loading && !hasAd && !_blocked;

  /// Marks a request as started. Call only after [canLoad].
  void beginLoad() {
    loading = true;
    AdStats.request(tag);
    Ads.log(tag, 'Load');
  }

  void onLoaded(T ad) {
    loading = false;
    _failStreak = 0;
    _blockedUntil = null;
    AdStats.loaded(tag, ad);
    if (!Ads.config.adsAllowed) {
      ad.dispose(); // premium bought while it loaded
      return;
    }
    _ad = ad;
    _loadedAt = DateTime.now();
  }

  void onFailed(LoadAdError e) {
    loading = false;
    _failStreak++;
    AdStats.failed(tag, e);
    var wait = _baseBackoff * (1 << (_failStreak - 1).clamp(0, 10));
    if (wait > _maxBackoff) wait = _maxBackoff;
    _blockedUntil = DateTime.now().add(wait);
    Ads.log(tag, 'Load failed #$_failStreak (code ${e.code}), '
        'no request for ${wait.inSeconds}s');
  }

  /// Hands the ad to the caller, who then owns (and disposes) it.
  T? take() {
    _dropExpired();
    final ad = _ad;
    _ad = null;
    _loadedAt = null;
    return ad;
  }

  void clear() {
    _ad?.dispose();
    _ad = null;
    _loadedAt = null;
  }
}

// ============================================================================
// APP OPEN
// ============================================================================
class AppOpenManager {
  AppOpenManager._();
  static final AppOpenManager instance = AppOpenManager._();

  static const String _tag = 'AppOpen';

  final _SingleAd<AppOpenAd> _slot = _SingleAd<AppOpenAd>(_tag, const Duration(hours: 4));

  bool _started = false;
  bool _splashDone = false;
  DateTime? _lastShown;

  /// When an App Open ad last showed (null: not this run). The launch
  /// Premium popup never follows one.
  DateTime? get lastShownAt => _lastShown;
  DateTime? _backgroundAt;
  DateTime? _suppressUntil;
  StreamSubscription<AppState>? _sub;

  /// Naam jo aap navigator observer se set karo (excluded screens ke liye).
  String? currentScreen;

  AdConfig get _c => Ads.config;

  bool get _enabled => _c.adsAllowed && _c.appOpenEnabled;

  /// Enables App Open. Before the splash has run, this loads the one ad the
  /// splash will try to show; afterwards nothing loads until the app next
  /// goes to the background.
  Future<void> start() async {
    if (_started || !_enabled) return;
    _started = true;
    Ads.log(_tag, 'Started');
    if (!_splashDone) _load();
  }

  /// Premium: drop the held ad, and stop loading.
  Future<void> stop() async {
    _started = false;
    _slot.clear();
  }

  void _load() {
    if (!_started || !_enabled || !Ads.sdkReady || !_slot.canLoad) return;
    _slot.beginLoad();
    AppOpenAd.load(
      adUnitId: _c.appOpenUnitId,
      request: Ads.request(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: _slot.onLoaded,
        onAdFailedToLoad: _slot.onFailed,
      ),
    );
  }

  /// "Open with" se video aaya: is foreground par App Open nahi.
  ///
  /// A time window rather than a one-shot flag because the foreground event
  /// and the intent reach Dart in either order — Android delivers onNewIntent
  /// after onStart for a stopped activity — and [show] only checks after it
  /// has waited for `resumed`, by which point both have arrived.
  void suppressForExternalOpen() {
    _suppressUntil = DateTime.now().add(const Duration(seconds: 5));
    // Backing out of that video is a guaranteed break: worth one interstitial.
    InterstitialManager.instance.expectBreak();
  }

  /// Screens that never get an App Open ad, whatever the remote config
  /// says: the Monthly Recap is ad-free.
  static const Set<String> _alwaysExcluded = {'RecapScreen', 'RecapListScreen'};

  bool _excludedScreen(String? screen) =>
      screen != null && (_alwaysExcluded.contains(screen) || _c.appOpenExcludedScreens.contains(screen));

  /// Would the next return to the foreground be allowed to show an ad?
  /// Checked when the app goes to the background, so that no ad is loaded
  /// for a return that is going to be skipped anyway.
  bool get _nextReturnCanShow =>
      _splashDone &&
      !Ads.skipNextResume &&
      !Ads.fullscreenShowing &&
      !(_excludedScreen(currentScreen));

  /// Background -> foreground par App Open dikhana.
  void listenAppForeground() {
    _sub ??= AppStateEventNotifier.appStateStream.listen((state) {
      if (state == AppState.background) {
        _backgroundAt = DateTime.now();
        if (_nextReturnCanShow) {
          _load();
        } else {
          final why = !_splashDone
              ? 'splash not done'
              : Ads.skipNextResume
                  ? 'hand-off/ad click'
                  : Ads.fullscreenShowing
                      ? 'fullscreen ad showing'
                      : 'excluded screen $currentScreen';
          Ads.log(_tag, 'Background: return will be skipped ($why), no load');
        }
        return;
      }
      if (state != AppState.foreground) return;
      final backgroundAt = _backgroundAt;
      _backgroundAt = null;
      // Offline mein fail hue loads/pools net aane ke baad yahan se phir
      // chalu honge (backoff ke andar). Rewarded nahi: wo sirf unlock
      // prompt par load hota hai.
      InterstitialManager.instance.refresh();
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

    if (!_enabled || Ads.fullscreenShowing) return finish();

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

    // Splash only: the cold-start load may still be in flight. On a normal
    // return we never wait — an ad that pops up after the user has started
    // interacting is exactly the kind that gets accounts limited.
    if (fromSplash && !_slot.hasAd && _slot.loading) {
      final deadline = DateTime.now().add(Duration(milliseconds: _c.splashWaitMs));
      while (DateTime.now().isBefore(deadline) && _slot.loading) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }

    final ad = _slot.take();
    if (ad == null) {
      Ads.log(_tag, 'Koi ad ready nahi');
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
      onAdImpression: (_) => AdStats.impression(_tag),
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

  static const String _tag = 'Interstitial';

  /// Start loading this long before the time gaps run out (average load
  /// latency is ~2.6s, so this leaves ample room).
  static const Duration _leadTime = Duration(seconds: 20);

  final _SingleAd<InterstitialAd> _slot =
      _SingleAd<InterstitialAd>(_tag, const Duration(minutes: 55));

  bool _started = false;
  bool _expectBreak = false;
  int _actionCount = 0;
  int _shownThisSession = 0;
  DateTime? _lastShown;
  Timer? _prefetchTimer;

  AdConfig get _c => Ads.config;

  bool get _enabled => _c.adsAllowed && _c.interstitialEnabled;

  Future<void> start() async {
    if (_started || !_enabled) return;
    _started = true;
    Ads.log(_tag, 'Started');
    _maybePrefetch();
  }

  /// A show is coming regardless of the action count (a video opened from
  /// another app: backing out of it is the first moment an ad can show).
  void expectBreak() {
    _expectBreak = true;
    _maybePrefetch();
  }

  /// Time until both gaps (interval since our last show, hard gap since any
  /// full-screen ad) are over. Zero when already over.
  Duration _timeUntilGapsOver() {
    final now = DateTime.now();
    var left = Duration.zero;
    final last = _lastShown;
    if (last != null) {
      final d = last.add(Duration(seconds: _c.interstitialIntervalSec)).difference(now);
      if (d > left) left = d;
    }
    final any = Ads.lastFullscreenAt;
    if (any != null) {
      final d = any.add(Duration(seconds: _c.fullscreenHardCooldownSec)).difference(now);
      if (d > left) left = d;
    }
    return left;
  }

  /// Loads the one ad only if the next action could actually show it.
  void _maybePrefetch() {
    _prefetchTimer?.cancel();
    if (!_started || !_enabled || !Ads.sdkReady) return;
    if (_c.interstitialSessionCap > 0 && _shownThisSession >= _c.interstitialSessionCap) {
      return; // no more shows this session: nothing to load for
    }
    final nextActionCounts =
        _expectBreak || _actionCount + 1 >= _c.interstitialScreenIntervalCount;
    if (!nextActionCounts) return;
    final left = _timeUntilGapsOver();
    if (left > _leadTime) {
      // Come back when the gap is nearly over rather than loading an ad
      // that would sit (and possibly expire) behind the cooldown.
      _prefetchTimer = Timer(left - _leadTime, _maybePrefetch);
      return;
    }
    _load();
  }

  void _load() {
    if (!_slot.canLoad) return;
    _slot.beginLoad();
    InterstitialAd.load(
      adUnitId: _c.interstitialUnitId,
      request: Ads.request(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: _slot.onLoaded,
        onAdFailedToLoad: _slot.onFailed,
      ),
    );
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

    if (!_enabled || Ads.fullscreenShowing) return finish();

    if (!force) {
      _actionCount++;
      final now = DateTime.now();
      String? blockedBy;
      if (!ignoreActionCount && _actionCount < _c.interstitialScreenIntervalCount) {
        blockedBy = 'Action $_actionCount/${_c.interstitialScreenIntervalCount}';
      } else if (_lastShown != null &&
          now.difference(_lastShown!).inSeconds < _c.interstitialIntervalSec) {
        blockedBy = 'Interval';
      } else if (Ads.lastFullscreenAt != null &&
          now.difference(Ads.lastFullscreenAt!).inSeconds < _c.fullscreenHardCooldownSec) {
        blockedBy = 'Hard cooldown';
      } else if (_c.interstitialSessionCap > 0 &&
          _shownThisSession >= _c.interstitialSessionCap) {
        blockedBy = 'Session cap';
      }
      if (blockedBy != null) {
        Ads.log(_tag, blockedBy);
        _maybePrefetch(); // this action may have made the next one eligible
        return finish();
      }
    }

    final ad = _slot.take();
    if (ad == null) {
      // Eligible but nothing loaded (first eligible action, or a failed
      // load). Load now for the next action; never make this one wait.
      Ads.log(_tag, 'Eligible but no ad ready');
      _maybePrefetch();
      return finish();
    }

    // Claim the slot first so App Open can't slip in during the pause.
    Ads.fullscreenShowing = true;
    await _tapSafePause();
    if (!_c.adsAllowed) {
      Ads.fullscreenShowing = false;
      ad.dispose();
      return finish();
    }

    ad.fullScreenContentCallback = FullScreenContentCallback<InterstitialAd>(
      onAdShowedFullScreenContent: (_) {
        _lastShown = DateTime.now();
        Ads.lastFullscreenAt = _lastShown;
        _actionCount = 0;
        _expectBreak = false;
        _shownThisSession++;
      },
      onAdImpression: (_) => AdStats.impression(_tag),
      onAdClicked: (_) => Ads.skipNextResume = true,
      onAdDismissedFullScreenContent: (a) {
        Ads.fullscreenShowing = false;
        Ads.lastFullscreenAt = DateTime.now();
        a.dispose();
        finish();
        // No reload here: the next ad loads when the next show is near.
      },
      onAdFailedToShowFullScreenContent: (a, e) {
        Ads.fullscreenShowing = false;
        Ads.log(_tag, 'Show failed: ${e.message}');
        a.dispose();
        finish();
      },
    );
    ad.show();
  }

  /// App foreground / net wapas: expired ad hatao, zarurat ho to load.
  void refresh() => _maybePrefetch();

  /// Premium: held ad hatao, koi request nahi.
  Future<void> stop() async {
    _started = false;
    _prefetchTimer?.cancel();
    _slot.clear();
  }
}

// ============================================================================
// REWARDED (feature unlock: Enhance, Filters, ...)
// ============================================================================
//
// Seedha RewardedAd.load: ad tabhi maanga jaata hai jab unlock prompt khulta
// hai, aur dikhne ke baad agla yahan load nahi hota (30 min ke unlock window
// mein uski zaroorat nahi padti).
class RewardedManager {
  RewardedManager._();
  static final RewardedManager instance = RewardedManager._();

  static const String _tag = 'Rewarded';

  final _SingleAd<RewardedAd> _slot = _SingleAd<RewardedAd>(_tag, const Duration(minutes: 55));

  /// Prompt ka "Watch ad" button isko sunta hai.
  /// null = load ho raha hai, true = ready, false = abhi nahi mila.
  final ValueNotifier<bool?> availability = ValueNotifier<bool?>(null);

  AdConfig get _c => Ads.config;

  /// Unlock prompt khulte hi call karo. Ek hi ad load karta hai (pehle se ready
  /// ho ya load chal raha ho to kuch nahi).
  void prepare() {
    if (!_c.adsAllowed || !_c.rewardedEnabled || !Ads.sdkReady) {
      availability.value = false;
      return;
    }
    if (_slot.hasAd) {
      availability.value = true;
      return;
    }
    if (_slot.loading) return;
    if (!_slot.canLoad) {
      availability.value = false; // backing off after a failure
      return;
    }
    _slot.beginLoad();
    availability.value = null;
    RewardedAd.load(
      adUnitId: _c.rewardedUnitId,
      request: Ads.request(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _slot.onLoaded(ad);
          availability.value = _slot.hasAd;
        },
        onAdFailedToLoad: (e) {
          _slot.onFailed(e);
          availability.value = false;
        },
      ),
    );
  }

  /// Premium: rakha hua ad hatao.
  Future<void> stop() async {
    _slot.clear();
    availability.value = null;
  }

  /// "Watch ad" button enable karne ke liye.
  Future<bool> isReady() async {
    if (!_c.adsAllowed) return true;
    return _slot.hasAd;
  }

  /// Ad dikhata hai. true = user ne poora dekha, feature unlock karo.
  /// Premium user ke liye seedha true (bina ad ke unlock).
  /// false = ad ready nahi tha / beech mein band kiya -> "Ad abhi available nahi" dikhao.
  Future<bool> show() async {
    if (!_c.adsAllowed) return true;
    if (!_c.rewardedEnabled || Ads.fullscreenShowing) return false;

    final ad = _slot.take();
    if (ad == null) {
      prepare();
      return false;
    }
    availability.value = null;

    final result = Completer<bool>();
    var earned = false;
    Ads.fullscreenShowing = true;
    // "Watch ad" closes its sheet and calls us on the same tap.
    await _tapSafePause();
    ad.fullScreenContentCallback = FullScreenContentCallback<RewardedAd>(
      onAdShowedFullScreenContent: (_) => Ads.lastFullscreenAt = DateTime.now(),
      onAdImpression: (_) => AdStats.impression(_tag),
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

/// Foreground par fullscreen ads ko jagane ke liye (expired hatao, zarurat
/// ho to load). Rewarded yahan nahi: wo sirf unlock prompt par load hota hai.
Future<void> refreshFullscreenPreloaders() async {
  InterstitialManager.instance.refresh();
}

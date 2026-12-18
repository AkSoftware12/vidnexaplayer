// Ek jagah se saare ads shuru karna: consent (UMP) -> SDK init -> preloaders + pools.
//
// Use:
//   Splash screen ke initState mein:
//     await AdsManager.init();          // consent + SDK + preload
//     AppOpenManager.instance.show(fromSplash: true, onDone: goHome);

import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ad_config.dart';
import 'fullscreen_ads.dart';
import 'view_ad_pools.dart';

// So screens can pick a native size without importing the SDK themselves.
export 'package:google_mobile_ads/google_mobile_ads.dart' show TemplateType;

export 'ad_config.dart';
export 'ad_stats.dart';
export 'ad_widgets.dart';
export 'fullscreen_ads.dart';
export 'view_ad_pools.dart';

class AdsManager {
  AdsManager._();

  static bool _initialized = false;
  static Completer<void>? _initCompleter;
  static bool _foregroundHooked = false;

  /// App Open preloader abhi start nahi hua kyunki app "Open with" se seedha
  /// video par khuli thi. [AdRouteObserver] player band hone par start karta hai.
  static bool _appOpenDeferred = false;

  /// Kai baar call karna safe hai.
  /// [remoteConfig] = Firebase Remote Config se aaya JSON (optional).
  /// [deferAppOpen] = app "Open with" se video chalane ke liye khuli: splash
  /// par App Open dikhna nahi hai, to abhi load bhi mat karo. Aksar user video
  /// dekh ke app band kar deta hai, aur wo ad bekaar jaata.
  static Future<void> init({
    Map<String, dynamic>? remoteConfig,
    bool deferAppOpen = false,
  }) {
    if (_initCompleter != null) return _initCompleter!.future;
    _appOpenDeferred = deferAppOpen;
    final completer = Completer<void>();
    _initCompleter = completer;
    _doInit(remoteConfig).whenComplete(completer.complete);
    return completer.future;
  }

  static Future<void> _doInit(Map<String, dynamic>? remoteConfig) async {
    if (remoteConfig != null) Ads.config.updateFromJson(remoteConfig);
    if (!Ads.config.adsAllowed) {
      Ads.log('Manager', 'Premium user: ads off');
      return;
    }

    // 0) Wait for a real Activity.
    //
    // audio_service starts this same engine — main(), splash and all — from
    // its MediaBrowserService when the system binds to it with the app
    // closed (media controls, Bluetooth). With no Activity, the consent
    // update fails ("called before plugin has been registered to an
    // activity"), the code below took that as "no consent" and ads stayed
    // off for the whole session; and banner/native would have been loaded on
    // the application context, which never draws once the Activity attaches.
    // The user then opens the app (a notification tap, the launcher) into
    // this already-running engine and sees no banner or native ads.
    //
    // The splash awaits init(), so it simply waits here unseen and carries
    // on — App Open included — when the user actually opens the app.
    await _waitForActivity();

    // 1) Consent (EU/UK users ke liye zaroori). Fail ho to bhi aage badho.
    await _gatherConsent();
    if (!await ConsentInformation.instance.canRequestAds()) {
      Ads.log('Manager', 'Consent nahi mila: ads off');
      // A failed update (offline, say) is not a refusal: try again the
      // next time the app comes to the front.
      _retryOnNextResume();
      return;
    }

    // 2) SDK init
    if (Ads.config.testDeviceIds.isNotEmpty) {
      await MobileAds.instance.updateRequestConfiguration(
        RequestConfiguration(testDeviceIds: Ads.config.testDeviceIds),
      );
    }
    await MobileAds.instance.initialize();
    _initialized = true;
    Ads.sdkReady = true;
    Ads.log('Manager', 'SDK initialized');

    // 3) Jo jaldi dikh sakta hai, wahi pehle se load karo. Rewarded yahan
    // nahi: wo unlock prompt khulne par load hota hai.
    if (!_appOpenDeferred) await AppOpenManager.instance.start();
    await InterstitialManager.instance.start();
    // Launched by "Open with" to play a video: backing out of it is the
    // first ad moment, regardless of the action count.
    if (_appOpenDeferred) InterstitialManager.instance.expectBreak();
    // Every native slot in this app uses the small template.
    ViewAdPools.fillAll(nativeTypes: const [TemplateType.small]);

    // 4) Background -> foreground: App Open + pools refresh
    _hookForegroundRefresh();
    AppOpenManager.instance.listenAppForeground();
  }

  /// Completes once the engine has a resumed Activity. Immediate in a normal
  /// launch; in a headless boot it waits for the user to open the app.
  static Future<void> _waitForActivity() async {
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) return;
    Ads.log('Manager', 'No Activity yet (${WidgetsBinding.instance.lifecycleState}), waiting');
    final resumed = Completer<void>();
    final listener = AppLifecycleListener(onResume: () {
      if (!resumed.isCompleted) resumed.complete();
    });
    // The state may have flipped between the check and the listener.
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      resumed.complete();
    }
    await resumed.future;
    listener.dispose();
  }

  static AppLifecycleListener? _retryListener;

  static void _retryOnNextResume() {
    if (_retryListener != null) return;
    _retryListener = AppLifecycleListener(onResume: () {
      _retryListener?.dispose();
      _retryListener = null;
      _restartInitIfNeeded();
    });
  }

  static Future<void> _gatherConsent() {
    final done = Completer<void>();
    // Testing the EU form from India: build with --dart-define=UMP_EEA=true
    // on a device listed in AdConfig.testDeviceIds. Never on in release.
    const forceEea = bool.fromEnvironment('UMP_EEA');
    final params = (kDebugMode && forceEea)
        ? ConsentRequestParameters(
            consentDebugSettings: ConsentDebugSettings(
              debugGeography: DebugGeography.debugGeographyEea,
              testIdentifiers: Ads.config.testDeviceIds,
            ),
          )
        : ConsentRequestParameters();
    ConsentInformation.instance.requestConsentInfoUpdate(
      params,
      () async {
        await ConsentForm.loadAndShowConsentFormIfRequired((FormError? error) {
          if (error != null) Ads.log('Consent', 'Form error: ${error.message}');
          if (!done.isCompleted) done.complete();
        });
        if (!done.isCompleted) done.complete();
      },
      (FormError error) {
        Ads.log('Consent', 'Update error: ${error.message}');
        if (!done.isCompleted) done.complete();
      },
    );
    return done.future.timeout(const Duration(seconds: 8), onTimeout: () {});
  }

  static void _hookForegroundRefresh() {
    if (_foregroundHooked) return;
    _foregroundHooked = true;
    Ads.foregroundHooks.add(ViewAdPools.refreshAll);
  }

  static bool get isInitialized => _initialized;

  /// Kids Mode: like premium, every ad stops — loaded ones are dropped and
  /// the preloaders stop requesting. Turning it off brings ads back (unless
  /// the user is premium).
  static void setKidsMode(bool on) {
    if (Ads.config.kidsMode == on) return;
    Ads.config.kidsMode = on;
    Ads.premiumChanged.value++;
    if (on) {
      if (!_initialized) return; // nothing was started, nothing to stop
      for (final p in NativeAdPool.all) {
        p.disposeAll();
      }
      BannerAdPool.instance.disposeAll();
      unawaited(AppOpenManager.instance.stop());
      unawaited(InterstitialManager.instance.stop());
      unawaited(RewardedManager.instance.stop());
      return;
    }
    if (Ads.config.isPremium) return;
    if (_initialized) {
      unawaited(AppOpenManager.instance.start());
      unawaited(InterstitialManager.instance.start());
      ViewAdPools.fillAll(nativeTypes: const [TemplateType.small]);
      return;
    }
    _restartInitIfNeeded();
  }

  /// User ne premium khareeda: turant sab ads band.
  static void setPremium(bool premium) {
    if (Ads.config.isPremium == premium) return;
    Ads.config.isPremium = premium;
    Ads.premiumChanged.value++;
    if (premium) {
      for (final p in NativeAdPool.all) {
        p.disposeAll();
      }
      BannerAdPool.instance.disposeAll();
      // Hiding isn't enough: the preloaders refill their buffers on their
      // own, which would keep sending ad requests for a paying user.
      unawaited(AppOpenManager.instance.stop());
      unawaited(InterstitialManager.instance.stop());
      unawaited(RewardedManager.instance.stop());
      return;
    }
    // Premium lapsed after the stack had already started: bring the
    // preloaders and pools back that the purchase stopped.
    if (_initialized) {
      unawaited(AppOpenManager.instance.start());
      unawaited(InterstitialManager.instance.start());
      ViewAdPools.fillAll(nativeTypes: const [TemplateType.small]);
      return;
    }
    // Premium lapsed. If the stack never started (user was premium at launch),
    // start it now — consent first, exactly like a normal launch.
    _restartInitIfNeeded();
  }

  /// init() bailed out early (premium / no consent) -> allow a fresh run.
  static void _restartInitIfNeeded() {
    if (_initialized) return;
    final pending = _initCompleter;
    // null = the splash hasn't configured and started ads yet; it will.
    if (pending == null || !pending.isCompleted) return;
    _initCompleter = null;
    unawaited(init());
  }

  /// Whether settings must show the "Privacy options" entry (EEA/UK/CH users).
  static Future<bool> privacyOptionsRequired() async {
    try {
      return await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() ==
          PrivacyOptionsRequirementStatus.required;
    } catch (_) {
      return false;
    }
  }

  /// Re-opens the UMP form so the user can change their consent choice.
  static Future<void> showPrivacyOptions() async {
    final done = Completer<void>();
    ConsentForm.showPrivacyOptionsForm((FormError? error) {
      if (error != null) Ads.log('Consent', 'Privacy options error: ${error.message}');
      if (!done.isCompleted) done.complete();
    });
    await done.future;
    // A user who now allows ads gets them without restarting the app.
    if (await ConsentInformation.instance.canRequestAds()) _restartInitIfNeeded();
  }

  /// Gallery, camera, billing, share sheet kholne se pehle call karo,
  /// warna wapas aate hi App Open aa jayega.
  static void skipNextAppOpen() => Ads.skipNextResume = true;
}

/// Keeps [AppOpenManager.currentScreen] on the name of the top page route, so
/// `Ads.config.appOpenExcludedScreens` (e.g. the video player) can veto App
/// Open on foreground. Dialogs and sheets aren't page routes and are ignored.
class AdRouteObserver extends NavigatorObserver {
  void _set(Route<dynamic>? route) {
    if (route is PageRoute) AppOpenManager.instance.currentScreen = route.settings.name;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _set(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) _set(previousRoute);
    // "Open with" wala video band karke user app mein aaya: ab App Open ka
    // agla foreground par kaam hai, to ab load karo.
    if (AdsManager._appOpenDeferred &&
        Ads.sdkReady &&
        route.settings.name == 'VideoPlayerScreen') {
      AdsManager._appOpenDeferred = false;
      unawaited(AppOpenManager.instance.start());
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => _set(newRoute);
}

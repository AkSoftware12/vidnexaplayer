// Native aur Banner ads ke pools.
// Screen khulne se PEHLE ads load karke rakhte hain, taaki screen par turant
// (0 ms) ad mil jaye. Pehli Kotlin app ka "NativeAdManager" yahi karta hai.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ad_config.dart';
import 'ad_stats.dart';

const Duration _viewAdExpiry = Duration(hours: 1);

class _Pooled<T extends Ad> {
  final T ad;
  final DateTime loadedAt;
  _Pooled(this.ad) : loadedAt = DateTime.now();
  bool get expired => DateTime.now().difference(loadedAt) > _viewAdExpiry;
}

/// Base pool: buffer bhar ke rakhna, expiry, retry with backoff.
///
/// Loads on demand: a request goes out only for a slot that is on screen and
/// waiting ([want]). Nothing is preloaded "just in case": a loaded ad that is
/// never put on screen is a matched request without an impression, which is
/// what pulls the show rate down. An ad that arrives after its slot gave up
/// stays here (up to an hour) for the next slot.
abstract class AdPool<T extends Ad> {
  final String tag;
  AdPool(this.tag);

  /// Slots on screen waiting for an ad from this pool.
  int _waiters = 0;

  /// Bumped on every failed load, so a waiting slot can fall back to the
  /// next format in its sequence instead of waiting out its timeout.
  final ValueNotifier<int> failures = ValueNotifier<int>(0);

  bool get isBlocked {
    final b = _blockedUntil;
    return b != null && DateTime.now().isBefore(b);
  }

  /// A visible slot needs an ad: load one for it (unless one is ready).
  void want() {
    _waiters++;
    fill();
  }

  /// The slot got its ad, moved on to another format, or went away.
  void unwant() {
    if (_waiters > 0) _waiters--;
  }

  final List<_Pooled<T>> _ready = [];
  int _loading = 0;
  int _failStreak = 0;
  Timer? _retryTimer;

  /// Fail ke baad is waqt tak koi request nahi. Pehle `take()` aur
  /// foreground refresh is backoff ko bypass karke turant nayi request bhejte
  /// the: no-fill par har screen/scroll ek aur fail hone wali request thi.
  DateTime? _blockedUntil;

  /// 3 retries ke baad itni der pool chup rahega (khud retry nahi karega).
  static const Duration _giveUpPause = Duration(minutes: 5);

  /// Widgets isko sunte hain: ready ads ki ginti.
  final ValueNotifier<int> available = ValueNotifier<int>(0);

  bool get enabled;
  int get target;
  int get prefetchThreshold => 1;

  /// Ek ad load karo; success par onLoaded(ad), fail par onFailed().
  void loadOne(void Function(T ad) onLoaded, void Function() onFailed);

  void fill() {
    if (!enabled || !Ads.config.adsAllowed || !Ads.sdkReady) return;
    _dropExpired();
    final blocked = _blockedUntil;
    if (blocked != null && DateTime.now().isBefore(blocked)) return;
    while (_ready.length + _loading < target + _waiters) {
      _loading++;
      Ads.log(tag, 'Request');
      AdStats.request(tag);
      var settled = false;
      loadOne((ad) {
        // Banners auto-refresh and call onAdLoaded again for the same ad;
        // pooling it twice would put one ad in two AdWidgets.
        if (settled) return;
        settled = true;
        _loading--;
        _failStreak = 0;
        _blockedUntil = null;
        _ready.add(_Pooled<T>(ad));
        available.value = _ready.length;
        Ads.log(tag, 'Ready: ${_ready.length}');
      }, () {
        if (settled) return;
        settled = true;
        _loading--;
        _failStreak++;
        _scheduleRetry();
        failures.value++;
      });
    }
  }

  /// Ready ad do (ya null). Ad ab caller ka hai; wahi dispose karega.
  /// Never triggers a load by itself: only [want] does.
  T? take() {
    _dropExpired();
    if (_ready.isEmpty) return null;
    final p = _ready.removeAt(0);
    available.value = _ready.length;
    return p.ad;
  }

  void _dropExpired() {
    _ready.removeWhere((p) {
      if (p.expired) {
        p.ad.dispose();
        return true;
      }
      return false;
    });
    available.value = _ready.length;
  }

  void _scheduleRetry() {
    if (_failStreak > 3) {
      // Give up for a while. The next request comes on demand (a slot or a
      // foreground) once the pause is over, and fails cheaply into a fresh
      // 10s/20s/40s cycle only if inventory is still missing.
      _retryTimer?.cancel();
      _failStreak = 0;
      _blockedUntil = DateTime.now().add(_giveUpPause);
      Ads.log(tag, 'Load failed 4x, pausing ${_giveUpPause.inMinutes} min');
      return;
    }
    final delay = Duration(seconds: 10 * (1 << (_failStreak - 1))); // 10s, 20s, 40s
    _blockedUntil = DateTime.now().add(delay);
    if (_retryTimer?.isActive ?? false) return;
    Ads.log(tag, 'Load fail #$_failStreak, retry in ${delay.inSeconds}s');
    _retryTimer = Timer(delay, () {
      _blockedUntil = null;
      fill();
    });
  }

  /// Foreground / net wapas aane par: expired ads hatao aur khali jagah bharo.
  /// Backoff chalu ho to kuch nahi (pehle yahan counter reset hota tha, to har
  /// foreground par no-fill wali request phir chali jaati thi).
  void refresh() => fill();

  void disposeAll() {
    _retryTimer?.cancel();
    _blockedUntil = null;
    _failStreak = 0;
    for (final p in _ready) {
      p.ad.dispose();
    }
    _ready.clear();
    available.value = 0;
  }
}

// ============================================================================
// NATIVE
// ============================================================================
class NativeAdPool extends AdPool<NativeAd> {
  NativeAdPool._(this.type) : super('Native/${type.name}');

  static final Map<TemplateType, NativeAdPool> _pools = {};
  static NativeAdPool of(TemplateType type) =>
      _pools.putIfAbsent(type, () => NativeAdPool._(type));
  static Iterable<NativeAdPool> get all => _pools.values;

  /// App ke theme ke hisaab se style yahan badlo (colors, corner radius).
  static NativeTemplateStyle Function(TemplateType type) styleBuilder =
      (type) => NativeTemplateStyle(templateType: type, cornerRadius: 12);

  final TemplateType type;

  @override
  bool get enabled => Ads.config.nativeEnabled;

  @override
  int get target => Ads.config.nativeBufferTarget.clamp(0, Ads.config.nativeMaxBuffer);

  @override
  int get prefetchThreshold => Ads.config.nativePrefetchThreshold;

  String get _unitId =>
      type == TemplateType.small ? Ads.config.nativeSmallUnitId : Ads.config.nativeUnitId;

  @override
  void loadOne(void Function(NativeAd ad) onLoaded, void Function() onFailed) {
    NativeAd(
      adUnitId: _unitId,
      request: Ads.request(),
      nativeTemplateStyle: styleBuilder(type),
      nativeAdOptions: NativeAdOptions(videoOptions: VideoOptions(startMuted: true)),
      listener: NativeAdListener(
        onAdLoaded: (ad) {
          AdStats.loaded(tag, ad);
          onLoaded(ad as NativeAd);
        },
        onAdImpression: (_) => AdStats.impression(tag),
        onAdFailedToLoad: (ad, error) {
          AdStats.failed(tag, error);
          ad.dispose();
          onFailed();
        },
        onAdClicked: (_) => Ads.skipNextResume = true,
      ),
    ).load();
  }
}

// ============================================================================
// BANNER (adaptive)
// ============================================================================
class BannerAdPool extends AdPool<BannerAd> {
  BannerAdPool._() : super('Banner');
  static final BannerAdPool instance = BannerAdPool._();

  AdSize? _size;

  /// Banner ki height pehle se pata ho to jagah reserve kar sakte ho (jump nahi hoga).
  AdSize? get size => _size;

  @override
  bool get enabled => Ads.config.bannerEnabled;

  @override
  int get target => Ads.config.bannerBufferSize;

  @override
  int get prefetchThreshold => 0;

  // Standard 320x50. The "large anchored adaptive" size was far taller than
  // a bottom bar should be and reserved empty space under shorter creatives.
  Future<AdSize> _resolveSize() async => _size ??= AdSize.banner;

  @override
  void loadOne(void Function(BannerAd ad) onLoaded, void Function() onFailed) {
    _resolveSize().then((size) {
      var firstLoad = true;
      BannerAd(
        adUnitId: Ads.config.bannerUnitId,
        size: size,
        request: Ads.request(),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            // Also fires on each console-driven refresh of an on-screen
            // banner. The console counts every refresh as a request of its
            // own, so count it here too (the first load was counted in fill).
            if (!firstLoad) AdStats.request(tag);
            firstLoad = false;
            AdStats.loaded(tag, ad);
            onLoaded(ad as BannerAd);
          },
          onAdImpression: (_) => AdStats.impression(tag),
          onAdFailedToLoad: (ad, error) {
            AdStats.failed(tag, error);
            ad.dispose();
            onFailed();
          },
          onAdClicked: (_) => Ads.skipNextResume = true,
        ),
      ).load();
    });
  }
}

/// Sab view-ad pools ek saath.
class ViewAdPools {
  /// Loads only what the buffer targets ask for, which are 0 now (see
  /// [AdConfig.nativeBufferTarget]): slots request their own ad via [AdPool.want]
  /// once they are on screen.
  static void fillAll({List<TemplateType> nativeTypes = const [TemplateType.medium]}) {
    for (final t in nativeTypes) {
      NativeAdPool.of(t);
    }
    // Also serves slots that went on screen before the SDK was ready: they
    // registered via want(), but fill() refused to load until now.
    for (final p in NativeAdPool.all) {
      p.fill();
    }
    BannerAdPool.instance.fill();
  }

  static void refreshAll() {
    for (final p in NativeAdPool.all) {
      p.refresh();
    }
    BannerAdPool.instance.refresh();
  }
}

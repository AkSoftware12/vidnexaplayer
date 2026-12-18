// Debug-only per-unit ad counters, to verify match rate and show rate
// locally before trusting the AdMob console's day-late numbers.
//
// Every log line looks like:
//   [AdStats/Interstitial] loaded via com.google.ads.mediation.unity.UnityMediationAdapter
//   [AdStats/Interstitial] req=6 loaded=4 failed=2 shown=3 | match 66.7% show 75.0%
//
// match = loaded / requests, show = impressions / loaded — the same two
// ratios the console reports. Nothing here runs in release builds.

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class _UnitStats {
  int requests = 0;
  int loaded = 0;
  int failed = 0;
  int shown = 0;
}

class AdStats {
  AdStats._();

  static final Map<String, _UnitStats> _units = {};

  static _UnitStats _of(String unit) => _units.putIfAbsent(unit, _UnitStats.new);

  static void request(String unit) {
    if (!kDebugMode) return;
    _of(unit).requests++;
  }

  /// [ad] gives the network that filled it (AdMob or a mediation adapter).
  static void loaded(String unit, Ad ad) {
    if (!kDebugMode) return;
    _of(unit).loaded++;
    final network = ad.responseInfo?.mediationAdapterClassName ?? 'unknown';
    debugPrint('[AdStats/$unit] loaded via $network');
    _summary(unit);
  }

  static void failed(String unit, LoadAdError e) {
    if (!kDebugMode) return;
    _of(unit).failed++;
    debugPrint('[AdStats/$unit] load failed: code=${e.code} domain=${e.domain} '
        'message=${e.message}');
    _summary(unit);
  }

  /// Call from onAdImpression: that's what the console counts as "shown".
  static void impression(String unit) {
    if (!kDebugMode) return;
    _of(unit).shown++;
    _summary(unit);
  }

  static String _pct(int a, int b) => b == 0 ? '-' : '${(100 * a / b).toStringAsFixed(1)}%';

  static void _summary(String unit) {
    final s = _of(unit);
    debugPrint('[AdStats/$unit] req=${s.requests} loaded=${s.loaded} '
        'failed=${s.failed} shown=${s.shown} | '
        'match ${_pct(s.loaded, s.requests)} show ${_pct(s.shown, s.loaded)}');
  }

  /// All units at once (e.g. from a debug menu).
  static void dumpAll() {
    if (!kDebugMode) return;
    for (final unit in _units.keys) {
      _summary(unit);
    }
  }
}

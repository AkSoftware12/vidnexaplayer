import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:photo_manager/photo_manager.dart';

/// The filter every photo_manager album query passes, so paged reads don't
/// crash on old Android.
///
/// On Android 9 and older (and Android 10 with legacy storage) photo_manager
/// builds a paged read as `sortOrder = "<orders> LIMIT n OFFSET m"`, which
/// MediaProvider turns into `ORDER BY <orders> LIMIT …`. With no order in the
/// filter that is `ORDER BY LIMIT 40 OFFSET 0`, an SQLite syntax error
/// (Crashlytics, 1.0.41: `near "LIMIT": syntax error` from getAssetListRange).
/// The default `FilterOptionGroup()` has no order, so every plain
/// `getAssetPathList(type: …)` hit it there.
///
/// On those versions this gives "newest first" (what the lists want anyway).
/// On Android 11+ it returns null, so photo_manager's default filter — and
/// the order every list shows today — stays exactly as it was.
///
/// A fresh group on every call: the default `createTimeCond` caps results at
/// the moment the group is built, so a shared one would hide newer media.
class PmFilter {
  PmFilter._();

  static Future<bool>? _needsOrder;

  static Future<FilterOptionGroup?> option() async {
    final needs = await (_needsOrder ??= _check());
    if (!needs) return null;
    return FilterOptionGroup(
      orders: const [OrderOption(type: OrderOptionType.createDate, asc: false)],
    );
  }

  static Future<bool> _check() async {
    if (!Platform.isAndroid) return false;
    try {
      final sdk = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
      return sdk <= 29;
    } catch (e) {
      debugPrint('[pm] sdk check failed, ordering every query: $e');
      return true; // an explicit order is always valid SQL
    }
  }
}

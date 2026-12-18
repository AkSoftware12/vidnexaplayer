import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:photo_manager/photo_manager.dart';

/// Id prefix of an [AssetEntity] made for a file MediaStore does not know.
const String usbAssetPrefix = 'file:';

/// True for an asset made by [videoAssetFor]: photo_manager cannot resolve it, so
/// anything that needs the gallery (delete, rename, thumbnails by id) must
/// skip it and use the path instead.
bool isUsbAsset(AssetEntity a) => a.id.startsWith(usbAssetPrefix);

/// A video [AssetEntity] for a gallery item by its MediaStore [id], or — for
/// a file only found on a USB drive — one whose id is `file:<path>`, so the
/// app's video player can play TV library items, USB ones included.
AssetEntity videoAssetFor({
  required String id,
  required String title,
  Duration duration = Duration.zero,
  int modifiedSeconds = 0,
}) =>
    AssetEntity(
      id: id,
      typeInt: 2, // AssetType.video
      width: 0,
      height: 0,
      duration: duration.inSeconds,
      title: title,
      modifiedDateSecond: modifiedSeconds == 0 ? null : modifiedSeconds,
    );

extension AssetEntityFileOrNull on AssetEntity {
  /// [file], but null instead of throwing when the asset is gone.
  ///
  /// Lists of assets are snapshots. When the file behind one is deleted
  /// afterwards (by another app, a file manager, a cloud sync), `asset.file`
  /// does not return null — photo_manager throws
  /// `PlatformException(Failed to find asset …)`. Uncaught, that reaches
  /// Crashlytics as a fatal. Every caller already handles null as "file not
  /// available", so the error is folded into that.
  Future<File?> get fileOrNull async {
    // A file found by walking a USB drive on the TV (never indexed into
    // MediaStore): the id carries the path itself. See [videoAssetFor].
    if (id.startsWith(usbAssetPrefix)) {
      final f = File(id.substring(usbAssetPrefix.length));
      return f.existsSync() ? f : null;
    }
    try {
      return await file;
    } catch (e) {
      debugPrint('Failed to resolve file for asset $id: $e');
      return null;
    }
  }
}

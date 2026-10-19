import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Photos and videos the user hearted in this app.
///
/// Kept by the app rather than written to MediaStore's IS_FAVORITE: that
/// column only exists from Android 11, and changing it raises a system
/// consent dialog for every edit — too heavy for a heart button.
class GalleryFavourites {
  GalleryFavourites._();
  static final GalleryFavourites instance = GalleryFavourites._();

  static const String _key = 'gallery_favourites';

  /// Ids, most recently hearted last.
  final ValueNotifier<Set<String>> ids = ValueNotifier<Set<String>>(<String>{});
  Future<void>? _load;

  Future<void> ensureLoaded() => _load ??= () async {
        try {
          final p = await SharedPreferences.getInstance();
          ids.value = (p.getStringList(_key) ?? const []).toSet();
        } catch (_) {}
      }();

  bool contains(String id) => ids.value.contains(id);

  Future<void> toggle(String id) => setAll([id], !contains(id));

  Future<void> setAll(Iterable<String> photoIds, bool favourite) async {
    await ensureLoaded();
    final next = Set<String>.from(ids.value);
    if (favourite) {
      next.addAll(photoIds);
    } else {
      next.removeAll(photoIds);
    }
    ids.value = next;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(_key, next.toList());
    } catch (_) {}
  }
}

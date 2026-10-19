import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Profile → Notifications: whether this device receives push messages.
///
/// A real off switch, not a display filter. Pushes arrive by FCM token (no
/// topics), so turning it off deletes the token and stops FCM from minting a
/// new one on the next start — nothing is delivered to the device at all.
/// Turning it back on asks FCM for a fresh token. The app's own local
/// reminders (the new-media digest) have their own switch and are unaffected.
class PushPreference {
  PushPreference._();

  static const _key = 'push_notifications_enabled';

  /// On by default, matching what every install had before the switch existed.
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(true);

  /// Reads the stored choice. Call before anything asks FCM for a token.
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(_key) ?? true;
    } catch (_) {
      // Unreadable storage keeps the default (on).
    }
  }

  static Future<void> setEnabled(bool on) async {
    if (enabled.value == on) return;
    enabled.value = on;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, on);
    } catch (_) {}

    final messaging = FirebaseMessaging.instance;
    try {
      // Auto-init is persisted by the plugin itself, so a token is not
      // quietly regenerated on the next launch either.
      await messaging.setAutoInitEnabled(on);
      if (on) {
        await messaging.getToken();
      } else {
        await messaging.deleteToken();
      }
    } catch (e) {
      // Offline or Play services busy: the stored choice still stands, and
      // start-up applies it again next time.
      debugPrint('PushPreference: FCM update failed: $e');
    }
  }
}

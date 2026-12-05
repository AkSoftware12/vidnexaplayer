/// Kids Mode's daily time: pure maths, unit-tested.
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Daily limits offered, in minutes; 0 = no limit.
const List<int> kKidsLimits = [30, 60, 120, 0];

/// Minutes a parent can add from the "time's up" screen.
const int kKidsBonusMinutes = 15;

/// "2026-12-05" — the day a usage count belongs to. Changes at local
/// midnight, which is when the time resets.
String kidsDayKey(DateTime now) =>
    '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

/// Today's usage: seconds used and minutes added by a parent.
class KidsUsage {
  const KidsUsage({required this.day, this.usedSeconds = 0, this.bonusMinutes = 0});

  final String day;
  final int usedSeconds;
  final int bonusMinutes;

  /// Fresh usage once the day has changed (the midnight reset).
  KidsUsage forDay(DateTime now) {
    final d = kidsDayKey(now);
    return d == day ? this : KidsUsage(day: d);
  }

  KidsUsage addSeconds(int s) => KidsUsage(day: day, usedSeconds: usedSeconds + max(0, s), bonusMinutes: bonusMinutes);

  KidsUsage addBonus(int minutes) => KidsUsage(day: day, usedSeconds: usedSeconds, bonusMinutes: bonusMinutes + minutes);

  /// Seconds left today; null when there is no limit.
  int? remainingSeconds(int limitMinutes) {
    if (limitMinutes <= 0) return null;
    return max(0, (limitMinutes + bonusMinutes) * 60 - usedSeconds);
  }

  bool timeUp(int limitMinutes) => (remainingSeconds(limitMinutes) ?? 1) <= 0;

  /// 0..1 of today's allowance used (0 with no limit).
  double fractionUsed(int limitMinutes) {
    if (limitMinutes <= 0) return 0;
    final total = (limitMinutes + bonusMinutes) * 60;
    return (usedSeconds / total).clamp(0.0, 1.0);
  }

  Map<String, Object> toJson() => {'d': day, 'u': usedSeconds, 'b': bonusMinutes};

  static KidsUsage fromJson(Object? j, DateTime now) {
    if (j is Map) {
      final day = j['d'];
      if (day is String) {
        return KidsUsage(
          day: day,
          usedSeconds: (j['u'] as num?)?.toInt() ?? 0,
          bonusMinutes: (j['b'] as num?)?.toInt() ?? 0,
        ).forDay(now);
      }
    }
    return KidsUsage(day: kidsDayKey(now));
  }
}

/// The exit PIN: exactly 4 digits.
bool isValidKidsPin(String pin) => RegExp(r'^\d{4}$').hasMatch(pin);

/// Salted SHA-256, like the Vault's PIN but stored separately.
String hashKidsPin(String pin, String salt) => sha256.convert(utf8.encode('kids::$salt::$pin')).toString();

String newKidsSalt([Random? r]) {
  final rnd = r ?? Random.secure();
  return base64Url.encode(List<int>.generate(16, (_) => rnd.nextInt(256)));
}

/// Volume for the child's player: never above the cap (0..1) when on.
double capVolume(double v, {required bool capOn, required double cap}) =>
    capOn ? v.clamp(0.0, cap) : v.clamp(0.0, 1.0);

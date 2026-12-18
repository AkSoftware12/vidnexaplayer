import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AudioLanguage {
  const AudioLanguage(this.code, this.native, this.english, this.codes);

  /// Two-letter code (ISO 639-1).
  final String code;
  final String native;
  final String english;

  /// Every tag a file may use for it (639-1, 639-2/B, 639-2/T, name).
  final List<String> codes;

  /// "TAM" style badge.
  String get badge => (codes.firstWhere((c) => c.length == 3, orElse: () => code)).toUpperCase();

  /// "தமிழ் (Tamil)", or just "English".
  String get label => native == english ? english : '$native ($english)';
}

/// The languages Indian dual-audio releases use most, plus common others.
const List<AudioLanguage> kAudioLanguages = [
  AudioLanguage('hi', 'हिन्दी', 'Hindi', ['hi', 'hin', 'hindi']),
  AudioLanguage('en', 'English', 'English', ['en', 'eng', 'english']),
  AudioLanguage('ta', 'தமிழ்', 'Tamil', ['ta', 'tam', 'tamil']),
  AudioLanguage('te', 'తెలుగు', 'Telugu', ['te', 'tel', 'telugu']),
  AudioLanguage('ml', 'മലയാളം', 'Malayalam', ['ml', 'mal', 'malayalam']),
  AudioLanguage('kn', 'ಕನ್ನಡ', 'Kannada', ['kn', 'kan', 'kannada']),
  AudioLanguage('bn', 'বাংলা', 'Bengali', ['bn', 'ben', 'bengali', 'bangla']),
  AudioLanguage('mr', 'मराठी', 'Marathi', ['mr', 'mar', 'marathi']),
  AudioLanguage('gu', 'ગુજરાતી', 'Gujarati', ['gu', 'guj', 'gujarati']),
  AudioLanguage('pa', 'ਪੰਜਾਬੀ', 'Punjabi', ['pa', 'pan', 'punjabi']),
  AudioLanguage('or', 'ଓଡ଼ିଆ', 'Odia', ['or', 'ori', 'odia', 'oriya']),
  AudioLanguage('ur', 'اردو', 'Urdu', ['ur', 'urd', 'urdu']),
  AudioLanguage('bho', 'भोजपुरी', 'Bhojpuri', ['bho', 'bhojpuri']),
  AudioLanguage('ja', '日本語', 'Japanese', ['ja', 'jpn', 'japanese']),
  AudioLanguage('ko', '한국어', 'Korean', ['ko', 'kor', 'korean']),
  AudioLanguage('zh', '中文', 'Chinese', ['zh', 'chi', 'zho', 'chinese', 'mandarin']),
  AudioLanguage('es', 'Español', 'Spanish', ['es', 'spa', 'spanish']),
  AudioLanguage('fr', 'Français', 'French', ['fr', 'fre', 'fra', 'french']),
  AudioLanguage('de', 'Deutsch', 'German', ['de', 'ger', 'deu', 'german']),
  AudioLanguage('ru', 'Русский', 'Russian', ['ru', 'rus', 'russian']),
  AudioLanguage('ar', 'العربية', 'Arabic', ['ar', 'ara', 'arabic']),
  AudioLanguage('pt', 'Português', 'Portuguese', ['pt', 'por', 'portuguese']),
  AudioLanguage('it', 'Italiano', 'Italian', ['it', 'ita', 'italian']),
  AudioLanguage('id', 'Bahasa Indonesia', 'Indonesian', ['id', 'ind', 'indonesian']),
  AudioLanguage('tr', 'Türkçe', 'Turkish', ['tr', 'tur', 'turkish']),
  AudioLanguage('th', 'ไทย', 'Thai', ['th', 'tha', 'thai']),
  AudioLanguage('vi', 'Tiếng Việt', 'Vietnamese', ['vi', 'vie', 'vietnamese']),
];

AudioLanguage? audioLanguageFor(String? tag) {
  if (tag == null) return null;
  final t = tag.trim().toLowerCase();
  if (t.isEmpty || t == 'und') return null;
  final base = t.split(RegExp(r'[-_]')).first;
  for (final l in kAudioLanguages) {
    if (l.codes.contains(t) || l.codes.contains(base)) return l;
  }
  return null;
}

/// The language of [track]: its language tag, or a name in its title
/// ("Tamil 5.1").
AudioLanguage? languageOfTrack(AudioTrack track) {
  final byTag = audioLanguageFor(track.language);
  if (byTag != null) return byTag;
  final title = (track.title ?? '').toLowerCase();
  for (final l in kAudioLanguages) {
    for (final c in l.codes) {
      if (c.length > 3 && title.contains(c)) return l;
    }
  }
  return null;
}

/// "5.1 · AC3" for a track.
String trackFormat(AudioTrack t) {
  final n = t.channelscount ?? t.audiochannels;
  final ch = switch (n) {
    1 => '1.0',
    2 => '2.0',
    3 => '2.1',
    6 => '5.1',
    8 => '7.1',
    null => null,
    _ => '${n}ch',
  };
  final codec = switch ((t.codec ?? '').toLowerCase()) {
    '' => null,
    'eac3' => 'E-AC3',
    'truehd' => 'TrueHD',
    final c => c.toUpperCase(),
  };
  return [?ch, ?codec].join(' · ');
}

/// Preferred audio language (Settings), the per-video choice, and which
/// videos are known to have more than one audio language (the "Dual" badge).
class AudioLangPrefs {
  AudioLangPrefs._();
  static final AudioLangPrefs instance = AudioLangPrefs._();

  static const String _prefKey = 'audio_pref_lang';
  static const String _perVideoKey = 'audio_lang_per_video_v1';
  static const String _dualKey = 'audio_dual_ids_v1';
  static const int _maxPerVideo = 800;
  static const int _maxDual = 4000;

  /// Two-letter code, or null for "as the file says".
  final ValueNotifier<String?> preferred = ValueNotifier<String?>(null);
  final ValueNotifier<Set<String>> dualIds = ValueNotifier<Set<String>>(<String>{});

  Map<String, dynamic> _perVideo = {};
  Future<void>? _loading;

  Future<void> ensureLoaded() => _loading ??= () async {
        try {
          final p = await SharedPreferences.getInstance();
          preferred.value = p.getString(_prefKey);
          final raw = p.getString(_perVideoKey);
          if (raw != null) {
            final d = jsonDecode(raw);
            if (d is Map<String, dynamic>) _perVideo = d;
          }
          dualIds.value = (p.getStringList(_dualKey) ?? const []).toSet();
        } catch (_) {}
      }();

  Future<void> setPreferred(String? code) async {
    preferred.value = code;
    try {
      final p = await SharedPreferences.getInstance();
      if (code == null) {
        await p.remove(_prefKey);
      } else {
        await p.setString(_prefKey, code);
      }
    } catch (_) {}
  }

  /// mpv `alang` value for the preferred language ("ta,tam,tamil").
  String? get alang {
    final l = audioLanguageFor(preferred.value);
    return l?.codes.join(',');
  }

  /// What was picked for [videoKey]: {'lang': 'ta'?, 'i': index}.
  Map<String, dynamic>? choiceFor(String videoKey) {
    final v = _perVideo[videoKey];
    return v is Map<String, dynamic> ? v : null;
  }

  Future<void> rememberChoice(String videoKey, {String? lang, required int index}) async {
    _perVideo.remove(videoKey);
    _perVideo[videoKey] = {'lang': lang, 'i': index};
    while (_perVideo.length > _maxPerVideo) {
      _perVideo.remove(_perVideo.keys.first);
    }
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_perVideoKey, jsonEncode(_perVideo));
    } catch (_) {}
  }

  Future<void> markDual(String id) async {
    if (dualIds.value.contains(id)) return;
    final next = {...dualIds.value, id};
    if (next.length > _maxDual) next.remove(next.first);
    dualIds.value = next;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(_dualKey, next.toList());
    } catch (_) {}
  }

  static final RegExp _dualName = RegExp(r'dual[\s._-]*audio|multi[\s._-]*audio|\bdual\b', caseSensitive: false);

  /// Badge in the video lists: seen with 2+ languages, or named so.
  bool isDual(String id, String? title) =>
      dualIds.value.contains(id) || (title != null && _dualName.hasMatch(title));
}

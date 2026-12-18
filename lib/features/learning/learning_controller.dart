import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'subtitle_parser.dart';

class SavedLine {
  const SavedLine(this.start, this.text, this.translation);
  final Duration start;
  final String text;
  final String translation;

  Map<String, dynamic> toJson() => {'ms': start.inMilliseconds, 't': text, 'tr': translation};
  static SavedLine fromJson(Map<String, dynamic> j) =>
      SavedLine(Duration(milliseconds: j['ms'] as int? ?? 0), j['t'] as String? ?? '', j['tr'] as String? ?? '');
}

/// Language Learning Mode for the 4K player.
///
/// Works with any text subtitle mpv can show, embedded or loaded: the current
/// line comes from mpv's `sub-text` (and `secondary-sub-text` for the second
/// language), previous / next line are mpv's `sub-seek`. While it is on, mpv
/// draws no subtitles of its own — the learning panel shows them as tappable
/// words instead.
///
/// The full list of lines needs the subtitle as a file (loaded from the
/// picker, or a same-named .srt/.vtt beside the video where Android lets the
/// app see it).
class LearningController extends ChangeNotifier {
  LearningController(this.player);

  final Player player;

  NativePlayer? get _native {
    final p = player.platform;
    return p is NativePlayer ? p : null;
  }

  bool enabled = false;
  String text = '';
  String translation = '';
  Duration? lineStart;
  Duration? lineEnd;

  bool autoPause = true;

  /// Plays of each line before moving on / pausing (1–3).
  int repeatCount = 1;
  int _playsOfLine = 0;
  Duration? _handledEndFor;

  double speed = 1.0;
  static const List<double> speeds = [0.5, 0.75, 1.0];

  /// mpv id of the second-language track, or null for none.
  String? secondaryId;

  /// The file the primary subtitle came from, when known.
  String? subtitleFile;
  List<SubLine>? lines;
  List<SubLine>? translationLines;

  String? _videoKey;
  List<SavedLine> saved = const [];

  StreamSubscription<Duration>? _posSub;
  bool _observing = false;

  Future<void> _set(String p, String v) async {
    try {
      await _native?.setProperty(p, v);
    } catch (e) {
      debugPrint('mpv $p=$v failed: $e');
    }
  }

  Future<String> _get(String p) async {
    try {
      return await _native?.getProperty(p) ?? '';
    } catch (_) {
      return '';
    }
  }

  Duration? _secs(String s) {
    final v = double.tryParse(s);
    return v == null ? null : Duration(milliseconds: (v * 1000).round());
  }

  Future<void> setEnabled(bool on, {String? videoKey, String? videoPath}) async {
    if (on == enabled) return;
    enabled = on;
    if (on) {
      await _set('sub-visibility', 'no');
      await _set('secondary-sub-visibility', 'no');
      await _observe();
      _posSub = player.stream.position.listen(_onPosition);
      if (videoKey != null) await _loadSaved(videoKey);
      if (videoPath != null) await _findSidecar(videoPath);
      await _refresh();
    } else {
      await _unobserve();
      await _posSub?.cancel();
      _posSub = null;
      await _set('sub-visibility', 'yes');
      await _set('secondary-sub-visibility', 'yes');
      if (speed != 1.0) {
        speed = 1.0;
        try {
          await player.setRate(1.0);
        } catch (_) {}
      }
    }
    notifyListeners();
  }

  /// A new file opened in the player.
  Future<void> onNewMedia({String? videoKey, String? videoPath}) async {
    text = '';
    translation = '';
    lineStart = null;
    lineEnd = null;
    lines = null;
    translationLines = null;
    subtitleFile = null;
    secondaryId = null;
    _handledEndFor = null;
    if (!enabled) return;
    await _set('sub-visibility', 'no');
    await _set('secondary-sub-visibility', 'no');
    if (videoKey != null) await _loadSaved(videoKey);
    if (videoPath != null) await _findSidecar(videoPath);
    notifyListeners();
  }

  /// The player loaded a subtitle file through the picker.
  Future<void> onSubtitleFileLoaded(String path) async {
    subtitleFile = path;
    try {
      lines = await SubtitleParser.parseFile(path);
    } catch (_) {
      lines = null;
    }
    if (enabled) await _set('sub-visibility', 'no');
    notifyListeners();
  }

  Future<void> _findSidecar(String videoPath) async {
    if (lines != null) return;
    final files = SubtitleParser.sidecars(videoPath);
    if (files.isEmpty) return;
    // Prefer an English file for the main line when there are several.
    files.sort((a, b) {
      int score(String p) => p.toLowerCase().contains('.en') ? 0 : 1;
      return score(a.path).compareTo(score(b.path));
    });
    try {
      lines = await SubtitleParser.parseFile(files.first.path);
      subtitleFile = files.first.path;
      if (files.length > 1) translationLines = await SubtitleParser.parseFile(files[1].path);
    } catch (_) {}
  }

  Future<void> _observe() async {
    final n = _native;
    if (n == null || _observing) return;
    try {
      await n.observeProperty('sub-text', (_) async => _refresh());
      await n.observeProperty('secondary-sub-text', (_) async => _refresh());
      _observing = true;
    } catch (e) {
      debugPrint('observe sub-text failed: $e');
    }
  }

  Future<void> _unobserve() async {
    final n = _native;
    if (n == null || !_observing) return;
    _observing = false;
    try {
      await n.unobserveProperty('sub-text');
      await n.unobserveProperty('secondary-sub-text');
    } catch (_) {}
  }

  Future<void> _refresh() async {
    if (!enabled) return;
    final t = SubtitleParser.clean((await _get('sub-text')).replaceAll('\n', ' '));
    final tr = SubtitleParser.clean((await _get('secondary-sub-text')).replaceAll('\n', ' '));
    final s = _secs(await _get('sub-start'));
    final e = _secs(await _get('sub-end'));
    if (t.isNotEmpty) {
      if (s != lineStart) _playsOfLine = 0;
      text = t;
      lineStart = s;
      lineEnd = e;
      translation = tr.isNotEmpty ? tr : _fromFile(translationLines, s) ?? '';
      notifyListeners();
    } else if (tr != translation && tr.isNotEmpty) {
      translation = tr;
      notifyListeners();
    }
  }

  String? _fromFile(List<SubLine>? list, Duration? at) {
    if (list == null || at == null) return null;
    for (final l in list) {
      if (l.end < at) continue;
      if (l.start <= at + const Duration(milliseconds: 400)) return l.text;
      break;
    }
    return null;
  }

  void _onPosition(Duration pos) {
    final s = lineStart;
    final e = lineEnd;
    if (!enabled || s == null || e == null) return;
    if (pos < e - const Duration(milliseconds: 60) || _handledEndFor == s) return;
    if (pos > e + const Duration(seconds: 1)) return; // jumped past it
    _playsOfLine++;
    if (_playsOfLine < repeatCount) {
      unawaited(player.seek(s));
      return;
    }
    _handledEndFor = s;
    if (autoPause) unawaited(player.pause());
  }

  Future<void> previousLine() async {
    _handledEndFor = null;
    try {
      await _native?.command(['sub-seek', '-1']);
    } catch (_) {}
    await player.play();
  }

  Future<void> nextLine() async {
    _handledEndFor = null;
    try {
      await _native?.command(['sub-seek', '1']);
    } catch (_) {}
    await player.play();
  }

  Future<void> repeatLine() async {
    final s = lineStart;
    if (s == null) return;
    _handledEndFor = null;
    _playsOfLine = 0;
    await player.seek(s);
    await player.play();
  }

  void cycleRepeatCount() {
    repeatCount = repeatCount >= 3 ? 1 : repeatCount + 1;
    notifyListeners();
  }

  Future<void> cycleSpeed() async {
    final i = speeds.indexOf(speed);
    speed = speeds[(i + 1) % speeds.length];
    try {
      await player.setRate(speed);
    } catch (_) {}
    notifyListeners();
  }

  void toggleAutoPause() {
    autoPause = !autoPause;
    _handledEndFor = autoPause ? null : _handledEndFor;
    notifyListeners();
  }

  /// Real subtitle tracks the player has.
  List<SubtitleTrack> get tracks =>
      player.state.tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();

  Future<void> setSecondary(SubtitleTrack? t) async {
    secondaryId = t?.id;
    await _set('secondary-sid', t?.id ?? 'no');
    await _set('secondary-sub-visibility', 'no');
    if (t == null) translation = '';
    await _refresh();
    notifyListeners();
  }

  Future<void> seekTo(Duration d) async {
    _handledEndFor = null;
    await player.seek(d);
    await player.play();
  }

  // ---------------- Saved lines ----------------

  static String _savedKey(String videoKey) => 'learn_saved_$videoKey';

  Future<void> _loadSaved(String videoKey) async {
    _videoKey = videoKey;
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_savedKey(videoKey));
      saved = raw == null
          ? const []
          : (jsonDecode(raw) as List).cast<Map<String, dynamic>>().map(SavedLine.fromJson).toList();
    } catch (_) {
      saved = const [];
    }
  }

  bool get currentSaved => lineStart != null && saved.any((l) => l.start == lineStart);

  Future<void> toggleSaveCurrent() async {
    final s = lineStart;
    final key = _videoKey;
    if (s == null || key == null || text.isEmpty) return;
    if (currentSaved) {
      saved = saved.where((l) => l.start != s).toList();
    } else {
      saved = [...saved, SavedLine(s, text, translation)]..sort((a, b) => a.start.compareTo(b.start));
    }
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_savedKey(key), jsonEncode(saved.map((e) => e.toJson()).toList()));
    } catch (_) {}
  }

  /// For a player that lives on (handed to the floating window): give mpv
  /// its own subtitles and normal speed back. No listeners are told.
  void restoreMpvState() {
    if (!enabled) return;
    final n = _native;
    if (n == null) return;
    n.setProperty('sub-visibility', 'yes').catchError((Object _) {});
    n.setProperty('secondary-sub-visibility', 'yes').catchError((Object _) {});
    if (speed != 1.0) player.setRate(1.0).catchError((Object _) {});
  }

  @override
  void dispose() {
    _posSub?.cancel();
    if (_observing) {
      _observing = false;
      final n = _native;
      if (n != null) {
        // Fire and forget; the player may already be going away.
        n.unobserveProperty('sub-text', waitForInitialization: false).catchError((Object _) {});
        n.unobserveProperty('secondary-sub-text', waitForInitialization: false).catchError((Object _) {});
      }
    }
    super.dispose();
  }
}

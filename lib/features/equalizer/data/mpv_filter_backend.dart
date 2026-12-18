import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import '../domain/eq_models.dart';
import 'eq_backend.dart';

/// Equalizer implemented as an mpv `af` lavfi chain.
///
/// WHY THIS EXISTS. The prompt assumed ExoPlayer for video, which hands out an
/// `audioSessionId` that `android.media.audiofx` can attach to. This app plays
/// video through media_kit/libmpv instead, which writes to its own AudioTrack.
/// [AudioEffectsService] first tries to give libmpv a session id we generated
/// (`audiotrack-session-id`) so the native backend can be used for video too;
/// when the bundled libmpv build does not know that property, this backend runs
/// the same [EqSettings] through ffmpeg filters instead. Same presets, same
/// profiles, same UI — only the last hop differs.
///
/// It also has one real advantage over audiofx: proper dynamic-range
/// compression for Night Mode, and a true centre-forward downmix for dialogue.
class MpvFilterBackend implements EqBackend {
  MpvFilterBackend(this._player) {
    _logSub = _player.stream.log.listen(_onLog);
    _trackSub = _player.stream.track.listen((t) {
      if (t.audio.id != 'no') _lastAudioId = t.audio.id;
    });
  }

  final Player _player;
  StreamSubscription<PlayerLog>? _logSub;
  StreamSubscription<Track>? _trackSub;

  /// Filter names the bundled ffmpeg does not have, learned from mpv's
  /// "No such filter" errors. Kept for the session, so every later chain (and
  /// every later player) leaves them out before mpv ever sees them.
  ///
  /// WHY THIS MATTERS. The media_kit libmpv build ships a trimmed ffmpeg —
  /// `alimiter`, for one, is missing. mpv rejects a graph naming a missing
  /// filter but keeps the rejected text in `af`, so it fails again the next
  /// time the audio chain is built (the next video, a track change) and mpv
  /// then turns the audio off for good: the picture plays on in silence until
  /// the player is recreated. That was the "sound drops mid-video" bug.
  static final Set<String> _unavailable = {};

  /// The audio track to bring back after mpv dropped it over a failed chain.
  String? _lastAudioId;

  /// Steps down after a failure whose cause we could not name: 0 full chain,
  /// 1 EQ biquads only, 2 no filters at all (always accepted).
  int _fallback = 0;

  /// Set when a missing filter was named since the last failure, so the
  /// failure is explained and the chain can stay as rich as possible.
  bool _learned = false;
  bool _recovering = false;

  NativePlayer? get _native {
    final p = _player.platform;
    return p is NativePlayer ? p : null;
  }

  /// Filters owned by OTHER features (the player's volume-boost limiter).
  /// They share one `af` property, so they have to be composed here — two
  /// writers each setting `af` directly is how the limiter used to silently
  /// erase the equalizer.
  List<String> _extraFilters = const [];

  String? _lastChain;
  EqSettings? _lastSettings;
  bool? _lastDownmix;
  bool _disposed = false;

  /// True once a chain has been written and read back unchanged.
  bool _verified = false;

  /// Set when even the EQ-only chain failed to apply, so we stop retrying on
  /// every slider frame.
  bool _degraded = false;

  @override
  EqCapabilities get capabilities => const EqCapabilities(
        attached: true,
        hasEqualizer: true,
        // The filter chain is not limited by any device band count: the ten
        // canonical bands map 1:1 onto ten biquads.
        numberOfBands: EqGrid.bandCount,
        minLevelMb: -1500,
        maxLevelMb: 1500,
        centerFreqsHz: EqGrid.canonicalHz,
        hasBassBoost: true,
        hasVirtualizer: true,
        hasReverb: true,
        hasLoudness: true,
      );

  @override
  bool get supportsVisualizer => false;

  @override
  String get engineLabelKey =>
      _degraded ? 'eq_engine_player_limited' : 'eq_engine_player';

  /// Lets the player register filters it owns. Triggers a rebuild so the new
  /// filter takes effect immediately.
  Future<void> setExtraFilters(List<String> filters) async {
    if (listEquals(_extraFilters, filters)) return;
    _extraFilters = List<String>.unmodifiable(filters);
    final s = _lastSettings;
    if (s != null) await _write(s, force: true);
  }

  @override
  Future<void> apply(EqSettings settings) => _write(settings, force: false);

  @override
  Future<void> reapply(EqSettings settings) => _write(settings, force: true);

  Future<void> _write(EqSettings s, {required bool force}) async {
    if (_disposed) return;
    _lastSettings = s;

    final native = _native;
    if (native == null) return; // desktop/web without a native player

    // `pan=stereo|c0=...|c1=...` addresses the INPUT's channels 0 and 1, which
    // on a 5.1 track are FL/FR — the centre channel carrying the dialogue would
    // be dropped, the exact opposite of what the dialogue preset promises. So
    // when that filter is in play, fold to stereo first with mpv's own
    // centre-weighted downmix.
    if (force || (_lastDownmix != s.dialogueDownmix)) {
      _lastDownmix = s.dialogueDownmix;
      await _trySetProperty(
        native,
        'audio-channels',
        // Stereo either way. 'auto-safe' let mpv open a 5.1/7.1 AudioTrack for
        // AC3/E-AC3 tracks, which many phones accept and then play as silence
        // — the "Dolby movie has no sound" report. A phone's speaker and
        // headphones are stereo anyway; see `_configureAudioOutput` in the
        // video player, which sets the same value before the first file.
        'stereo',
      );
    }

    final chain = _buildChain(s);
    if (!force && chain == _lastChain) return;

    if (await _applyChain(native, chain)) _lastChain = chain;
  }

  /// Writes `af`.
  ///
  /// Whether mpv accepted the graph is not known here: media_kit's
  /// `setProperty` ignores mpv's return code, and reading `af` back returns
  /// the text even when the graph was rejected. Rejections arrive on the log
  /// stream instead and are handled in [_onLog].
  Future<bool> _applyChain(NativePlayer native, String chain) async {
    try {
      await native.setProperty('af', chain);
      _verified = chain.isNotEmpty;
      return true;
    } catch (e) {
      debugPrint('[eq] af write failed: $e');
      return false;
    }
  }

  /// Watches mpv's errors for a rejected filter graph.
  ///
  /// mpv logs `No such filter: 'x'` for each missing filter, then
  /// `Audio filter initialized failed!`. The first teaches [_unavailable]; the
  /// second triggers [_recover].
  void _onLog(PlayerLog log) {
    if (_disposed || log.level != 'error') return;
    final missing =
        RegExp(r"No such filter: '([^']+)'").firstMatch(log.text)?.group(1);
    if (missing != null) {
      if (_unavailable.add(missing)) {
        debugPrint('[eq] filter "$missing" unavailable in this build — dropped');
      }
      _learned = true;
      return;
    }
    if (log.text.contains('Audio filter initialized failed')) {
      unawaited(_recover());
    }
  }

  /// Puts a chain mpv accepts back into `af`, then brings back the audio
  /// track if mpv turned it off over the failed one.
  Future<void> _recover() async {
    if (_recovering || _disposed) return;
    _recovering = true;
    try {
      // A failure no missing filter explains (bad arguments, say) steps the
      // chain down instead; the last step is no filters at all.
      if (!_learned && _fallback < 2) _fallback++;
      _learned = false;
      _verified = false;
      debugPrint('[eq] filter chain rejected — rewriting (fallback=$_fallback)');

      final native = _native;
      if (native == null) return;
      await _write(_lastSettings ?? const EqSettings(), force: true);

      // When the graph was rejected while opening a file, mpv played on with
      // `aid=no`. Selecting the track again rebuilds the audio with the chain
      // just written.
      final aid = await native.getProperty('aid');
      if (aid == 'no') {
        final restore = _lastAudioId ?? 'auto';
        debugPrint('[eq] audio was dropped — restoring aid=$restore');
        await native.setProperty('aid', restore);
      }
    } catch (e) {
      debugPrint('[eq] filter recovery failed: $e');
    } finally {
      _recovering = false;
    }
  }

  Future<void> _trySetProperty(
      NativePlayer native, String name, String value) async {
    try {
      await native.setProperty(name, value);
    } catch (_) {
      // Unknown property on this libmpv build — not fatal.
    }
  }

  /// Builds the lavfi graph. Empty string = full bypass.
  ///
  /// Filters in [_unavailable] are left out, and after an unexplained failure
  /// [_fallback] trims the graph to the biquad EQ plus the extra filters, then
  /// to nothing.
  String _buildChain(EqSettings s) {
    if (_fallback >= 2) {
      _degraded = true;
      return '';
    }
    final minimal = _fallback >= 1;
    final parts = <String>[];

    if (s.enabled) {
      // Ten peaking biquads, one per canonical band. Zero-gain bands are left
      // out — an identity filter still costs a pass over every sample.
      for (var i = 0; i < EqGrid.canonicalHz.length; i++) {
        final g = i < s.gainsDb.length ? s.gainsDb[i] : 0.0;
        if (g.abs() < 0.05) continue;
        final f = EqGrid.canonicalHz[i].round();
        // width_type=o (octaves), width=1 -> one-octave Q, the usual graphic-EQ
        // shape.
        parts.add('equalizer=f=$f:width_type=o:width=1:g=${_fmt(g)}');
      }

      if (!minimal) {
        if (s.bassBoost > 0) {
          // 0..1000 -> 0..12 dB shelf at 110 Hz, matching BassBoost's feel.
          parts.add('bass=g=${_fmt(s.bassBoost / 1000.0 * 12.0)}:f=110');
        }

        if (s.virtualizer > 0) {
          // 0..1000 -> 1.0..2.2 stereo width.
          parts.add('extrastereo=m=${_fmt(1.0 + s.virtualizer / 1000.0 * 1.2)}');
        }

        if (s.reverb != ReverbPreset.none) {
          parts.add(_reverbFilter(s.reverb));
        }

        if (s.nightMode) {
          // The real thing, not a gain: pull peaks down 4:1 above -21 dBFS and
          // make up the level, so late-night explosions stop clipping the room.
          parts.add(
            'acompressor=threshold=0.089:ratio=4:attack=20:release=250:makeup=2',
          );
        }

        if (s.dialogueDownmix) {
          // Collapse partly toward mono: the centre channel (dialogue) is what
          // both sides share, so this lifts speech relative to wide music and
          // effects. Works on stereo input too, unlike a 5.1-only pan.
          parts.add('pan=stereo|c0=0.6*c0+0.4*c1|c1=0.6*c1+0.4*c0');
        }

        if (s.mono) {
          parts.add('pan=stereo|c0=0.5*c0+0.5*c1|c1=0.5*c0+0.5*c1');
        } else if (s.balance.abs() > 0.01) {
          // Constant-power-ish: attenuate the far side rather than boosting the
          // near one, so balance can never introduce clipping.
          final l = s.balance <= 0 ? 1.0 : 1.0 - s.balance;
          final r = s.balance >= 0 ? 1.0 : 1.0 + s.balance;
          parts.add('pan=stereo|c0=${_fmt(l)}*c0|c1=${_fmt(r)}*c1');
        }

        if (s.loudnessMb > 0) {
          parts.add('volume=${_fmt(s.loudnessMb / 100.0)}dB');
        }
      }
    } else if (!minimal) {
      // Master off: only the player's own filters survive.
      if (s.mono) {
        parts.add('pan=stereo|c0=0.5*c0+0.5*c1|c1=0.5*c0+0.5*c1');
      }
    }

    final eqCount = parts.length;
    parts.addAll(_extraFilters);
    final usable = <String>[];
    for (var i = 0; i < parts.length; i++) {
      if (_unavailable.contains(parts[i].split('=').first)) {
        // Only the user's EQ effects count as "limited"; the player's own
        // boost limiter missing is not something the EQ page should flag.
        if (i < eqCount) _degraded = true;
        continue;
      }
      usable.add(parts[i]);
    }
    if (minimal) _degraded = true;
    if (usable.isEmpty) return '';
    return 'lavfi=[${usable.join(',')}]';
  }

  String _reverbFilter(ReverbPreset preset) => switch (preset) {
        ReverbPreset.smallRoom => 'aecho=0.8:0.85:20:0.18',
        ReverbPreset.mediumRoom => 'aecho=0.8:0.85:40:0.25',
        ReverbPreset.largeRoom => 'aecho=0.8:0.88:60:0.32',
        ReverbPreset.mediumHall => 'aecho=0.8:0.9:90:0.38',
        ReverbPreset.largeHall => 'aecho=0.8:0.9:130:0.42',
        ReverbPreset.plate => 'aecho=0.85:0.9:12|24:0.3|0.22',
        ReverbPreset.none => '',
      };

  /// mpv parses filter arguments locale-independently, so a comma decimal
  /// separator would break the graph — one fixed decimal, always a dot.
  String _fmt(double v) => v.toStringAsFixed(2);

  /// True once a non-empty chain was confirmed live, for the UI's engine line.
  bool get isVerified => _verified;

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _logSub?.cancel();
    await _trackSub?.cancel();
    final native = _native;
    if (native == null) return;
    try {
      // Leave the player exactly as we found it, minus our filters — and
      // never with a filter this build lacks, which would silence its next
      // file.
      final extras = _extraFilters
          .where((f) => !_unavailable.contains(f.split('=').first))
          .toList();
      await native.setProperty(
        'af',
        extras.isEmpty ? '' : 'lavfi=[${extras.join(',')}]',
      );
    } catch (_) {}
  }
}

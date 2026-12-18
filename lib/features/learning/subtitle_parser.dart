import 'dart:convert';
import 'dart:io';

class SubLine {
  const SubLine(this.start, this.end, this.text);
  final Duration start;
  final Duration end;
  final String text;
}

/// SRT and WebVTT (the formats people download for learning). ASS/SSA keep
/// styling in every line and are read as plain text of their Dialogue rows.
class SubtitleParser {
  SubtitleParser._();

  static final RegExp _time = RegExp(
    r'(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[,.](\d{1,3})\s*-->\s*(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[,.](\d{1,3})',
  );

  static Future<List<SubLine>> parseFile(String path) async {
    final bytes = await File(path).readAsBytes();
    String text;
    try {
      text = utf8.decode(bytes);
    } catch (_) {
      text = latin1.decode(bytes);
    }
    if (text.startsWith('﻿')) text = text.substring(1);
    final lower = path.toLowerCase();
    if (lower.endsWith('.ass') || lower.endsWith('.ssa')) return _parseAss(text);
    return parseSrtOrVtt(text);
  }

  static Duration _d(String? h, String m, String s, String ms) => Duration(
        hours: int.parse(h ?? '0'),
        minutes: int.parse(m),
        seconds: int.parse(s),
        milliseconds: int.parse(ms.padRight(3, '0')),
      );

  static List<SubLine> parseSrtOrVtt(String text) {
    final out = <SubLine>[];
    final blocks = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split(RegExp(r'\n\s*\n'));
    for (final b in blocks) {
      final lines = b.split('\n');
      for (var i = 0; i < lines.length; i++) {
        final m = _time.firstMatch(lines[i]);
        if (m == null) continue;
        final body = lines
            .sublist(i + 1)
            .map(clean)
            .where((l) => l.isNotEmpty)
            .join(' ');
        if (body.isNotEmpty) {
          out.add(SubLine(
            _d(m.group(1), m.group(2)!, m.group(3)!, m.group(4)!),
            _d(m.group(5), m.group(6)!, m.group(7)!, m.group(8)!),
            body,
          ));
        }
        break;
      }
    }
    out.sort((a, b) => a.start.compareTo(b.start));
    return out;
  }

  static List<SubLine> _parseAss(String text) {
    final out = <SubLine>[];
    final t = RegExp(r'(\d+):(\d{2}):(\d{2})\.(\d{2})');
    Duration p(String s) {
      final m = t.firstMatch(s);
      if (m == null) return Duration.zero;
      return Duration(
        hours: int.parse(m.group(1)!),
        minutes: int.parse(m.group(2)!),
        seconds: int.parse(m.group(3)!),
        milliseconds: int.parse(m.group(4)!) * 10,
      );
    }

    for (final line in text.split('\n')) {
      if (!line.startsWith('Dialogue:')) continue;
      final parts = line.substring(9).split(',');
      if (parts.length < 10) continue;
      final body = clean(parts.sublist(9).join(',').replaceAll(r'\N', ' ').replaceAll(r'\n', ' '));
      if (body.isEmpty) continue;
      out.add(SubLine(p(parts[1]), p(parts[2]), body));
    }
    out.sort((a, b) => a.start.compareTo(b.start));
    return out;
  }

  /// Strips tags (<i>, {\an8}) and extra spaces.
  static String clean(String s) => s
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll(RegExp(r'\{[^}]*\}'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Subtitle files next to [videoPath] with the same base name
  /// (`Movie.srt`, `Movie.en.srt`, `Movie.hi.vtt`…).
  static List<File> sidecars(String videoPath) {
    try {
      final file = File(videoPath);
      final dir = file.parent;
      final name = file.uri.pathSegments.last;
      final dot = name.lastIndexOf('.');
      final base = (dot > 0 ? name.substring(0, dot) : name).toLowerCase();
      final out = <File>[];
      for (final e in dir.listSync(followLinks: false)) {
        if (e is! File) continue;
        final n = e.uri.pathSegments.last.toLowerCase();
        if (!n.startsWith(base)) continue;
        if (n.endsWith('.srt') || n.endsWith('.vtt') || n.endsWith('.ass') || n.endsWith('.ssa')) {
          out.add(e);
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }
}

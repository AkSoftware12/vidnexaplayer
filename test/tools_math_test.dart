import 'package:flutter_test/flutter_test.dart';
import 'package:videoplayer/features/tools/tool_launch.dart';
import 'package:videoplayer/features/tools/tool_math.dart';
import 'package:videoplayer/features/tools/tool_strings.dart';

Duration s(num secs) => Duration(milliseconds: (secs * 1000).round());

void main() {
  group('splitParts', () {
    test('4 min 30 s into 30 s parts → 9 equal parts', () {
      final p = splitParts(s(270), s(30));
      expect(p.length, 9);
      expect(p.every((x) => x.length == s(30)), isTrue);
      expect(p.first.start, Duration.zero);
      expect(p.last.end, s(270));
    });

    test('4 min 12 s into 30 s parts → 9 parts, last 12 s', () {
      final p = splitParts(s(252), s(30));
      expect(p.length, 9);
      expect(p.last.length, s(12));
      expect(p.map((x) => x.number), [1, 2, 3, 4, 5, 6, 7, 8, 9]);
    });

    test('parts are back to back with no gap or overlap', () {
      final p = splitParts(s(3600), s(60));
      expect(p.length, 60);
      for (var i = 1; i < p.length; i++) {
        expect(p[i].start, p[i - 1].end);
      }
    });

    test('1 hour into 90 s parts → 40 parts', () {
      expect(splitParts(s(3600), s(90)).length, 40);
    });

    test('a video shorter than one part is a single part', () {
      final p = splitParts(s(10), s(30));
      expect(p.length, 1);
      expect(p.single.length, s(10));
    });

    test('a tail under 1 s is dropped, 1 s or more is kept', () {
      expect(splitParts(s(60.6), s(30)).length, 2);
      expect(splitParts(s(61), s(30)).length, 3);
    });

    test('a very short video still gives one part', () {
      expect(splitParts(s(0.5), s(30)).length, 1);
    });

    test('nothing for empty input', () {
      expect(splitParts(Duration.zero, s(30)), isEmpty);
      expect(splitParts(s(60), Duration.zero), isEmpty);
    });
  });

  group('estimatePartBytes', () {
    test('WhatsApp quality: about 6–7 MB per 30 s', () {
      final b = estimatePartBytes(s(30), whatsAppQuality: true, total: s(270));
      expect(b / (1024 * 1024), inInclusiveRange(5.5, 7.0));
    });

    test('original quality: the part\'s share of the file', () {
      final b = estimatePartBytes(s(30),
          whatsAppQuality: false, total: s(300), sourceBytes: 100 * 1024 * 1024);
      expect(b, 10 * 1024 * 1024);
    });

    test('original quality without a file size falls back to the bitrate', () {
      final a = estimatePartBytes(s(30), whatsAppQuality: false, total: s(300));
      final b = estimatePartBytes(s(30), whatsAppQuality: true, total: s(300));
      expect(a, b);
    });
  });

  group('compressor', () {
    test('preset targets', () {
      expect(compressTarget(CompressPreset.whatsApp), (720, 1500000));
      expect(compressTarget(CompressPreset.small), (480, 800000));
      expect(compressTarget(CompressPreset.medium), (1080, 4000000));
    });

    test('custom quality slider goes from lowest to highest bitrate', () {
      expect(compressTarget(CompressPreset.custom, customRes: 720, quality: 0), (720, 1000000));
      expect(compressTarget(CompressPreset.custom, customRes: 720, quality: 1), (720, 3000000));
      expect(compressTarget(CompressPreset.custom, customRes: 1080, quality: 0.5), (1080, 4000000));
      expect(compressTarget(CompressPreset.custom, customRes: 480, quality: 9), (480, 1500000));
    });

    test('presets bigger than the video are disabled; Small never is', () {
      expect(presetEnabled(CompressPreset.medium, 720), isFalse);
      expect(presetEnabled(CompressPreset.whatsApp, 720), isTrue);
      expect(presetEnabled(CompressPreset.whatsApp, 480), isFalse);
      expect(presetEnabled(CompressPreset.small, 360), isTrue);
      expect(presetEnabled(CompressPreset.medium, 2160), isTrue);
      expect(presetEnabled(CompressPreset.medium, null), isTrue);
    });

    test('estimate = (video + audio bitrate) × length', () {
      // 10 min at 1.5 Mbps + 128 kbps ≈ 116 MB (decimal bytes 122 100 000).
      final b = estimateCompressedBytes(s(600), 1500000);
      expect(b, ((1500000 + kToolAudioBps) * 600 / 8).round());
    });

    test('estimate never uses more than the source bitrate', () {
      final capped = estimateCompressedBytes(s(60), 4000000, sourceVideoBps: 1000000);
      expect(capped, ((1000000 + kToolAudioBps) * 60 / 8).round());
    });

    test('a 1 hour 1080p file shrinks a lot on WhatsApp preset', () {
      final est = estimateCompressedBytes(s(3600), compressTarget(CompressPreset.whatsApp).$2);
      expect(formatBytes(est), '699 MB');
    });
  });

  group('formatting', () {
    test('formatBytes', () {
      expect(formatBytes(512 * 1024 * 1024), '512 MB');
      expect(formatBytes(1536 * 1024 * 1024), '1.5 GB');
      expect(formatBytes(800 * 1024), '800 KB');
      expect(formatBytes(10), '1 KB');
    });

    test('safeFileName strips characters Android can\'t store', () {
      expect(safeFileName('Movie: Part/1?'), 'Movie Part 1');
      expect(safeFileName('  '), 'Video');
      expect(safeFileName('a' * 120).length, 80);
    });
  });

  test('NEW badge lasts 14 days', () {
    final since = DateTime(2026, 12, 1);
    expect(ToolsNewBadge.isNewAt(since, DateTime(2026, 12, 14, 23)), isTrue);
    expect(ToolsNewBadge.isNewAt(since, DateTime(2026, 12, 15, 1)), isFalse);
  });

  test('every tool string has a Hindi translation', () {
    final missing = ToolStrings.keys.where((k) => !ToolStrings.hasHindi(k)).toList();
    expect(missing, isEmpty);
  });
}

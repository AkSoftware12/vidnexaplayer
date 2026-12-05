/// Pure maths behind the Status Splitter and Video Compressor (no Flutter,
/// so it is unit-tested directly).
library;

/// Audio bitrate both tools ask for (AAC).
const int kToolAudioBps = 128000;

// ------------------------------------------------------------ splitter

/// WhatsApp-quality parts: 720p short side, ~1.6 Mbps video + 128 kbps
/// audio ≈ 6.5 MB per 30-second part.
const int kStatusShortSide = 720;
const int kStatusVideoBps = 1600000;

/// Part lengths offered, in seconds (old WhatsApp, new WhatsApp, Instagram).
const List<int> kStatusPartSeconds = [30, 60, 90];

/// A tail shorter than this is dropped instead of becoming its own part.
const Duration kMinTail = Duration(seconds: 1);

class SplitPart {
  const SplitPart(this.number, this.start, this.end);

  /// 1-based.
  final int number;
  final Duration start;
  final Duration end;
  Duration get length => end - start;
}

/// Cuts [total] into [partLength] pieces. The last piece holds what is
/// left; a leftover under [kMinTail] is dropped (a final frame or two).
List<SplitPart> splitParts(Duration total, Duration partLength) {
  if (total <= Duration.zero || partLength <= Duration.zero) return const [];
  final parts = <SplitPart>[];
  var start = Duration.zero;
  while (start < total) {
    var end = start + partLength;
    if (end > total) end = total;
    if (end - start < kMinTail && parts.isNotEmpty) break;
    parts.add(SplitPart(parts.length + 1, start, end));
    start = end;
  }
  return parts;
}

/// Estimated bytes of one part. With [whatsAppQuality] the encoder's
/// bitrate decides; otherwise the part's share of the source file.
int estimatePartBytes(
  Duration part, {
  required bool whatsAppQuality,
  required Duration total,
  int? sourceBytes,
}) {
  final secs = part.inMilliseconds / 1000;
  if (whatsAppQuality || sourceBytes == null || total <= Duration.zero) {
    return ((kStatusVideoBps + kToolAudioBps) * secs / 8).round();
  }
  return (sourceBytes * part.inMilliseconds / total.inMilliseconds).round();
}

// ---------------------------------------------------------- compressor

enum CompressPreset { whatsApp, small, medium, custom }

/// Short side and video bitrate of the fixed presets.
const Map<CompressPreset, (int, int)> kCompressPresets = {
  CompressPreset.whatsApp: (720, 1500000),
  CompressPreset.small: (480, 800000),
  CompressPreset.medium: (1080, 4000000),
};

/// Custom: resolution → (lowest, highest) video bitrate of the slider.
const Map<int, (int, int)> kCustomBitrates = {
  480: (500000, 1500000),
  720: (1000000, 3000000),
  1080: (2000000, 6000000),
};

/// Short side and video bitrate for a choice. [quality] (0..1) and
/// [customRes] only matter for [CompressPreset.custom].
(int shortSide, int videoBps) compressTarget(
  CompressPreset preset, {
  int customRes = 720,
  double quality = 0.5,
}) {
  if (preset != CompressPreset.custom) return kCompressPresets[preset]!;
  final (lo, hi) = kCustomBitrates[customRes] ?? kCustomBitrates[720]!;
  final q = quality.clamp(0.0, 1.0);
  return (customRes, (lo + (hi - lo) * q).round());
}

/// A preset bigger than the video would upscale it, so it is disabled.
/// "Small" always stays available.
bool presetEnabled(CompressPreset preset, int? sourceShortSide) {
  if (sourceShortSide == null || sourceShortSide <= 0) return true;
  if (preset == CompressPreset.small || preset == CompressPreset.custom) return true;
  return kCompressPresets[preset]!.$1 <= sourceShortSide;
}

/// Estimated output bytes: (video + audio bitrate) × length. The video
/// bitrate never goes above the source's own, when that is known.
int estimateCompressedBytes(
  Duration length,
  int videoBps, {
  int? sourceVideoBps,
}) {
  var v = videoBps;
  if (sourceVideoBps != null && sourceVideoBps > 0 && sourceVideoBps < v) v = sourceVideoBps;
  return ((v + kToolAudioBps) * (length.inMilliseconds / 1000) / 8).round();
}

/// "512 MB", "61 MB", "1.4 GB", "820 KB".
String formatBytes(int bytes) {
  const kb = 1024, mb = kb * 1024, gb = mb * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  if (bytes >= mb) return '${(bytes / mb).round()} MB';
  return '${(bytes / kb).round().clamp(1, 1023)} KB';
}

/// Characters a file name can't hold on Android, replaced by spaces.
String safeFileName(String name) {
  final s = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s.isEmpty) return 'Video';
  return s.length > 80 ? s.substring(0, 80).trim() : s;
}

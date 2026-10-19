import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'media_tools.dart';
import 'video_extras.dart' show VideoT;
import 'vx_ui.dart';

String _videoCodec(String? mime) => switch (mime) {
      'video/avc' => 'H.264 (AVC)',
      'video/hevc' => 'H.265 (HEVC)',
      'video/x-vnd.on2.vp9' => 'VP9',
      'video/x-vnd.on2.vp8' => 'VP8',
      'video/av01' => 'AV1',
      'video/mp4v-es' => 'MPEG-4',
      'video/3gpp' => 'H.263',
      'video/mpeg2' => 'MPEG-2',
      'video/dolby-vision' => 'Dolby Vision',
      null => '',
      _ => mime.replaceFirst('video/', '').toUpperCase(),
    };

String _audioCodec(String? mime) => switch (mime) {
      'audio/mp4a-latm' => 'AAC',
      'audio/eac3' => 'Dolby Digital Plus (E-AC3)',
      'audio/eac3-joc' => 'Dolby Atmos (E-AC3 JOC)',
      'audio/ac3' => 'Dolby Digital (AC3)',
      'audio/ac4' => 'Dolby AC-4',
      'audio/true-hd' => 'Dolby TrueHD',
      'audio/vnd.dts' => 'DTS',
      'audio/vnd.dts.hd' => 'DTS-HD',
      'audio/mpeg' => 'MP3',
      'audio/opus' => 'Opus',
      'audio/vorbis' => 'Vorbis',
      'audio/flac' => 'FLAC',
      'audio/raw' => 'PCM',
      null => '',
      _ => mime.replaceFirst('audio/', '').toUpperCase(),
    };

String _channels(int? c) => switch (c) {
      null => '',
      1 => 'Mono',
      2 => 'Stereo',
      6 => '5.1',
      8 => '7.1',
      _ => '$c',
    };

String _size(int? bytes) {
  if (bytes == null || bytes <= 0) return '';
  const units = ['B', 'KB', 'MB', 'GB'];
  var v = bytes.toDouble();
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(i >= 2 ? 1 : 0)} ${units[i]}';
}

String _bitrate(num? bps) {
  if (bps == null || bps <= 0) return '';
  if (bps >= 1000000) return '${(bps / 1000000).toStringAsFixed(1)} Mbps';
  return '${(bps / 1000).round()} kbps';
}

String _fps(num? fps) {
  if (fps == null || fps <= 0) return '';
  final r = (fps * 100).round() / 100;
  return r == r.roundToDouble() ? '${r.round()} fps' : '$r fps';
}

/// "Internal / Movies", "SD card / WhatsApp Video".
String _location(String path) {
  final parts = path.split('/');
  final folder = parts.length >= 2 ? parts[parts.length - 2] : '';
  final internal = path.startsWith('/storage/emulated/');
  final where = internal ? 'Internal' : (path.startsWith('/storage/') ? 'SD card' : '');
  return [if (where.isNotEmpty) where, if (folder.isNotEmpty) folder].join(' / ');
}

Future<void> showMediaInfoSheet(
  BuildContext context, {
  required String path,
  required Player player,
  required VideoT t,
  required ValueChanged<String> toast,
}) async {
  final info = await MediaTools.instance.mediaInfo(path).catchError((_) => <String, dynamic>{});
  if (!context.mounted) return;

  // media_kit fills gaps the platform extractor leaves (MKV oddities etc.).
  final vt = player.state.track.video;
  final at = player.state.track.audio;
  final w = (info['width'] as int?) ?? player.state.width;
  final h = (info['height'] as int?) ?? player.state.height;
  final rotation = info['rotation'] as int? ?? 0;
  final (rw, rh) = (rotation == 90 || rotation == 270) ? (h, w) : (w, h);
  final transfer = info['colorTransfer'] as int?;
  final videoMime = info['videoMime'] as String?;
  final hdr = videoMime == 'video/dolby-vision'
      ? 'Dolby Vision'
      : transfer == 6
          ? 'HDR10'
          : transfer == 7
              ? 'HLG'
              : t('mi_no');

  final durationMs = (info['durationMs'] as num?)?.toInt() ?? player.state.duration.inMilliseconds;

  final sections = <(IconData, String, List<(String, String)>)>[
    (
      Icons.insert_drive_file_outlined,
      t('mi_file'),
      [
        (t('mi_name'), path.split('/').last),
        (t('mi_size'), _size((info['size'] as num?)?.toInt())),
        (t('mi_duration'), vxTime(Duration(milliseconds: durationMs))),
        (t('mi_location'), _location(path)),
      ],
    ),
    if (videoMime != null || (w ?? 0) > 0)
      (
        Icons.videocam_outlined,
        t('mi_video'),
        [
          (t('mi_resolution'), rw != null && rh != null ? '$rw × $rh' : ''),
          (t('mi_codec'), _videoCodec(videoMime).isNotEmpty ? _videoCodec(videoMime) : (vt.codec ?? '').toUpperCase()),
          (t('mi_fps'), _fps((info['fps'] as num?) ?? (info['fpsFromFrames'] as num?) ?? vt.fps)),
          (t('mi_bitrate'), _bitrate((info['videoBitrate'] as num?) ?? (info['bitrate'] as num?))),
          (t('mi_hdr'), hdr),
        ],
      ),
    if (info['audioMime'] != null || at.id != 'no')
      (
        Icons.volume_up_outlined,
        t('mi_audio'),
        [
          (t('mi_codec'), _audioCodec(info['audioMime'] as String?).isNotEmpty
              ? _audioCodec(info['audioMime'] as String?)
              : (at.codec ?? '').toUpperCase()),
          (t('mi_channels'), _channels((info['channels'] as int?) ?? at.channelscount)),
          (t('mi_sample_rate'), () {
            final sr = (info['sampleRate'] as int?) ?? at.samplerate;
            return sr == null ? '' : '${(sr / 1000).toStringAsFixed(sr % 1000 == 0 ? 0 : 1)} kHz';
          }()),
          (t('mi_bitrate'), _bitrate(info['audioBitrate'] as num?)),
        ],
      ),
  ];

  // Rows the file did not report are left out rather than shown blank.
  String asText() => [
        for (final s in sections) ...[
          s.$2,
          for (final r in s.$3)
            if (r.$2.isNotEmpty) '  ${r.$1}: ${r.$2}',
        ],
      ].join('\n');

  await showVxSheet<void>(
    context,
    title: t('mi_title'),
    actions: [
      IconButton(
        tooltip: t('mi_copy'),
        icon: const Icon(Icons.copy_rounded, color: Colors.white70),
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: asText()));
          toast(t('mi_copied'));
        },
      ),
    ],
    builder: (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final s in sections) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10, top: 6),
            child: Row(
              children: [
                Icon(s.$1, color: VxColors.accent, size: 20),
                const SizedBox(width: 8),
                Text(
                  s.$2,
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    color: VxColors.accent,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          VxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, r) in s.$3.where((r) => r.$2.isNotEmpty).indexed) ...[
                  if (i > 0) const Divider(color: VxColors.border, height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.$1, style: const TextStyle(fontFamily: 'Poppins', color: VxColors.muted, fontSize: 13.5)),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(
                            r.$2,
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontFamily: 'Poppins',
                              color: Colors.white,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
      ],
    ),
  );
}

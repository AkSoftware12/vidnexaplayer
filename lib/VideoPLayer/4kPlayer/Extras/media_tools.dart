import 'dart:async';

import 'package:flutter/services.dart';

/// Dart side of `MediaToolsPlugin.kt`: video frames, clip / audio export
/// (Media3 Transformer), media info and saving audio to Music/Vidnexa.
class MediaTools {
  MediaTools._() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress') {
        _progress.add((call.arguments as num).toDouble());
      }
    });
  }

  static final MediaTools instance = MediaTools._();

  static const MethodChannel _channel =
      MethodChannel('com.vidnexa.videoplayer/media_tools');

  final StreamController<double> _progress = StreamController<double>.broadcast();

  /// Export progress, 0..100.
  Stream<double> get progress => _progress.stream;

  /// [count] JPEG frames evenly spread over [start]..[end], [width] px wide.
  /// [exact] decodes the exact frame (for GIFs) instead of the nearest
  /// keyframe (fine for a timeline strip, and much faster).
  Future<List<Uint8List>> frames(
    String path, {
    Duration start = Duration.zero,
    Duration? end,
    int count = 8,
    int width = 160,
    bool exact = false,
  }) async {
    final list = await _channel.invokeListMethod<Uint8List>('frames', {
      'path': path,
      'startMs': start.inMilliseconds,
      'endMs': end?.inMilliseconds ?? 0,
      'count': count,
      'width': width,
      'exact': exact,
    });
    return list ?? const [];
  }

  Future<Map<String, dynamic>> mediaInfo(String path) async {
    final map = await _channel.invokeMapMethod<String, dynamic>('mediaInfo', {'path': path});
    return map ?? const {};
  }

  /// Writes [start]..[end] of [path] to [out]. [height] scales the video
  /// (null keeps it); [removeVideo] gives an AAC audio file.
  Future<String> export({
    required String path,
    required String out,
    Duration start = Duration.zero,
    Duration? end,
    int? height,
    bool removeAudio = false,
    bool removeVideo = false,
    int? shortSide,
    int? videoBitrate,
  }) async {
    final result = await _channel.invokeMethod<String>('export', {
      'path': path,
      'out': out,
      'startMs': start.inMilliseconds,
      'endMs': end?.inMilliseconds,
      'height': height,
      'removeAudio': removeAudio,
      'removeVideo': removeVideo,
      // [shortSide] caps the smaller side (a portrait video stays portrait);
      // [videoBitrate] is in bits per second.
      'shortSide': shortSide,
      'videoBitrate': videoBitrate,
    });
    return result ?? out;
  }

  /// Copies [path] into Movies/[dir] as [name]. Returns `id` (MediaStore
  /// id, Android 10+), `uri` and `where` (a readable location).
  Future<Map<String, dynamic>> saveVideo(String path, {required String dir, required String name}) async {
    final map = await _channel.invokeMapMethod<String, dynamic>('saveVideo', {
      'path': path,
      'dir': dir,
      'name': name,
    });
    return map ?? const {};
  }

  /// Copies a PNG into Pictures/[dir] as [name]; returns where it went.
  Future<String> saveImage(String path, {required String dir, required String name}) async =>
      await _channel.invokeMethod<String>('saveImage', {'path': path, 'dir': dir, 'name': name}) ?? '';

  /// Opens Movies/[dir] in the Files app; false when the phone can't.
  Future<bool> openFolder(String dir) async =>
      await _channel.invokeMethod<bool>('openFolder', {'dir': dir}) ?? false;

  Future<void> cancel() => _channel.invokeMethod('cancel');

  /// Photo → Status video: [photos] (file paths, in order), each shown for
  /// [perPhoto] with [effect] ('zoom' | 'fade' | 'slide'), [text] on top and
  /// [audio] (file path or content uri) from [audioStart], as a 720×1280 MP4
  /// at [out]. Same [progress] stream and [cancel] as [export]; throws a
  /// PlatformException ('cancelled' / 'export_failed' / 'busy') otherwise.
  Future<String> slideshow({
    required List<String> photos,
    required Duration perPhoto,
    required String effect,
    String? text,
    String? audio,
    Duration audioStart = Duration.zero,
    required String out,
    int? videoBitrate,
  }) async {
    final result = await _channel.invokeMethod<String>('slideshow', {
      'photos': photos,
      'perPhotoMs': perPhoto.inMilliseconds,
      'effect': effect,
      'text': text,
      'audio': audio,
      'audioStartMs': audioStart.inMilliseconds,
      'out': out,
      'videoBitrate': videoBitrate,
    });
    return result ?? out;
  }

  /// Sends a saved video (its MediaStore content uri) straight to WhatsApp.
  /// False when WhatsApp is not installed or the uri is a plain file.
  Future<bool> shareVideoToWhatsApp(String uri) async =>
      await _channel.invokeMethod<bool>('shareVideo', {'uri': uri}) ?? false;

  /// Copies [path] to Music/Vidnexa as [name]; returns where it was saved.
  Future<String> saveAudio(String path, String name) async {
    final where = await _channel.invokeMethod<String>('saveAudio', {
      'path': path,
      'name': name,
    });
    return where ?? '';
  }
}

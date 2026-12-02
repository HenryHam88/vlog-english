import 'package:flutter/services.dart';

import 'user_facing_error.dart';

class MediaExtract {
  static const _channel = MethodChannel('vlog_english/media');

  static Future<String> extractAudio(String src, String dest) async {
    final result = await _channel.invokeMethod<String>('extractAudio', {
      'src': src,
      'dest': dest,
    });
    if (result == null || result.isEmpty) {
      throw CaptionPipelineException('无法从视频中分离音轨。请改用本地 SRT / VTT。');
    }
    return result;
  }

  /// Writes [src] audio between [startMs] and [endMs] into an m4a at [dest].
  static Future<String> sliceAudio({
    required String src,
    required String dest,
    required int startMs,
    required int endMs,
  }) async {
    final result = await _channel.invokeMethod<String>('sliceAudio', {
      'src': src,
      'dest': dest,
      'startMs': startMs,
      'endMs': endMs,
    });
    if (result == null || result.isEmpty) {
      throw CaptionPipelineException('无法按时间切开音轨。');
    }
    return result;
  }

  /// Decodes the audio track of [src] to a 16 kHz mono 16-bit WAV at [dest]
  /// (MediaCodec). Returns the decoded duration in ms.
  static Future<int> decodeToWav(String src, String dest) async {
    try {
      final ms = await _channel.invokeMethod<int>('decodeToWav', {'src': src, 'dest': dest});
      if (ms == null || ms <= 0) {
        throw CaptionPipelineException('解码音轨：解出的音频是空的。');
      }
      return ms;
    } on PlatformException catch (e) {
      throw CaptionPipelineException('解码音轨失败：${e.message ?? e.code}');
    }
  }

  static Future<int?> durationMs(String src) async {
    try {
      final result = await _channel.invokeMethod<int>('audioDurationMs', {
        'src': src,
      });
      if (result == null || result <= 0) return null;
      return result;
    } catch (_) {
      return null;
    }
  }
}

import 'package:flutter/services.dart';

class MediaExtract {
  static const _channel = MethodChannel('vlog_english/media');

  static Future<String> extractAudio(String src, String dest) async {
    final result = await _channel.invokeMethod<String>('extractAudio', {
      'src': src,
      'dest': dest,
    });
    if (result == null || result.isEmpty) {
      throw Exception('无法从视频中分离音轨。请改用本地 SRT / VTT。');
    }
    return result;
  }
}

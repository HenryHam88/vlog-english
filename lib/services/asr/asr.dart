import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../models/models.dart';
import '../settings_store.dart';

class AsrException implements Exception {
  AsrException(this.message);
  final String message;
  @override
  String toString() => message;
}

class AsrClient {
  AsrClient(this._settings, {http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final AppSettings _settings;
  final http.Client _http;

  Future<List<TimedCue>> transcribeFile(String path) async {
    if (!_settings.hasAsr) {
      throw AsrException(
        '还没有配置语音识别。请到「我的 → 模型与识别」填写 ${_settings.asrProvider.label} 的接口和密钥；'
        '也可以直接导入本地 SRT / VTT 字幕。',
      );
    }
    switch (_settings.asrProvider) {
      case AsrProvider.aliyunBailian:
        return _dashscope(path);
      case AsrProvider.openaiWhisper:
      case AsrProvider.groqWhisper:
      case AsrProvider.funasrSenseVoice:
      case AsrProvider.whisperX:
        return _openaiCompatible(path);
      case AsrProvider.deepgram:
        return _deepgram(path);
      case AsrProvider.azureMai:
      case AsrProvider.tencent:
      case AsrProvider.xunfei:
        throw AsrException(
          '${_settings.asrProvider.label} 需要填写已对接好的 OpenAI 兼容或官方 HTTP 地址。'
          '当前还未内置该厂商的专用协议，请将「接口地址」设为可用的转写终结点，或改用本地 SRT。',
        );
    }
  }

  Future<List<TimedCue>> _openaiCompatible(String path) async {
    final base = _settings.effectiveAsrBaseUrl.replaceAll(RegExp(r'/$'), '');
    final uri = Uri.parse(
      base.endsWith('/v1')
          ? '$base/audio/transcriptions'
          : '$base/v1/audio/transcriptions',
    );
    final req = http.MultipartRequest('POST', uri)
      ..headers['Authorization'] = 'Bearer ${_settings.asrKey.trim()}'
      ..fields['model'] = _settings.effectiveAsrModel
      ..fields['response_format'] = 'verbose_json'
      ..fields['timestamp_granularities[]'] = 'segment'
      ..files.add(await http.MultipartFile.fromPath('file', path));
    final streamed = await _http.send(req).timeout(const Duration(minutes: 5));
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw AsrException(_httpError(streamed.statusCode, body));
    }
    return parseVerboseJson(body);
  }

  /// Aliyun DashScope multimodal-generation style request.
  /// If the official schema changes, the error message is shown as-is so it
  /// can be adjusted in settings or a later release.
  Future<List<TimedCue>> _dashscope(String path) async {
    final base = _settings.effectiveAsrBaseUrl.replaceAll(RegExp(r'/$'), '');
    final uri = Uri.parse(
      '$base/api/v1/services/aigc/multimodal-generation/generation',
    );
    final bytes = await File(path).readAsBytes();
    if (bytes.length > 8 * 1024 * 1024) {
      throw AsrException(
        '这段音频超过 8 MB。百炼同步接口适合短音频；请改用 SRT，或在设置里把模型换成 '
        'qwen-audio-3.1-asr-flash-filetrans 并提供可访问的文件地址。',
      );
    }
    final b64 = base64Encode(bytes);
    final name = path.split(RegExp(r'[/\\\\]')).last.toLowerCase();
    final mime = name.endsWith('.wav')
        ? 'audio/wav'
        : name.endsWith('.mp3')
            ? 'audio/mpeg'
            : name.endsWith('.webm')
                ? 'audio/webm'
                : name.endsWith('.ogg') || name.endsWith('.opus')
                    ? 'audio/ogg'
                    : name.endsWith('.3gpp') || name.endsWith('.3gp')
                        ? 'audio/3gpp'
                        : 'audio/mp4';
    final payload = {
      'model': _settings.effectiveAsrModel,
      'input': {
        'messages': [
          {
            'role': 'user',
            'content': [
              {'audio': 'data:$mime;base64,$b64'},
              {'text': 'Transcribe this English audio with sentence timestamps.'},
            ],
          }
        ],
      },
      'parameters': {
        'asr_options': {'enable_words': true, 'language': 'en'},
      },
    };
    final res = await _http
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${_settings.asrKey.trim()}',
            'X-DashScope-DataInspection': 'disable',
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(minutes: 5));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw AsrException(_httpError(res.statusCode, res.body));
    }
    return parseDashScope(res.body);
  }

  Future<List<TimedCue>> _deepgram(String path) async {
    final base = _settings.effectiveAsrBaseUrl.replaceAll(RegExp(r'/$'), '');
    final uri = Uri.parse(
      '$base/v1/listen?model=${Uri.encodeQueryComponent(_settings.effectiveAsrModel)}&smart_format=true&utterances=true',
    );
    final bytes = await File(path).readAsBytes();
    final res = await _http
        .post(
          uri,
          headers: {
            'Authorization': 'Token ${_settings.asrKey.trim()}',
            'Content-Type': 'audio/mp4',
          },
          body: bytes,
        )
        .timeout(const Duration(minutes: 5));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw AsrException(_httpError(res.statusCode, res.body));
    }
    return parseDeepgram(res.body);
  }

  /// OpenAI-style verbose_json (segments with start/end in seconds).
  static List<TimedCue> parseVerboseJson(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return const [];
    final segs = decoded['segments'];
    final cues = <TimedCue>[];
    if (segs is List) {
      var i = 1;
      for (final s in segs) {
        if (s is! Map) continue;
        final text = '${s['text'] ?? ''}'.trim();
        if (text.isEmpty) continue;
        final start = _sec(s['start']);
        var end = _sec(s['end']);
        if (end <= start) end = start + 1;
        cues.add(TimedCue(
          index: i++,
          startMs: (start * 1000).round(),
          endMs: (end * 1000).round(),
          text: text,
        ));
      }
    }
    if (cues.isNotEmpty) return cues;
    final words = decoded['words'];
    if (words is List) {
      return _groupWords(words);
    }
    final text = '${decoded['text'] ?? ''}'.trim();
    if (text.isNotEmpty) {
      return [TimedCue(index: 1, startMs: 0, endMs: 1000, text: text)];
    }
    return const [];
  }

  static List<TimedCue> parseDashScope(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return const [];
    // Try common locations: output.choices / output.sentences / output.text
    final output = decoded['output'];
    dynamic sentences;
    if (output is Map) {
      sentences = output['sentences'] ?? output['result'] ?? output['results'];
      if (sentences == null) {
        final choices = output['choices'];
        if (choices is List && choices.isNotEmpty) {
          final msg = choices.first['message'];
          if (msg is Map) {
            final content = msg['content'];
            if (content is List) {
              for (final c in content) {
                if (c is Map && c['text'] != null) {
                  final maybe = c['text'].toString();
                  try {
                    return parseVerboseJson(maybe);
                  } catch (_) {
                    final text = maybe.trim();
                    if (text.isNotEmpty) {
                      return [TimedCue(index: 1, startMs: 0, endMs: 1000, text: text)];
                    }
                  }
                }
              }
            } else if (content is String) {
              try {
                return parseVerboseJson(content);
              } catch (_) {
                return [
                  TimedCue(index: 1, startMs: 0, endMs: 1000, text: content.trim()),
                ];
              }
            }
          }
        }
      }
    }
    sentences ??= decoded['sentences'] ?? decoded['result'];
    if (sentences is List) {
      final cues = <TimedCue>[];
      var i = 1;
      for (final s in sentences) {
        if (s is! Map) continue;
        final text = '${s['text'] ?? s['sentence'] ?? ''}'.trim();
        if (text.isEmpty) continue;
        // official fields are begin_time / end_time in ms
        final startMs = _ms(s['begin_time'] ?? s['start_ms'] ?? s['start']);
        var endMs = _ms(s['end_time'] ?? s['end_ms'] ?? s['end']);
        if (endMs <= startMs) endMs = startMs + 1000;
        cues.add(TimedCue(index: i++, startMs: startMs, endMs: endMs, text: text));
      }
      if (cues.isNotEmpty) return cues;
    }
    throw AsrException('识别接口已返回内容，但没有找到带时间戳的句子。请改用 SRT，或检查模型是否支持 begin_time/end_time。');
  }

  static List<TimedCue> parseDeepgram(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return const [];
    final results = decoded['results'];
    final utterances = results is Map ? results['utterances'] : null;
    if (utterances is List && utterances.isNotEmpty) {
      final cues = <TimedCue>[];
      var i = 1;
      for (final u in utterances) {
        if (u is! Map) continue;
        final text = '${u['transcript'] ?? ''}'.trim();
        if (text.isEmpty) continue;
        final start = _sec(u['start']);
        var end = _sec(u['end']);
        if (end <= start) end = start + 1;
        cues.add(TimedCue(
          index: i++,
          startMs: (start * 1000).round(),
          endMs: (end * 1000).round(),
          text: text,
        ));
      }
      return cues;
    }
    return const [];
  }

  static List<TimedCue> _groupWords(List words) {
    final cues = <TimedCue>[];
    final buf = <String>[];
    int? start;
    int lastEnd = 0;
    var i = 1;
    void flush() {
      if (buf.isEmpty || start == null) return;
      cues.add(TimedCue(
        index: i++,
        startMs: start!,
        endMs: lastEnd <= start! ? start! + 800 : lastEnd,
        text: buf.join(' '),
      ));
      buf.clear();
      start = null;
    }

    for (final w in words) {
      if (w is! Map) continue;
      final token = '${w['word'] ?? w['text'] ?? ''}'.trim();
      if (token.isEmpty) continue;
      final s = (_sec(w['start']) * 1000).round();
      final e = (_sec(w['end']) * 1000).round();
      start ??= s;
      // new sentence on punctuation or long gap
      if (buf.isNotEmpty && (s - lastEnd > 700 || RegExp(r'[.!?]$').hasMatch(buf.last))) {
        flush();
        start = s;
      }
      buf.add(token);
      lastEnd = e;
    }
    flush();
    return cues;
  }

  static double _sec(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  static int _ms(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is num) {
      // treat small numbers as seconds
      return v > 10000 || v.truncate() != v ? v.round() : (v * (v < 1000 ? 1000 : 1)).round();
    }
    return int.tryParse(v.toString()) ?? (double.tryParse(v.toString()) ?? 0).round();
  }

  static String _httpError(int status, String body) {
    if (status == 401 || status == 403) {
      return '语音识别密钥无效或没有权限（$status）。';
    }
    var snippet = body.trim();
    if (snippet.length > 280) snippet = '${snippet.substring(0, 280)}…';
    return '语音识别失败（$status）。$snippet';
  }
}

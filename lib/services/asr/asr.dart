import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../../models/models.dart';
import '../models_config/api_error.dart';
import '../models_config/model_config.dart';
import '../settings_store.dart';

class AsrException implements Exception {
  AsrException(this.message, {this.kind});
  factory AsrException.from(ModelApiException e) => AsrException(e.message, kind: e.kind);
  final String message;
  final ApiErrorKind? kind;
  @override
  String toString() => message;
}

/// Output of one transcription call.
class AsrResult {
  const AsrResult({
    required this.cues,
    required this.timed,
    required this.text,
    required this.latencyMs,
  });

  final List<TimedCue> cues;

  /// False when the provider returned plain text only (no segment times).
  /// The pipeline then transcribes shorter windows and spreads sentences
  /// over each window so the roller still follows playback.
  final bool timed;
  final String text;
  final int latencyMs;
}

class AsrClient {
  AsrClient(this._target, {http.Client? httpClient})
      : _http = httpClient ?? debugHttpClient ?? http.Client();

  /// Test hook: route every ASR request through this client.
  static http.Client? debugHttpClient;

  /// Builds a client for the ASR role, or throws a Chinese explanation.
  factory AsrClient.forSettings(AppSettings settings, {http.Client? httpClient}) {
    final target = settings.resolve(ModelRole.asr);
    if (target == null) {
      throw AsrException(
        '还没有配置语音识别。请到「我的 → 模型与识别」给「语音识别」选一个已填密钥的服务商和模型；'
        '也可以直接导入本地 SRT / VTT 字幕。',
      );
    }
    return AsrClient(target, httpClient: httpClient);
  }

  final ResolvedModel _target;
  final http.Client _http;

  ResolvedModel get target => _target;

  /// Largest single upload this provider accepts comfortably.
  int get maxUploadBytes => switch (_target.format) {
        ApiFormat.dashscope => _target.model.contains('filetrans') ? 100 << 20 : 7 << 20,
        ApiFormat.openai => 20 << 20,
        ApiFormat.deepgram => 100 << 20,
      };

  Future<List<TimedCue>> transcribeFile(String path) async => (await transcribe(path)).cues;

  Future<AsrResult> transcribe(String path) async {
    final sw = Stopwatch()..start();
    try {
      final (cues, timed, text) = switch (_target.format) {
        ApiFormat.dashscope => await _dashscope(path),
        ApiFormat.openai => await _openaiCompatible(path),
        ApiFormat.deepgram => await _deepgram(path),
      };
      return AsrResult(cues: cues, timed: timed, text: text, latencyMs: sw.elapsedMilliseconds);
    } on AsrException {
      rethrow;
    } catch (e) {
      throw AsrException.from(transportFailure(e, what: '语音识别'));
    }
  }

  static String _mimeFor(String path) {
    final name = path.split(RegExp(r'[/\\\\]')).last.toLowerCase();
    if (name.endsWith('.wav')) return 'audio/wav';
    if (name.endsWith('.mp3')) return 'audio/mpeg';
    if (name.endsWith('.webm')) return 'audio/webm';
    if (name.endsWith('.ogg') || name.endsWith('.opus')) return 'audio/ogg';
    if (name.endsWith('.3gp') || name.endsWith('.3gpp')) return 'audio/3gpp';
    return 'audio/mp4';
  }

  Future<(List<TimedCue>, bool, String)> _openaiCompatible(String path) async {
    final uri = buildEndpoint(_target.baseUrl, '/audio/transcriptions');
    Future<http.StreamedResponse> send({required bool verbose}) async {
      final mime = _mimeFor(path).split('/');
      final req = http.MultipartRequest('POST', uri)
        ..headers['Authorization'] = 'Bearer ${_target.apiKey}'
        ..fields['model'] = _target.model
        ..fields['language'] = 'en'
        ..files.add(await http.MultipartFile.fromPath(
          'file',
          path,
          contentType: MediaType(mime.first, mime.last),
        ));
      if (verbose) {
        req.fields['response_format'] = 'verbose_json';
        req.fields['timestamp_granularities[]'] = 'segment';
      } else {
        req.fields['response_format'] = 'json';
      }
      return _http.send(req).timeout(const Duration(minutes: 5));
    }

    var res = await send(verbose: true);
    var body = await res.stream.bytesToString().timeout(const Duration(minutes: 5));
    if (res.statusCode == 400 || res.statusCode == 422) {
      // Some gateways (and qwen-asr behind new-api) reject verbose_json.
      res = await send(verbose: false);
      body = await res.stream.bytesToString().timeout(const Duration(minutes: 5));
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw AsrException.from(httpFailure(res.statusCode, body, what: '语音识别'));
    }
    return parseOpenAiBody(body);
  }

  /// Parses an OpenAI-style body. Returns (cues, timed, text).
  static (List<TimedCue>, bool, String) parseOpenAiBody(String body) {
    final trimmed = body.trim();
    if (!trimmed.startsWith('{')) {
      // response_format=text
      return (const <TimedCue>[], false, trimmed);
    }
    final decoded = jsonDecode(trimmed);
    final text = decoded is Map ? '${decoded['text'] ?? ''}'.trim() : '';
    final timedCues = parseVerboseJson(trimmed, allowUntimed: false);
    if (timedCues.isNotEmpty) return (timedCues, true, text);
    return (const <TimedCue>[], false, text);
  }

  Future<(List<TimedCue>, bool, String)> _dashscope(String path) async {
    final base = _target.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse(
      '$base/api/v1/services/aigc/multimodal-generation/generation',
    );
    final bytes = await File(path).readAsBytes();
    if (bytes.length > 8 * 1024 * 1024) {
      throw AsrException(
        '这段音频超过 8 MB。百炼同步接口适合短音频；请改用 SRT，或把模型换成 '
        'qwen-audio-3.1-asr-flash-filetrans。',
      );
    }
    final b64 = base64Encode(bytes);
    final mime = _mimeFor(path);
    final payload = {
      'model': _target.model,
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
            'Authorization': 'Bearer ${_target.apiKey}',
            'X-DashScope-DataInspection': 'disable',
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(minutes: 5));
    final body = utf8.decode(res.bodyBytes, allowMalformed: true);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw AsrException.from(httpFailure(res.statusCode, body, what: '语音识别'));
    }
    try {
      final cues = parseDashScope(body);
      final timed = !(cues.length == 1 && cues.first.startMs == 0 && cues.first.endMs == 1000);
      return (timed ? cues : const <TimedCue>[], timed, cues.map((c) => c.text).join(' '));
    } on AsrException {
      return (const <TimedCue>[], false, '');
    }
  }

  Future<(List<TimedCue>, bool, String)> _deepgram(String path) async {
    final base = _target.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse(
      '$base/v1/listen?model=${Uri.encodeQueryComponent(_target.model)}&smart_format=true&utterances=true&language=en',
    );
    final bytes = await File(path).readAsBytes();
    final res = await _http
        .post(
          uri,
          headers: {
            'Authorization': 'Token ${_target.apiKey}',
            'Content-Type': _mimeFor(path),
          },
          body: bytes,
        )
        .timeout(const Duration(minutes: 5));
    final body = utf8.decode(res.bodyBytes, allowMalformed: true);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw AsrException.from(httpFailure(res.statusCode, body, what: '语音识别'));
    }
    final cues = parseDeepgram(body);
    return (cues, cues.isNotEmpty, cues.map((c) => c.text).join(' '));
  }

  /// OpenAI-style verbose_json (segments with start/end in seconds).
  static List<TimedCue> parseVerboseJson(String body, {bool allowUntimed = true}) {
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
    if (allowUntimed && text.isNotEmpty) {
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


}

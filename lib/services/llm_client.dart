import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';
import 'organize_json.dart';
import 'models_config/api_error.dart';
import 'models_config/model_config.dart';
import 'settings_store.dart';

class LlmException implements Exception {
  LlmException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ChatTurn {
  const ChatTurn({required this.role, required this.content});
  final String role; // user / assistant
  final String content;
}

/// Result of a single chat call, with latency for the 测试连接 card.
class ChatReply {
  const ChatReply(this.content, this.latencyMs);
  final String content;
  final int latencyMs;
}

/// OpenAI-compatible chat client. Which provider/model it talks to comes from
/// the role bindings in [AppSettings] (organize / tutor / tutorDeep).
class LlmClient {
  LlmClient(this._settings, {http.Client? httpClient})
      : _http = httpClient ?? debugHttpClient ?? http.Client();

  /// Widget tests inject a fake transport here.
  static http.Client? debugHttpClient;

  final AppSettings _settings;
  final http.Client _http;

  static const _notConfigured =
      '还没有设置对话模型。请到「我的 → 模型与识别 → 模型分配」选择服务商和模型。';

  /// Translate / lightly clean already-timed English. Does not touch timestamps.
  Future<List<OrganizePatch>> organize({
    required List<Sentence> batch,
  }) async {
    final target = _settings.resolve(ModelRole.organize);
    if (target == null) throw LlmException(_notConfigured);
    final items = [
      for (final s in batch)
        {'id': s.id, 'en': s.enText},
    ];
    const system = '''
You are cleaning and translating already-timed English captions for a language-learning app.
Rules:
- Return a JSON object: {"sentences":[{"id":"...","en":"...","zh":"..."}]}.
- Keep every input id. Do not add or drop ids.
- "en" may be lightly cleaned (fix obvious OCR/ASR typos, normalize punctuation) but must keep the same meaning and must stay one caption.
- "zh" is a concise Simplified Chinese translation of that caption.
- Do not invent timestamps. Do not merge or split captions. Do not add commentary.
''';
    final content = jsonEncode({'sentences': items});
    final reply = await chat(
      target,
      temperature: 0.2,
      messages: [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': content},
      ],
      jsonMode: true,
    );
    return OrganizeJson.parse(reply.content);
  }

  Future<String> tutor({
    required String userMessage,
    required List<ChatTurn> history,
    required String context,
    bool deeper = false,
  }) async {
    final target = _settings.resolve(deeper ? ModelRole.tutorDeep : ModelRole.tutor);
    if (target == null) throw LlmException(_notConfigured);
    const system = '''
你是「看片跟读」里的伴学老师。学员正在看一段英文视频。
请用简明的简体中文回答，必要时引用英文原句。
你可以：讲解当前句子、解释单词或短语、对比用法、给出 1–3 条「值得学」的表达建议。
当你建议闪卡时，使用这样的 JSON 代码块（可附在回答末尾，普通讲解仍用自然语言）：
```json
{"suggest_cards":[{"front":"word or phrase","back_zh":"简明中文","example_en":"optional","example_zh":"optional"}]}
```
不要主动把建议当成已添加的卡片。必须等学员确认。
不要编造视频里没出现的字幕时间轴。如果信息不足，就直接说你不知道。
''';
    final messages = <Map<String, String>>[
      {'role': 'system', 'content': '$system\n\n【当前视频上下文】\n$context'},
      for (final t in history) {'role': t.role, 'content': t.content},
      {'role': 'user', 'content': userMessage},
    ];
    final reply = await chat(target, temperature: 0.7, messages: messages, jsonMode: false);
    return reply.content;
  }

  /// One chat completion. Thinking is switched off where the endpoint accepts
  /// it; endpoints that reject the extra fields are retried without them.
  Future<ChatReply> chat(
    ResolvedModel target, {
    required double temperature,
    required List<Map<String, String>> messages,
    bool jsonMode = false,
    int? maxTokens,
    Duration timeout = const Duration(seconds: 90),
    String what = '调用对话模型',
  }) async {
    final body = <String, dynamic>{
      'model': target.model,
      'temperature': temperature,
      'messages': messages,
      'stream': false,
      'max_tokens': ?maxTokens,
      if (jsonMode) 'response_format': {'type': 'json_object'},
    };
    final uri = buildEndpoint(target.baseUrl, '/chat/completions');
    final headers = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ${target.apiKey}',
      'Accept': 'application/json',
    };
    final sw = Stopwatch()..start();
    try {
      Future<http.Response> send(Map<String, dynamic> b) =>
          _http.post(uri, headers: headers, body: jsonEncode(b)).timeout(timeout);
      final noThinking = Map<String, dynamic>.from(body)
        ..['thinking'] = {'type': 'disabled'}
        ..['enable_thinking'] = false;
      var res = await send(noThinking);
      if (res.statusCode == 400 || res.statusCode == 422) {
        res = await send(body);
      }
      if (res.statusCode == 400 && jsonMode) {
        res = await send(Map.of(body)..remove('response_format'));
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw httpFailure(res.statusCode, utf8.decode(res.bodyBytes, allowMalformed: true), what: what);
      }
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map) {
        final choices = decoded['choices'];
        if (choices is List && choices.isNotEmpty) {
          final msg = choices.first['message'];
          if (msg is Map && msg['content'] != null && '${msg['content']}'.trim().isNotEmpty) {
            return ChatReply('${msg['content']}', sw.elapsedMilliseconds);
          }
        }
      }
      throw ModelApiException(ApiErrorKind.unknown, '$what失败：模型没有返回内容。');
    } catch (e) {
      throw transportFailure(e, what: what);
    }
  }
}

class SuggestedCard {
  const SuggestedCard({
    required this.front,
    required this.backZh,
    this.exampleEn,
    this.exampleZh,
  });
  final String front;
  final String backZh;
  final String? exampleEn;
  final String? exampleZh;

  /// The reply as shown to the learner: the machine-readable
  /// ```json {"suggest_cards": …}``` block is removed (it becomes cards).
  static String displayText(String reply) {
    final out = reply
        .replaceAll(RegExp(r'```json\s*\{[\s\S]*?"suggest_cards"[\s\S]*?```', caseSensitive: false), '')
        .trim();
    return out.isEmpty ? '（已整理出可加入闪卡的表达，见下方）' : out;
  }

  static List<SuggestedCard> extract(String reply) {
    final out = <SuggestedCard>[];
    final fence = RegExp(r'```json\s*([\s\S]*?)\s*```', caseSensitive: false);
    final blobs = <String>[];
    for (final m in fence.allMatches(reply)) {
      blobs.add(m.group(1)!);
    }
    if (blobs.isEmpty) {
      final mapStart = reply.indexOf('{');
      final mapEnd = reply.lastIndexOf('}');
      if (mapStart != -1 && mapEnd > mapStart) {
        blobs.add(reply.substring(mapStart, mapEnd + 1));
      }
    }
    for (final blob in blobs) {
      try {
        final decoded = jsonDecode(blob);
        final list = decoded is Map ? decoded['suggest_cards'] : decoded;
        if (list is! List) continue;
        for (final item in list) {
          if (item is! Map) continue;
          final front = '${item['front'] ?? item['en'] ?? ''}'.trim();
          final back = '${item['back_zh'] ?? item['zh'] ?? ''}'.trim();
          if (front.isEmpty || back.isEmpty) continue;
          out.add(
            SuggestedCard(
              front: front,
              backZh: back,
              exampleEn: item['example_en']?.toString(),
              exampleZh: item['example_zh']?.toString(),
            ),
          );
        }
      } catch (_) {}
    }
    return out;
  }
}

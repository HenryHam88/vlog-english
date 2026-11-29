import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';
import 'organize_json.dart';
import 'settings_store.dart';

class DeepseekException implements Exception {
  DeepseekException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ChatTurn {
  const ChatTurn({required this.role, required this.content});
  final String role; // user / assistant
  final String content;
}

class DeepseekClient {
  DeepseekClient(this._settings, {http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final AppSettings _settings;
  final http.Client _http;

  Uri get _endpoint {
    final base = _settings.deepseekBaseUrl.trim().replaceAll(RegExp(r'/$'), '');
    final path = base.endsWith('/v1') ? '/chat/completions' : '/v1/chat/completions';
    return Uri.parse('$base$path');
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${_settings.deepseekKey.trim()}',
        'Accept': 'application/json',
      };

  /// Translate / lightly clean already-timed English. Does not touch timestamps.
  Future<List<OrganizePatch>> organize({
    required List<Sentence> batch,
  }) async {
    if (!_settings.hasDeepseek) {
      throw DeepseekException('还没有填写 DeepSeek API Key。请到「我的 → 模型与识别」中配置。');
    }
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
    final raw = await _chat(
      model: _settings.organizeModel,
      temperature: 0.2,
      messages: [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': content},
      ],
      jsonMode: true,
    );
    return OrganizeJson.parse(raw);
  }

  Future<String> tutor({
    required String userMessage,
    required List<ChatTurn> history,
    required String context,
    bool deeper = false,
  }) async {
    if (!_settings.hasDeepseek) {
      throw DeepseekException('还没有填写 DeepSeek API Key。请到「我的 → 模型与识别」中配置。');
    }
    final model = deeper ? 'deepseek-v4-pro' : _settings.effectiveTutorModel;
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
    return _chat(model: model, temperature: 0.7, messages: messages, jsonMode: false);
  }

  Future<String> _chat({
    required String model,
    required double temperature,
    required List<Map<String, String>> messages,
    required bool jsonMode,
  }) async {
    final body = <String, dynamic>{
      'model': model,
      'temperature': temperature,
      'messages': messages,
      'stream': false,
    };
    if (jsonMode) {
      body['response_format'] = {'type': 'json_object'};
    }
    return _postWithThinkingFallback(body);
  }

  Future<String> _postWithThinkingFallback(Map<String, dynamic> body) async {
    Future<http.Response> send(Map<String, dynamic> b) {
      return _http
          .post(_endpoint, headers: _headers, body: jsonEncode(b))
          .timeout(const Duration(seconds: 60));
    }

    final withThinking = Map<String, dynamic>.from(body)
      ..['thinking'] = {'type': 'disabled'};
    var res = await send(withThinking);
    if (res.statusCode == 400) {
      // Some endpoints reject unknown fields; retry without thinking.
      res = await send(body);
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw DeepseekException(_friendlyError(res.statusCode, res.body));
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! Map) {
      throw DeepseekException('模型返回了无法解析的内容。');
    }
    final choices = decoded['choices'];
    if (choices is List && choices.isNotEmpty) {
      final msg = choices.first['message'];
      if (msg is Map && msg['content'] != null) {
        return msg['content'].toString();
      }
    }
    throw DeepseekException('模型没有返回内容。');
  }

  static String _friendlyError(int status, String body) {
    if (status == 401 || status == 403) {
      return 'API Key 无效或没有权限（$status）。请检查「我的 → 模型与识别」。';
    }
    if (status == 429) {
      return '请求过多（429），请稍后再试。';
    }
    if (status >= 500) {
      return 'DeepSeek 服务暂时不可用（$status），请稍后再试。';
    }
    var snippet = body.trim();
    if (snippet.length > 240) snippet = '${snippet.substring(0, 240)}…';
    return '请求失败（$status）。$snippet';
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

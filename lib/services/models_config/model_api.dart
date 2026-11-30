import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../asr/asr.dart';
import '../llm_client.dart';
import '../settings_store.dart';
import 'api_error.dart';
import 'model_config.dart';

/// Outcome of 测试连接, shown as a card under the button.
class ConnectionTestResult {
  const ConnectionTestResult({
    required this.ok,
    required this.title,
    required this.detail,
    this.latencyMs,
    this.kind,
  });

  final bool ok;
  final String title; // e.g. 连接成功 · 812 ms
  final String detail; // model reply / transcript / Chinese error
  final int? latencyMs;
  final ApiErrorKind? kind;
}

/// Provider-level calls used by the settings UI: list models and test.
class ModelApi {
  ModelApi({http.Client? httpClient})
      : _http = httpClient ?? debugHttpClient ?? http.Client();

  /// Widget tests inject a fake transport here.
  static http.Client? debugHttpClient;
  final http.Client _http;

  /// GET {base}/models (OpenAI format). Returns sorted ids.
  Future<List<String>> fetchModels(ModelProvider p) async {
    if (!p.format.supportsModelList) {
      throw ModelApiException(
        ApiErrorKind.rejected,
        '${p.format.label} 没有公开的模型列表接口。请从常用模型里选，或手动输入模型名。',
      );
    }
    if (p.baseUrl.trim().isEmpty) {
      throw ModelApiException(ApiErrorKind.modelOrPath, '先填写接口地址。');
    }
    try {
      final uri = buildEndpoint(p.baseUrl, '/models');
      final res = await _http.get(uri, headers: {
        if (p.hasKey) 'Authorization': 'Bearer ${p.apiKey.trim()}',
        'Accept': 'application/json',
      }).timeout(const Duration(seconds: 20));
      final body = utf8.decode(res.bodyBytes, allowMalformed: true);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw httpFailure(res.statusCode, body, what: '拉取模型');
      }
      return parseModelList(body);
    } catch (e) {
      throw transportFailure(e, what: '拉取模型');
    }
  }

  static List<String> parseModelList(String body) {
    final d = jsonDecode(body);
    final list = d is Map ? (d['data'] ?? d['models']) : d;
    if (list is! List) {
      throw ModelApiException(ApiErrorKind.modelOrPath, '拉取模型失败：返回内容里没有模型列表。');
    }
    final ids = <String>{};
    for (final m in list) {
      if (m is Map && (m['id'] ?? m['name']) != null) {
        ids.add('${m['id'] ?? m['name']}');
      } else if (m is String) {
        ids.add(m);
      }
    }
    final out = ids.toList()..sort();
    return out;
  }

  /// Chat models: a tiny completion. ASR models: transcribe [asrSamplePath].
  Future<ConnectionTestResult> test(
    ModelProvider p,
    String model, {
    required bool asr,
    String? asrSamplePath,
  }) async {
    if (!p.isConfigured) {
      return const ConnectionTestResult(
        ok: false,
        title: '还不能测试',
        detail: '先填写接口地址和密钥。',
        kind: ApiErrorKind.auth,
      );
    }
    if (model.trim().isEmpty) {
      return const ConnectionTestResult(ok: false, title: '还不能测试', detail: '先选一个模型。');
    }
    final target = ResolvedModel(provider: p, model: model.trim());
    try {
      if (asr) {
        if (asrSamplePath == null || !File(asrSamplePath).existsSync()) {
          return const ConnectionTestResult(ok: false, title: '测试失败', detail: '缺少测试音频。');
        }
        final r = await AsrClient(target, httpClient: _http).transcribe(asrSamplePath);
        final text = r.text.isNotEmpty ? r.text : r.cues.map((c) => c.text).join(' ');
        if (text.trim().isEmpty) {
          return ConnectionTestResult(
            ok: false,
            title: '能连上，但没有识别出文字',
            detail: '服务商返回了空结果。这个模型可能不是语音识别模型。',
            latencyMs: r.latencyMs,
          );
        }
        return ConnectionTestResult(
          ok: true,
          title: '识别成功 · ${r.latencyMs} ms',
          detail: '「${text.trim()}」${r.timed ? '' : '\n（这个模型只返回文字、不带时间戳；转写时应用会按小段估算时间。）'}',
          latencyMs: r.latencyMs,
        );
      }
      if (!p.format.supportsChat) {
        return ConnectionTestResult(
          ok: false,
          title: '不支持对话',
          detail: '${p.format.label} 只用于语音识别。',
        );
      }
      final reply = await LlmClient(AppSettings(), httpClient: _http).chat(
        target,
        temperature: 0,
        maxTokens: 16,
        timeout: const Duration(seconds: 45),
        messages: const [
          {'role': 'user', 'content': 'Reply with the single word: OK'},
        ],
        what: '测试对话模型',
      );
      final t = reply.content.trim();
      return ConnectionTestResult(
        ok: true,
        title: '连接成功 · ${reply.latencyMs} ms',
        detail: '模型回复：${t.length > 80 ? '${t.substring(0, 80)}…' : t}',
        latencyMs: reply.latencyMs,
      );
    } on ModelApiException catch (e) {
      return ConnectionTestResult(ok: false, title: _titleFor(e.kind), detail: e.message, kind: e.kind);
    } on AsrException catch (e) {
      return ConnectionTestResult(
        ok: false,
        title: e.kind == null ? '测试失败' : _titleFor(e.kind!),
        detail: e.message,
        kind: e.kind,
      );
    } catch (e) {
      final f = transportFailure(e, what: '测试');
      return ConnectionTestResult(ok: false, title: _titleFor(f.kind), detail: f.message, kind: f.kind);
    }
  }

  static String _titleFor(ApiErrorKind k) => switch (k) {
        ApiErrorKind.auth => '密钥或权限有问题',
        ApiErrorKind.modelOrPath => '模型或地址不对',
        ApiErrorKind.rejected => '请求被拒绝',
        ApiErrorKind.rateLimit => '被限流',
        ApiErrorKind.server => '服务商出错',
        ApiErrorKind.network => '网络不通',
        ApiErrorKind.timeout => '超时',
        ApiErrorKind.unknown => '测试失败',
      };
}

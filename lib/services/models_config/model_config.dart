// Canonical model configuration (v0.1.3+). See docs/architecture.md
// "模型配置（固定结构）". Two layers only:
//   1. Providers: where to call (format, base URL, key, saved model ids).
//   2. Roles: which provider + model each job uses (organize / tutor / deep / ASR).
// Do not add per-feature settings sheets; extend these two layers instead.

import 'dart:convert';

/// Wire format a provider speaks. It decides the request shape, not the vendor.
enum ApiFormat {
  /// OpenAI compatible: GET /models, POST /chat/completions,
  /// POST /audio/transcriptions (multipart). DeepSeek, OpenAI, Groq,
  /// new-api / one-api gateways, self-hosted FunASR / WhisperX gateways.
  openai,

  /// Aliyun Bailian DashScope native multimodal-generation (ASR only).
  dashscope,

  /// Deepgram /v1/listen (ASR only).
  deepgram,
}

extension ApiFormatX on ApiFormat {
  String get label => switch (this) {
        ApiFormat.openai => 'OpenAI 兼容',
        ApiFormat.dashscope => '百炼 DashScope',
        ApiFormat.deepgram => 'Deepgram',
      };

  bool get supportsChat => this == ApiFormat.openai;
  bool get supportsModelList => this == ApiFormat.openai;
}

enum ModelRole { organize, tutor, tutorDeep, asr }

extension ModelRoleX on ModelRole {
  String get label => switch (this) {
        ModelRole.organize => '整理与翻译',
        ModelRole.tutor => '伴学对话',
        ModelRole.tutorDeep => '讲这句（深入）',
        ModelRole.asr => '语音识别',
      };

  String get hint => switch (this) {
        ModelRole.organize => '把字幕清理成句子并翻译成中文，时间轴不变。选便宜、快、听话的对话模型。',
        ModelRole.tutor => '播放页「AI 伴学」的日常问答。',
        ModelRole.tutorDeep => '「讲这句」等需要更细讲解时使用；不设置就沿用伴学对话。',
        ModelRole.asr => '没有公开字幕时，把视频音轨转成带时间的英文句子。',
      };

  bool get isAsr => this == ModelRole.asr;
}

class ModelProvider {
  ModelProvider({
    required this.id,
    required this.name,
    required this.format,
    required this.baseUrl,
    this.apiKey = '',
    List<String>? models,
    this.builtin = false,
    this.note = '',
  }) : models = models ?? [];

  final String id;
  String name;
  ApiFormat format;
  String baseUrl;
  String apiKey; // stored in secure storage, never in JSON
  List<String> models;
  final bool builtin;
  final String note;

  bool get hasKey => apiKey.trim().isNotEmpty;
  bool get isConfigured => hasKey && baseUrl.trim().isNotEmpty;

  ModelProvider copy() => ModelProvider(
        id: id,
        name: name,
        format: format,
        baseUrl: baseUrl,
        apiKey: apiKey,
        models: List.of(models),
        builtin: builtin,
        note: note,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'format': format.name,
        'baseUrl': baseUrl,
        'models': models,
        'builtin': builtin,
        'note': note,
      };

  static ModelProvider fromJson(Map<String, dynamic> j) => ModelProvider(
        id: '${j['id']}',
        name: '${j['name'] ?? j['id']}',
        format: ApiFormat.values.firstWhere(
          (f) => f.name == j['format'],
          orElse: () => ApiFormat.openai,
        ),
        baseUrl: '${j['baseUrl'] ?? ''}',
        models: [for (final m in (j['models'] as List? ?? const [])) '$m'],
        builtin: j['builtin'] == true,
        note: '${j['note'] ?? ''}',
      );
}

class RoleBinding {
  const RoleBinding({required this.providerId, required this.model});
  final String providerId;
  final String model;

  bool get isEmpty => providerId.isEmpty || model.trim().isEmpty;

  Map<String, dynamic> toJson() => {'provider': providerId, 'model': model};
  static RoleBinding fromJson(Map<String, dynamic> j) =>
      RoleBinding(providerId: '${j['provider'] ?? ''}', model: '${j['model'] ?? ''}');

  static const none = RoleBinding(providerId: '', model: '');
}

/// Built-in providers. Ids are stable: they key secure-storage entries.
class ProviderPresets {
  static List<ModelProvider> all() => [
        ModelProvider(
          id: 'deepseek',
          name: 'DeepSeek',
          format: ApiFormat.openai,
          baseUrl: 'https://api.deepseek.com',
          models: ['deepseek-flash', 'deepseek-v4-pro'],
          builtin: true,
          note: '整理与伴学的默认服务商。',
        ),
        ModelProvider(
          id: 'bailian',
          name: '阿里云百炼',
          format: ApiFormat.dashscope,
          baseUrl: 'https://dashscope.aliyuncs.com',
          models: ['qwen-audio-3.1-asr-flash', 'qwen-audio-3.1-asr-flash-filetrans'],
          builtin: true,
          note: '语音识别（DashScope 原生接口）。单段音频不超过约 8 MB，应用会自动切段。',
        ),
        ModelProvider(
          id: 'openai',
          name: 'OpenAI',
          format: ApiFormat.openai,
          baseUrl: 'https://api.openai.com/v1',
          models: ['whisper-1'],
          builtin: true,
          note: '需要能访问 api.openai.com。',
        ),
        ModelProvider(
          id: 'groq',
          name: 'Groq',
          format: ApiFormat.openai,
          baseUrl: 'https://api.groq.com/openai/v1',
          models: ['whisper-large-v3-turbo'],
          builtin: true,
          note: '需要能访问 Groq。',
        ),
        ModelProvider(
          id: 'deepgram',
          name: 'Deepgram',
          format: ApiFormat.deepgram,
          baseUrl: 'https://api.deepgram.com',
          models: ['nova-2', 'nova-3'],
          builtin: true,
          note: '需要能访问 Deepgram。',
        ),
      ];
}

/// Model ids that look like speech recognition, used to pick the right test
/// (send audio vs. send a tiny chat) and to sort pickers.
bool looksLikeAsrModel(String id) {
  final m = id.toLowerCase();
  return m.contains('asr') ||
      m.contains('whisper') ||
      m.contains('transcrib') ||
      m.contains('paraformer') ||
      m.contains('sensevoice') ||
      m.contains('funasr') ||
      m.startsWith('nova') ||
      m.contains('speech-to-text') ||
      m.contains('stt');
}

/// Builds a request URL from a user-entered base URL.
/// - `https://x.com` -> `https://x.com/v1/<path>`
/// - `https://x.com/v1`, `.../openai/v1`, `.../compatible-mode/v1` -> append
/// - trailing `#` means "use exactly this URL" (Cherry Studio convention).
Uri buildEndpoint(String base, String path) {
  var b = base.trim();
  if (b.endsWith('#')) {
    return Uri.parse(b.substring(0, b.length - 1));
  }
  b = b.replaceAll(RegExp(r'/+$'), '');
  // Users often paste the full chat URL; cut it back to the base.
  for (final tail in ['/chat/completions', '/audio/transcriptions', '/models']) {
    if (b.endsWith(tail)) b = b.substring(0, b.length - tail.length);
  }
  final p = path.startsWith('/') ? path : '/$path';
  if (RegExp(r'/v\d+[a-z]*$').hasMatch(b)) return Uri.parse('$b$p');
  return Uri.parse('$b/v1$p');
}

String encodeProviders(List<ModelProvider> list) =>
    jsonEncode([for (final p in list) p.toJson()]);

List<ModelProvider> decodeProviders(String? raw) {
  if (raw == null || raw.isEmpty) return [];
  try {
    final d = jsonDecode(raw);
    if (d is! List) return [];
    return [
      for (final e in d)
        if (e is Map) ModelProvider.fromJson(e.cast<String, dynamic>()),
    ];
  } catch (_) {
    return [];
  }
}

/// Adds any built-in preset missing from [saved] (e.g. after an update) and
/// keeps user order otherwise.
List<ModelProvider> mergeWithPresets(List<ModelProvider> saved) {
  final out = List<ModelProvider>.of(saved);
  for (final preset in ProviderPresets.all()) {
    if (!out.any((p) => p.id == preset.id)) out.add(preset);
  }
  return out;
}

/// Snapshot of the pre-0.1.3 flat settings, used only for migration.
class LegacyModelSettings {
  const LegacyModelSettings({
    this.deepseekBaseUrl,
    this.deepseekKey = '',
    this.organizeModel,
    this.tutorModel,
    this.tutorUsePro = false,
    this.asrProviderName,
    this.asrBaseUrl = '',
    this.asrModel = '',
    this.asrKey = '',
  });

  final String? deepseekBaseUrl;
  final String deepseekKey;
  final String? organizeModel;
  final String? tutorModel;
  final bool tutorUsePro;
  final String? asrProviderName; // old AsrProvider enum name
  final String asrBaseUrl;
  final String asrModel;
  final String asrKey;
}

class MigratedModelConfig {
  MigratedModelConfig(this.providers, this.roles);
  final List<ModelProvider> providers;
  final Map<ModelRole, RoleBinding> roles;
}

/// One-way, lossless migration from the 0.1.0–0.1.2 flat fields.
MigratedModelConfig migrateLegacy(LegacyModelSettings old) {
  final providers = ProviderPresets.all();
  ModelProvider byId(String id) => providers.firstWhere((p) => p.id == id);

  final ds = byId('deepseek');
  if ((old.deepseekBaseUrl ?? '').trim().isNotEmpty) ds.baseUrl = old.deepseekBaseUrl!.trim();
  ds.apiKey = old.deepseekKey;
  final organize = (old.organizeModel ?? '').trim().isEmpty ? 'deepseek-flash' : old.organizeModel!.trim();
  final tutorBase = (old.tutorModel ?? '').trim().isEmpty ? 'deepseek-flash' : old.tutorModel!.trim();
  final tutor = old.tutorUsePro ? 'deepseek-v4-pro' : tutorBase;
  for (final m in [organize, tutor, 'deepseek-v4-pro']) {
    if (!ds.models.contains(m)) ds.models.add(m);
  }

  final roles = <ModelRole, RoleBinding>{
    ModelRole.organize: RoleBinding(providerId: 'deepseek', model: organize),
    ModelRole.tutor: RoleBinding(providerId: 'deepseek', model: tutor),
    ModelRole.tutorDeep: const RoleBinding(providerId: 'deepseek', model: 'deepseek-v4-pro'),
  };

  // ASR: map the old enum to a provider.
  final name = old.asrProviderName ?? 'aliyunBailian';
  String? targetId = switch (name) {
    'aliyunBailian' => 'bailian',
    'openaiWhisper' => 'openai',
    'groqWhisper' => 'groq',
    'deepgram' => 'deepgram',
    _ => null,
  };
  const legacyLabels = {
    'funasrSenseVoice': 'FunASR / SenseVoice',
    'whisperX': 'WhisperX',
    'tencent': '腾讯云',
    'xunfei': '讯飞',
    'azureMai': 'Azure',
  };
  final oldDefaultModel = switch (name) {
    'aliyunBailian' => 'qwen-audio-3.1-asr-flash',
    'openaiWhisper' => 'whisper-1',
    'groqWhisper' => 'whisper-large-v3-turbo',
    'deepgram' => 'nova-2',
    'funasrSenseVoice' => 'sensevoice',
    'whisperX' => 'whisperx',
    'azureMai' => 'MAI-Transcribe-2',
    _ => '',
  };
  final model = old.asrModel.trim().isNotEmpty ? old.asrModel.trim() : oldDefaultModel;
  final touched = old.asrKey.trim().isNotEmpty || old.asrBaseUrl.trim().isNotEmpty;
  if (targetId == null && touched) {
    final custom = ModelProvider(
      id: 'custom-legacy-asr',
      name: legacyLabels[name] ?? '自定义识别',
      format: ApiFormat.openai,
      baseUrl: old.asrBaseUrl.trim(),
      apiKey: old.asrKey,
      models: [if (model.isNotEmpty) model],
    );
    providers.add(custom);
    targetId = custom.id;
  } else if (targetId != null) {
    final p = byId(targetId);
    if (old.asrBaseUrl.trim().isNotEmpty) p.baseUrl = old.asrBaseUrl.trim();
    p.apiKey = old.asrKey;
    if (model.isNotEmpty && !p.models.contains(model)) p.models.insert(0, model);
  }
  if (targetId != null && model.isNotEmpty) {
    roles[ModelRole.asr] = RoleBinding(providerId: targetId, model: model);
  }
  return MigratedModelConfig(providers, roles);
}

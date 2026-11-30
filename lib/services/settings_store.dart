import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import 'models_config/model_config.dart';

/// Resolved target for one role: everything a client needs to make a call.
class ResolvedModel {
  const ResolvedModel({required this.provider, required this.model});
  final ModelProvider provider;
  final String model;

  ApiFormat get format => provider.format;
  String get baseUrl => provider.baseUrl.trim();
  String get apiKey => provider.apiKey.trim();
  String get label => '${provider.name} · $model';
}

class AppSettings {
  AppSettings({
    this.theme = ThemePref.system,
    this.autoRecordOnPause = false,
    this.fontScale = 1.0,
    List<ModelProvider>? providers,
    Map<ModelRole, RoleBinding>? roles,
  })  : providers = providers ?? ProviderPresets.all(),
        roles = roles ??
            {
              ModelRole.organize: const RoleBinding(providerId: 'deepseek', model: 'deepseek-flash'),
              ModelRole.tutor: const RoleBinding(providerId: 'deepseek', model: 'deepseek-flash'),
              ModelRole.tutorDeep: const RoleBinding(providerId: 'deepseek', model: 'deepseek-v4-pro'),
              ModelRole.asr: const RoleBinding(providerId: 'bailian', model: 'qwen-audio-3.1-asr-flash'),
            };

  ThemePref theme;
  bool autoRecordOnPause;
  double fontScale;

  /// Layer 1: providers (built-in + custom), keys loaded from secure storage.
  List<ModelProvider> providers;

  /// Layer 2: which provider + model each job uses.
  Map<ModelRole, RoleBinding> roles;

  ModelProvider? providerById(String id) {
    for (final p in providers) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Returns the provider + model for [role] if it is usable (key + URL set).
  /// [ModelRole.tutorDeep] falls back to [ModelRole.tutor].
  ResolvedModel? resolve(ModelRole role) {
    final b = roles[role] ?? RoleBinding.none;
    if (b.isEmpty) {
      if (role == ModelRole.tutorDeep) return resolve(ModelRole.tutor);
      return null;
    }
    final p = providerById(b.providerId);
    if (p == null || !p.isConfigured) {
      if (role == ModelRole.tutorDeep) return resolve(ModelRole.tutor);
      return null;
    }
    if (!role.isAsr && !p.format.supportsChat) return null;
    return ResolvedModel(provider: p, model: b.model.trim());
  }

  bool get hasOrganize => resolve(ModelRole.organize) != null;
  bool get hasTutor => resolve(ModelRole.tutor) != null;
  bool get hasAsr => resolve(ModelRole.asr) != null;

  String roleSummary(ModelRole role) {
    final b = roles[role] ?? RoleBinding.none;
    if (b.isEmpty) return role == ModelRole.tutorDeep ? '沿用伴学对话' : '未设置';
    final p = providerById(b.providerId);
    if (p == null) return '未设置';
    final suffix = p.isConfigured ? '' : '（服务商缺少密钥）';
    return '${p.name} · ${b.model}$suffix';
  }
}

class SettingsStore {
  SettingsStore({
    FlutterSecureStorage? secure,
    SharedPreferences? prefs,
  })  : _secure = secure ?? const FlutterSecureStorage(),
        _prefsOverride = prefs;

  // Legacy (0.1.0–0.1.2) keys. Read for migration, never deleted.
  static const _kLegacyDeepseek = 'deepseek_api_key';
  static const _kLegacyAsr = 'asr_api_key';

  static const kProviders = 'model_providers_v2';
  static const kRoles = 'model_roles_v2';
  static String keyFor(String providerId) => 'provider_key_$providerId';

  final FlutterSecureStorage _secure;
  final SharedPreferences? _prefsOverride;
  SharedPreferences? _prefs;

  Future<SharedPreferences> get _p async =>
      _prefsOverride ?? (_prefs ??= await SharedPreferences.getInstance());

  Future<String> _read(String key) async {
    try {
      return await _secure.read(key: key) ?? '';
    } catch (_) {
      return ''; // tests / desktop without Keystore
    }
  }

  Future<void> _write(String key, String value) async {
    try {
      if (value.isEmpty) {
        await _secure.delete(key: key);
      } else {
        await _secure.write(key: key, value: value);
      }
    } catch (_) {}
  }

  Future<AppSettings> load() async {
    final p = await _p;
    final themeName = p.getString('theme') ?? ThemePref.system.name;
    final settings = AppSettings(
      theme: ThemePref.values.firstWhere(
        (e) => e.name == themeName,
        orElse: () => ThemePref.system,
      ),
      autoRecordOnPause: p.getBool('auto_record') ?? false,
      fontScale: p.getDouble('font_scale') ?? 1.0,
    );

    final rawProviders = p.getString(kProviders);
    if (rawProviders == null) {
      // First launch of 0.1.3+: migrate the flat 0.1.x fields.
      final migrated = migrateLegacy(LegacyModelSettings(
        deepseekBaseUrl: p.getString('deepseek_base'),
        deepseekKey: await _read(_kLegacyDeepseek),
        organizeModel: p.getString('organize_model'),
        tutorModel: p.getString('tutor_model'),
        tutorUsePro: p.getBool('tutor_use_pro') ?? false,
        asrProviderName: p.getString('asr_provider'),
        asrBaseUrl: p.getString('asr_base') ?? '',
        asrModel: p.getString('asr_model') ?? '',
        asrKey: await _read(_kLegacyAsr),
      ));
      settings.providers = migrated.providers;
      settings.roles = {...settings.roles, ...migrated.roles};
      await save(settings);
      return settings;
    }

    final providers = mergeWithPresets(decodeProviders(rawProviders));
    for (final prov in providers) {
      prov.apiKey = await _read(keyFor(prov.id));
    }
    settings.providers = providers;
    final rolesRaw = p.getString(kRoles);
    if (rolesRaw != null) {
      settings.roles = {...settings.roles, ...decodeRoles(rolesRaw)};
    }
    return settings;
  }

  Future<void> save(AppSettings s) async {
    final p = await _p;
    await p.setString('theme', s.theme.name);
    await p.setBool('auto_record', s.autoRecordOnPause);
    await p.setDouble('font_scale', s.fontScale);
    await p.setString(kProviders, encodeProviders(s.providers));
    await p.setString(kRoles, encodeRoles(s.roles));
    for (final prov in s.providers) {
      await _write(keyFor(prov.id), prov.apiKey.trim());
    }
  }

  /// Removes the stored key of a deleted custom provider.
  Future<void> forgetKey(String providerId) => _write(keyFor(providerId), '');
}

String encodeRoles(Map<ModelRole, RoleBinding> roles) {
  final m = {for (final e in roles.entries) e.key.name: e.value.toJson()};
  return jsonEncode(m);
}

Map<ModelRole, RoleBinding> decodeRoles(String raw) {
  try {
    final d = jsonDecode(raw);
    if (d is! Map) return {};
    final out = <ModelRole, RoleBinding>{};
    for (final r in ModelRole.values) {
      final v = d[r.name];
      if (v is Map) out[r] = RoleBinding.fromJson(v.cast<String, dynamic>());
    }
    return out;
  } catch (_) {
    return {};
  }
}

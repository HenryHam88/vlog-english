import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';

class AppSettings {
  AppSettings({
    this.theme = ThemePref.system,
    this.deepseekBaseUrl = 'https://api.deepseek.com',
    this.organizeModel = 'deepseek-flash',
    this.tutorModel = 'deepseek-flash',
    this.tutorUsePro = false,
    this.asrProvider = AsrProvider.aliyunBailian,
    this.asrBaseUrl = '',
    this.asrModel = '',
    this.autoRecordOnPause = false,
    this.fontScale = 1.0,
    this.deepseekKey = '',
    this.asrKey = '',
  });

  ThemePref theme;
  String deepseekBaseUrl;
  String organizeModel;
  String tutorModel;
  bool tutorUsePro;
  AsrProvider asrProvider;
  String asrBaseUrl;
  String asrModel;
  bool autoRecordOnPause;
  double fontScale;
  String deepseekKey;
  String asrKey;

  bool get hasDeepseek => deepseekKey.trim().isNotEmpty;
  bool get hasAsr => asrKey.trim().isNotEmpty && effectiveAsrBaseUrl.isNotEmpty;

  String get effectiveAsrBaseUrl =>
      asrBaseUrl.trim().isNotEmpty ? asrBaseUrl.trim() : asrProvider.defaultBaseUrl;

  String get effectiveAsrModel =>
      asrModel.trim().isNotEmpty ? asrModel.trim() : asrProvider.defaultModel;

  String get effectiveTutorModel => tutorUsePro ? 'deepseek-v4-pro' : tutorModel;
}

class SettingsStore {
  SettingsStore({
    FlutterSecureStorage? secure,
    SharedPreferences? prefs,
  })  : _secure = secure ?? const FlutterSecureStorage(),
        _prefsOverride = prefs;

  static const _kDeepseek = 'deepseek_api_key';
  static const _kAsr = 'asr_api_key';

  final FlutterSecureStorage _secure;
  final SharedPreferences? _prefsOverride;
  SharedPreferences? _prefs;

  Future<SharedPreferences> get _p async =>
      _prefsOverride ?? (_prefs ??= await SharedPreferences.getInstance());

  Future<AppSettings> load() async {
    final p = await _p;
    final themeName = p.getString('theme') ?? ThemePref.system.name;
    final asrName = p.getString('asr_provider') ?? AsrProvider.aliyunBailian.name;
    String deepseekKey = '';
    String asrKey = '';
    try {
      deepseekKey = await _secure.read(key: _kDeepseek) ?? '';
      asrKey = await _secure.read(key: _kAsr) ?? '';
    } catch (_) {
      // Tests / desktop without Keystore.
    }
    return AppSettings(
      theme: ThemePref.values.firstWhere(
        (e) => e.name == themeName,
        orElse: () => ThemePref.system,
      ),
      deepseekBaseUrl: p.getString('deepseek_base') ?? 'https://api.deepseek.com',
      organizeModel: p.getString('organize_model') ?? 'deepseek-flash',
      tutorModel: p.getString('tutor_model') ?? 'deepseek-flash',
      tutorUsePro: p.getBool('tutor_use_pro') ?? false,
      asrProvider: AsrProvider.values.firstWhere(
        (e) => e.name == asrName,
        orElse: () => AsrProvider.aliyunBailian,
      ),
      asrBaseUrl: p.getString('asr_base') ?? '',
      asrModel: p.getString('asr_model') ?? '',
      autoRecordOnPause: p.getBool('auto_record') ?? false,
      fontScale: p.getDouble('font_scale') ?? 1.0,
      deepseekKey: deepseekKey,
      asrKey: asrKey,
    );
  }

  Future<void> save(AppSettings s) async {
    final p = await _p;
    await p.setString('theme', s.theme.name);
    await p.setString('deepseek_base', s.deepseekBaseUrl);
    await p.setString('organize_model', s.organizeModel);
    await p.setString('tutor_model', s.tutorModel);
    await p.setBool('tutor_use_pro', s.tutorUsePro);
    await p.setString('asr_provider', s.asrProvider.name);
    await p.setString('asr_base', s.asrBaseUrl);
    await p.setString('asr_model', s.asrModel);
    await p.setBool('auto_record', s.autoRecordOnPause);
    await p.setDouble('font_scale', s.fontScale);
    try {
      if (s.deepseekKey.isEmpty) {
        await _secure.delete(key: _kDeepseek);
      } else {
        await _secure.write(key: _kDeepseek, value: s.deepseekKey);
      }
      if (s.asrKey.isEmpty) {
        await _secure.delete(key: _kAsr);
      } else {
        await _secure.write(key: _kAsr, value: s.asrKey);
      }
    } catch (_) {}
  }
}

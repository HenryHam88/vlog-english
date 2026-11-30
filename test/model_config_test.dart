import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vlog_english/models/models.dart';
import 'package:vlog_english/services/asr/asr.dart';
import 'package:vlog_english/services/models_config/api_error.dart';
import 'package:vlog_english/services/models_config/model_api.dart';
import 'package:vlog_english/services/models_config/model_config.dart';
import 'package:vlog_english/services/settings_store.dart';
import 'package:vlog_english/services/user_facing_error.dart';

class _MemSecure extends FlutterSecureStorage {
  _MemSecure(this.m);
  final Map<String, String> m;
  @override
  Future<String?> read({required String key, AppleOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, AppleOptions? mOptions, WindowsOptions? wOptions}) async => m[key];
  @override
  Future<void> write({required String key, required String? value, AppleOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, AppleOptions? mOptions, WindowsOptions? wOptions}) async {
    if (value == null) {
      m.remove(key);
    } else {
      m[key] = value;
    }
  }
  @override
  Future<void> delete({required String key, AppleOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, AppleOptions? mOptions, WindowsOptions? wOptions}) async => m.remove(key);
}

void main() {
  group('buildEndpoint', () {
    test('root gets /v1', () {
      expect(buildEndpoint('https://api.deepseek.com', '/chat/completions').toString(),
          'https://api.deepseek.com/v1/chat/completions');
    });
    test('versioned base is appended', () {
      expect(buildEndpoint('https://infistar.cc/v1/', '/models').toString(), 'https://infistar.cc/v1/models');
      expect(buildEndpoint('https://api.groq.com/openai/v1', '/audio/transcriptions').toString(),
          'https://api.groq.com/openai/v1/audio/transcriptions');
    });
    test('pasted full URL is cut back', () {
      expect(buildEndpoint('https://x.com/v1/chat/completions', '/models').toString(), 'https://x.com/v1/models');
    });
    test('# means exact', () {
      expect(buildEndpoint('https://x.com/custom/path#', '/models').toString(), 'https://x.com/custom/path');
    });
  });

  group('legacy migration', () {
    test('DeepSeek + Bailian keys and models move without loss', () {
      final m = migrateLegacy(const LegacyModelSettings(
        deepseekBaseUrl: 'https://proxy.example/v1',
        deepseekKey: 'ds-key',
        organizeModel: 'deepseek-flash',
        tutorModel: 'deepseek-chat',
        asrProviderName: 'aliyunBailian',
        asrKey: 'bl-key',
        asrModel: 'qwen-audio-3.1-asr-flash-filetrans',
      ));
      final ds = m.providers.firstWhere((p) => p.id == 'deepseek');
      expect(ds.apiKey, 'ds-key');
      expect(ds.baseUrl, 'https://proxy.example/v1');
      expect(m.roles[ModelRole.organize]!.model, 'deepseek-flash');
      expect(m.roles[ModelRole.tutor]!.model, 'deepseek-chat');
      final bl = m.providers.firstWhere((p) => p.id == 'bailian');
      expect(bl.apiKey, 'bl-key');
      expect(m.roles[ModelRole.asr]!.providerId, 'bailian');
      expect(m.roles[ModelRole.asr]!.model, 'qwen-audio-3.1-asr-flash-filetrans');
    });
    test('tutorUsePro becomes the tutor model', () {
      final m = migrateLegacy(const LegacyModelSettings(tutorUsePro: true));
      expect(m.roles[ModelRole.tutor]!.model, 'deepseek-v4-pro');
    });
    test('FunASR with its own URL becomes a custom OpenAI-compatible provider', () {
      final m = migrateLegacy(const LegacyModelSettings(
        asrProviderName: 'funasrSenseVoice',
        asrBaseUrl: 'http://192.168.1.5:8000',
        asrKey: 'k',
      ));
      final c = m.providers.firstWhere((p) => p.id == 'custom-legacy-asr');
      expect(c.format, ApiFormat.openai);
      expect(c.baseUrl, 'http://192.168.1.5:8000');
      expect(c.models, ['sensevoice']);
      expect(m.roles[ModelRole.asr]!.providerId, 'custom-legacy-asr');
    });
  });

  test('SettingsStore migrates once, then round-trips providers, roles and keys', () async {
    SharedPreferences.setMockInitialValues({
      'deepseek_base': 'https://api.deepseek.com',
      'organize_model': 'deepseek-flash',
      'asr_provider': 'groqWhisper',
      'theme': 'dark',
    });
    final secure = _MemSecure({'deepseek_api_key': 'ds', 'asr_api_key': 'gq'});
    final prefs = await SharedPreferences.getInstance();
    final store = SettingsStore(secure: secure, prefs: prefs);
    final s = await store.load();
    expect(s.theme, ThemePref.dark);
    expect(s.hasOrganize, isTrue);
    expect(s.hasAsr, isTrue);
    expect(s.resolve(ModelRole.asr)!.provider.id, 'groq');
    expect(secure.m['provider_key_deepseek'], 'ds');
    expect(secure.m['deepseek_api_key'], 'ds', reason: 'legacy key kept');

    s.providers.add(ModelProvider(id: 'custom-1', name: '中转', format: ApiFormat.openai, baseUrl: 'https://g/v1', apiKey: 'ck', models: ['m1']));
    s.roles[ModelRole.organize] = const RoleBinding(providerId: 'custom-1', model: 'm1');
    await store.save(s);
    final again = await SettingsStore(secure: secure, prefs: prefs).load();
    expect(again.resolve(ModelRole.organize)!.apiKey, 'ck');
    expect(again.resolve(ModelRole.organize)!.model, 'm1');
    expect(prefs.getString(SettingsStore.kProviders)!.contains('ck'), isFalse, reason: 'keys never in prefs');
  });

  test('tutorDeep falls back to tutor when unset', () {
    final s = AppSettings();
    s.providers.firstWhere((p) => p.id == 'deepseek').apiKey = 'k';
    s.roles[ModelRole.tutorDeep] = RoleBinding.none;
    expect(s.resolve(ModelRole.tutorDeep)!.model, 'deepseek-flash');
  });

  group('error mapping', () {
    test('401 / 404 / model_not_found / network', () {
      expect(httpFailure(401, '{"error":{"message":"bad"}}', what: 'x').kind, ApiErrorKind.auth);
      expect(httpFailure(404, '', what: 'x').kind, ApiErrorKind.modelOrPath);
      final g = httpFailure(403, '{"error":{"code":"model_not_found","message":"令牌没有渠道 (request id: 123)"}}', what: '语音识别');
      expect(g.kind, ApiErrorKind.modelOrPath);
      expect(g.message, contains('令牌没有渠道'));
      expect(g.message, isNot(contains('request id')));
    });
  });

  group('ModelApi', () {
    final p = ModelProvider(id: 'c', name: 'c', format: ApiFormat.openai, baseUrl: 'https://g.example/v1', apiKey: 'k');
    test('fetchModels parses data[].id sorted', () async {
      final api = ModelApi(httpClient: MockClient((r) async {
        expect(r.url.toString(), 'https://g.example/v1/models');
        expect(r.headers['Authorization'], 'Bearer k');
        return http.Response('{"data":[{"id":"b"},{"id":"a"}]}', 200);
      }));
      expect(await api.fetchModels(p), ['a', 'b']);
    });
    test('chat test reports latency and reply', () async {
      final api = ModelApi(httpClient: MockClient((r) async => http.Response('{"choices":[{"message":{"content":"OK"}}]}', 200)));
      final r = await api.test(p, 'm', asr: false);
      expect(r.ok, isTrue);
      expect(r.title, startsWith('连接成功'));
    });
    test('chat test 401 -> clear Chinese error', () async {
      final api = ModelApi(httpClient: MockClient((r) async => http.Response('{"error":{"message":"invalid"}}', 401)));
      final r = await api.test(p, 'm', asr: false);
      expect(r.ok, isFalse);
      expect(r.detail, contains('密钥不对'));
    });
  });

  group('ASR body parsing', () {
    test('verbose_json is timed', () {
      final (cues, timed, _) = AsrClient.parseOpenAiBody('{"text":"a b","segments":[{"start":0.5,"end":1.5,"text":"a"},{"start":2,"end":3,"text":"b"}]}');
      expect(timed, isTrue);
      expect(cues.map((c) => c.startMs), [500, 2000]);
    });
    test('plain text is untimed', () {
      final (cues, timed, text) = AsrClient.parseOpenAiBody('{"text":"Hello there. How are you?"}');
      expect(timed, isFalse);
      expect(cues, isEmpty);
      expect(text, 'Hello there. How are you?');
    });
  });

  group('timing helpers', () {
    test('spreadUntimedText splits sentences across the window in order', () {
      final c = spreadUntimedText('Hello there. How are you today? Fine.', startMs: 10000, endMs: 20000);
      expect(c.map((e) => e.text), ['Hello there.', 'How are you today?', 'Fine.']);
      expect(c.first.startMs, 10000);
      expect(c.last.endMs, 20000);
      for (var i = 1; i < c.length; i++) {
        expect(c[i].startMs, greaterThanOrEqualTo(c[i - 1].endMs - 1));
      }
    });
    test('splitLongCues keeps short cues and splits long multi-sentence ones inside their span', () {
      final out = splitLongCues(const [
        TimedCue(index: 1, startMs: 0, endMs: 3000, text: 'Short one.'),
        TimedCue(index: 2, startMs: 3000, endMs: 17000, text: 'First idea here. Second idea there. Third.'),
      ]);
      expect(out.length, 4);
      expect(out.first.text, 'Short one.');
      expect(out[1].startMs, 3000);
      expect(out.last.endMs, 17000);
      expect(out.map((c) => c.index), [1, 2, 3, 4]);
    });
    test('TranscribePlan: short file single, long file windowed, big file smaller windows', () {
      expect(TranscribePlan.decide(durationMs: 60000, fileBytes: 400000, maxUploadBytes: 20 << 20).single, isTrue);
      final long = TranscribePlan.decide(durationMs: 600000, fileBytes: 4 << 20, maxUploadBytes: 20 << 20);
      expect(long.single, isFalse);
      expect(long.windowMs, 150000);
      final tight = TranscribePlan.decide(durationMs: 600000, fileBytes: 40 << 20, maxUploadBytes: 7 << 20);
      expect(tight.windowMs, lessThan(150000));
    });
  });
}

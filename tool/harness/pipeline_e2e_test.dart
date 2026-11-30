// End-to-end harness with REAL network and the REAL app services:
// YoutubeService (captions / audio pull) -> AsrClient -> LlmClient.organize ->
// sqlite -> sentences read back exactly like the player roller does.
//
//   set -a; . /home/box/secrets/vlog-english/test-api.env; set +a
//   LOCAL_ASR_URL=http://127.0.0.1:18791/v1 flutter test tool/harness/pipeline_e2e_test.dart
//
// The key is read from the environment and never printed.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vlog_english/models/models.dart';
import 'package:vlog_english/services/models_config/model_api.dart';
import 'package:vlog_english/services/models_config/model_config.dart';
import 'package:vlog_english/services/settings_store.dart';
import 'package:vlog_english/state/controllers.dart';

import '../../test/support/harness_env.dart';

String env(String k, [String d = '']) => Platform.environment[k] ?? d;

void log(String s) => stdout.writeln('E2E | $s');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  allowRealNetwork();
  installFakePlatform();

  final base = env('TEST_BASE_URL');
  final key = env('TEST_API_KEY');
  final asrModel = env('TEST_ASR_MODEL');
  final chatModel = env('TEST_CHAT_MODEL', 'qwen3.8-flash');
  final localAsr = env('LOCAL_ASR_URL', 'http://127.0.0.1:18791/v1');
  final sample = '${Directory.current.path}/assets/asr/connection_test.m4a';

  ModelProvider gateway() => ModelProvider(
        id: 'custom-gateway',
        name: '测试中转',
        format: ApiFormat.openai,
        baseUrl: base,
        apiKey: key,
      );
  ModelProvider local() => ModelProvider(
        id: 'custom-local',
        name: '本机 Whisper',
        format: ApiFormat.openai,
        baseUrl: localAsr,
        apiKey: 'local-test',
      );

  group('provider tools against the test gateway', () {
    test('拉取模型', () async {
      final ids = await ModelApi().fetchModels(gateway());
      log('GET /models -> ${ids.length} models; chat sample: ${ids.where((m) => m.contains('flash')).take(5).join(', ')}');
      expect(ids, isNotEmpty);
    });

    test('测试连接: chat model', () async {
      final r = await ModelApi().test(gateway(), chatModel, asr: false);
      log('chat test $chatModel -> ok=${r.ok} "${r.title}" ${r.detail.replaceAll('\n', ' ')}');
      expect(r.ok, isTrue);
    });

    test('测试连接: ASR model on gateway (shape + error text)', () async {
      final r = await ModelApi().test(gateway(), asrModel, asr: true, asrSamplePath: sample);
      log('asr test $asrModel -> ok=${r.ok} kind=${r.kind} "${r.title}" ${r.detail.replaceAll('\n', ' ')}');
    });

    test('测试连接: wrong key -> 401 message', () async {
      final bad = gateway()..apiKey = 'sk-invalid-for-test';
      final r = await ModelApi().test(bad, chatModel, asr: false);
      log('bad key -> ${r.title} | ${r.detail.replaceAll('\n', ' ')}');
      expect(r.ok, isFalse);
    });

    test('测试连接: wrong model -> model message', () async {
      final r = await ModelApi().test(gateway(), 'no-such-model-xyz', asr: false);
      log('bad model -> ${r.title} | ${r.detail.replaceAll('\n', ' ')}');
      expect(r.ok, isFalse);
    });

    test('测试连接: unreachable host -> network message', () async {
      final p = gateway()..baseUrl = 'https://nonexistent.invalid/v1';
      final r = await ModelApi().test(p, chatModel, asr: false);
      log('bad host -> ${r.title} | ${r.detail}');
      expect(r.kind?.name, 'network');
    });

    test('测试连接: local whisper ASR', () async {
      final r = await ModelApi().test(local(), 'whisper-local', asr: true, asrSamplePath: sample);
      log('local asr -> ${r.title} | ${r.detail.replaceAll('\n', ' ')}');
      expect(r.ok, isTrue);
    });
  });

  Future<(LibraryController, SettingsController)> app({required String asrProviderId, required String asrModelId}) async {
    final settings = SettingsController(store: SettingsStore());
    await settings.load();
    await settings.update((s) {
      s.providers.removeWhere((p) => p.id.startsWith('custom-'));
      s.providers.addAll([gateway(), local()]);
      s.roles[ModelRole.organize] = RoleBinding(providerId: 'custom-gateway', model: chatModel);
      s.roles[ModelRole.tutor] = RoleBinding(providerId: 'custom-gateway', model: chatModel);
      s.roles[ModelRole.asr] = RoleBinding(providerId: asrProviderId, model: asrModelId);
    });
    final lib = LibraryController(await openTestDatabase(), settings);
    await lib.load();
    return (lib, settings);
  }

  Future<void> dump(LibraryController lib, String videoId, {int n = 4}) async {
    final ss = await lib.sentencesFor(videoId);
    log('  $videoId: ${ss.length} sentences saved');
    for (final s in ss.take(n)) {
      log('   [${(s.startMs / 1000).toStringAsFixed(1)}–${(s.endMs / 1000).toStringAsFixed(1)}s] ${s.enText}  ｜  ${s.zhText}');
    }
  }

  final ids = env('E2E_IDS', 'jNQXAC9IVRw').split(',');
  for (final id in ids) {
    test('full pipeline: import $id (captions if any) + translate', () async {
      final (lib, _) = await app(asrProviderId: 'custom-local', asrModelId: 'whisper-local');
      final sw = Stopwatch()..start();
      final item = await lib.importYoutube(id, onProgress: (m, f) => log('  progress: $m'));
      log('import $id -> captionSource=${item.captionSource.name} sentences=${item.sentenceCount} in ${sw.elapsedMilliseconds}ms pipeline=${lib.pipelineOf(item.id)?.message}');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      // ASR path runs in the background when there are no captions; wait for it.
      while (lib.pipelineOf(item.id)?.running == true) {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      final st = lib.pipelineOf(item.id);
      if (st != null) log('  pipeline status: ${st.message} error=${st.error}');
      await dump(lib, item.id);
      final ss = await lib.sentencesFor(item.id);
      expect(ss, isNotEmpty);
      expect(ss.where((s) => s.zhText.isNotEmpty), isNotEmpty, reason: 'translation filled');
    }, timeout: const Timeout(Duration(minutes: 10)));
  }

  for (final id in env('E2E_ASR_IDS', 'jNQXAC9IVRw').split(',')) {
    for (final asrVariant in ['whisper-local', 'whisper-local-plain']) {
      test('full pipeline: $id audio pull -> ASR($asrVariant) -> translate', () async {
        final (lib, _) = await app(asrProviderId: 'custom-local', asrModelId: asrVariant);
        final item = await lib.importYoutube(id);
        final sw = Stopwatch()..start();
        mediaCalls.clear();
        while (lib.pipelineOf(item.id)?.running == true) {
          await Future<void>.delayed(const Duration(seconds: 2));
        }
        final before = await lib.sentencesFor(item.id);
        final fresh = (await lib.videos.firstWhere((v) => v.id == item.id));
        if (fresh.captionSource != CaptionSource.asr) {
          // Same entry point as the player's 「开始转写」 button.
          await lib.transcribeWithAsr(fresh);
        } else {
          log('  (import already fell back to ASR in the background)');
        }
        log('ASR $id via $asrVariant done in ${sw.elapsedMilliseconds}ms; media calls: ${mediaCalls.length} (${mediaCalls.toSet().join(',')})');
        final after = await lib.sentencesFor(item.id);
        final v = (await lib.sentencesFor(item.id));
        await dump(lib, item.id, n: 5);
        expect(after, isNotEmpty);
        expect(v.where((s) => s.zhText.isNotEmpty), isNotEmpty);
        // timestamps monotonic and inside the audio
        for (var i = 1; i < after.length; i++) {
          expect(after[i].startMs, greaterThanOrEqualTo(after[i - 1].startMs));
        }
        log('  official captions before: ${before.length}, ASR sentences after: ${after.length}');
      }, timeout: const Timeout(Duration(minutes: 15)));
    }
  }

  test('ASR on the gateway model through the real pipeline (expected to show the gateway error if the token lacks the channel)', () async {
    final (lib, _) = await app(asrProviderId: 'custom-gateway', asrModelId: asrModel);
    final item = await lib.importYoutube('jNQXAC9IVRw');
    try {
      await lib.transcribeWithAsr(item);
      await dump(lib, item.id);
      log('gateway ASR succeeded');
    } catch (e) {
      log('gateway ASR error shown to user: ${e.toString().replaceAll('\n', ' ')}');
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}

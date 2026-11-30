// QA: 我的 → 外观 / 服务商 / 模型分配 — every button, real pages, fake network.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vlog_english/services/llm_client.dart';
import 'package:vlog_english/services/models_config/model_api.dart';

import 'support/qa_app.dart';

final requests = <String>[];

http.Response j(Object body, int status) => http.Response.bytes(
  utf8.encode(body is String ? body : jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

http.Client fakeGateway() => MockClient((r) async {
  requests.add('${r.method} ${r.url.path}');
  final auth = r.headers['Authorization'] ?? '';
  if (auth != 'Bearer good-key') {
    return j(({
      'error': {'message': '无效的令牌'},
    }), 401);
  }
  if (r.url.path.endsWith('/models')) {
    return j(({
      'data': [
        {'id': 'qwen3.8-flash'},
        {'id': 'qwen-plus'},
        {'id': 'whisper-large-v3'},
      ],
    }), 200);
  }
  if (r.url.path.endsWith('/chat/completions')) {
    final body = jsonDecode(r.body) as Map;
    if (body['model'] == 'missing-model') {
      return j(({
        'error': {'message': 'model not found'},
      }), 404);
    }
    return j(({
      'choices': [
        {
          'message': {'content': 'OK'},
        },
      ],
    }), 200);
  }
  if (r.url.path.endsWith('/audio/transcriptions')) {
    return j(({
      'text': 'Hello. This is a connection test.',
      'segments': [
        {'start': 0.0, 'end': 4.1, 'text': 'Hello. This is a connection test.'},
      ],
    }), 200);
  }
  return j('not found', 404);
});

void main() {
  setUpAll(loadQaFonts);
  setUp(() {
    requests.clear();
    ModelApi.debugHttpClient = fakeGateway();
    LlmClient.debugHttpClient = fakeGateway();
  });

  Future<void> openMine(WidgetTester tester) async {
    await pumpQaApp(tester);
    await tapAndSettle(tester, find.text('我的'));
    expect(find.text('模型与识别'), findsOneWidget);
  }

  testWidgets('QA-S01 主题切换：浅色 / 深色 / 跟随系统', (tester) async {
    await openMine(tester);
    await tapAndSettle(tester, find.text('主题'));
    await tapAndSettle(tester, find.text('深色').last);
    expect(find.text('深色'), findsOneWidget);
    await shot(tester, 'qa_settings_dark');
    await tapAndSettle(tester, find.text('主题'));
    await tapAndSettle(tester, find.text('浅色').last);
    expect(find.text('浅色'), findsOneWidget);
    await shot(tester, 'qa_settings_light');
  });

  testWidgets('QA-S02 字号滑块保存', (tester) async {
    await openMine(tester);
    await tapAndSettle(tester, find.text('字号'));
    await tester.drag(find.byType(Slider), const Offset(200, 0));
    await settle(tester);
    await tapAndSettle(tester, find.widgetWithText(InkWell, '保存').last);
    expect(findT('%'), findsWidgets);
    expect(find.text('100%'), findsNothing);
  });

  testWidgets('QA-S03 跟读自动录音开关', (tester) async {
    await openMine(tester);
    final sw = find.byType(SwitchListTile);
    await tapAndSettle(tester, sw);
    expect(tester.widget<SwitchListTile>(sw).value, isTrue);
  });

  testWidgets('QA-M01..M08 自定义服务商：填写 → 拉取模型 → 勾选 → 测试连接(对话/识别/错密钥) → 保存 → 分配 → 删除', (tester) async {
    await openMine(tester);
    await tapAndSettle(tester, find.byKey(const Key('tile-providers')));
    expect(find.text('服务商'), findsWidgets);
    for (final n in ['DeepSeek', '阿里云百炼', 'OpenAI', 'Groq', 'Deepgram']) {
      expect(find.text(n), findsOneWidget, reason: 'built-in $n listed');
    }
    await shot(tester, 'qa_providers');

    // M01 add custom
    await tapAndSettle(tester, find.byKey(const Key('btn-add-custom')));
    expect(find.text('添加自定义服务商'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('field-name')), '测试中转');
    await tester.enterText(find.byKey(const Key('field-base-url')), 'https://gateway.example/v1');
    await tester.enterText(find.byKey(const Key('field-api-key')), 'bad-key');
    // M02 key hidden by default, eye toggles
    expect(tester.widget<TextField>(find.byKey(const Key('field-api-key'))).obscureText, isTrue);
    await tapAndSettle(tester, find.byKey(const Key('btn-toggle-key')));
    expect(tester.widget<TextField>(find.byKey(const Key('field-api-key'))).obscureText, isFalse);

    // M03 拉取模型 with wrong key -> clear 401 error
    await tapAndSettle(tester, find.byKey(const Key('btn-fetch-models')));
    print('RESULT: ${resultCardText(tester)}');
    expect(findT('401'), findsOneWidget);
    expect(findT('密钥不对'), findsOneWidget);

    // M04 fix key, fetch, pick two
    await tester.enterText(find.byKey(const Key('field-api-key')), 'good-key');
    await tapAndSettle(tester, find.byKey(const Key('btn-fetch-models')));
    expect(find.text('拉取到 3 个模型'), findsOneWidget);
    expect(requests, contains('GET /v1/models'));
    await shot(tester, 'qa_fetch_models');
    await tapAndSettle(tester, find.byKey(const Key('pick-qwen3.8-flash')));
    await tapAndSettle(tester, find.byKey(const Key('pick-whisper-large-v3')));
    await tapAndSettle(tester, find.byKey(const Key('btn-add-picked')));
    expect(find.byKey(const Key('model-qwen3.8-flash')), findsOneWidget);
    expect(find.byKey(const Key('model-whisper-large-v3')), findsOneWidget);

    // M05 测试连接 chat
    await tapAndSettle(tester, find.byKey(const Key('model-qwen3.8-flash')));
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('btn-test-connection')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(tester);
    expect(findT('连接成功'), findsOneWidget);
    expect(findT('模型回复：OK'), findsOneWidget);
    expect(requests, contains('POST /v1/chat/completions'));

    // M06 测试连接 ASR (bundled clip)
    await tapAndSettle(tester, find.byKey(const Key('model-whisper-large-v3')));
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('btn-test-connection')));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await settle(tester);
    expect(findT('识别成功'), findsOneWidget);
    expect(findT('connection test'), findsOneWidget);
    expect(requests, contains('POST /v1/audio/transcriptions'));
    await shot(tester, 'qa_provider_detail_tested');

    // M07 manual add + remove
    await tapAndSettle(tester, find.byKey(const Key('btn-add-model')));
    await tester.enterText(find.byKey(const Key('field-manual-model')), 'missing-model');
    await tapAndSettle(tester, find.byKey(const Key('btn-manual-ok')));
    expect(find.byKey(const Key('model-missing-model')), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('btn-test-connection')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(tester);
    expect(findT('404'), findsOneWidget);
    await tapAndSettle(tester, find.byKey(const Key('remove-missing-model')));
    expect(find.byKey(const Key('model-missing-model')), findsNothing);

    // M08 save -> back on list as configured
    await tapAndSettle(tester, find.byKey(const Key('btn-save-provider')));
    expect(find.text('测试中转'), findsOneWidget);
    expect(findT('已填密钥 · 2 个模型'), findsOneWidget);
    await tapAndSettle(tester, find.byKey(const Key('btn-back')));

    // R01 roles: assign organize to the custom provider and test it
    await tapAndSettle(tester, find.byKey(const Key('tile-roles')));
    for (final r in ['organize', 'tutor', 'tutorDeep', 'asr']) {
      await reveal(tester, find.byKey(Key('role-$r')));
      expect(find.byKey(Key('role-$r')), findsOneWidget);
    }
    final customId = find.byWidgetPredicate(
      (w) => w.key is ValueKey<String> && '${(w.key as ValueKey<String>).value}'.startsWith('pick-provider-custom-'),
    );
    await tapAndSettle(tester, find.byKey(const Key('btn-change-organize')));
    await tapAndSettle(tester, customId);
    await tapAndSettle(tester, find.byKey(const Key('pick-model-qwen3.8-flash')));
    expect(find.text('测试中转 · qwen3.8-flash'), findsOneWidget);
    await reveal(tester, find.byKey(const Key('btn-test-organize')));
    await tester.ensureVisible(find.byKey(const Key('btn-test-organize')));
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('btn-test-organize')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(tester);
    expect(findT('连接成功'), findsOneWidget);

    // R02 ASR role on custom provider + test with the bundled clip
    await tapAndSettle(tester, find.byKey(const Key('btn-change-asr')));
    await tapAndSettle(tester, customId);
    // ASR-looking models are listed first for the ASR role
    final tiles = tester
        .widgetList<ListTile>(find.byWidgetPredicate((w) => w is ListTile && w.key.toString().contains('pick-model-')))
        .toList();
    expect(tiles.first.key, const Key('pick-model-whisper-large-v3'));
    await tapAndSettle(tester, find.byKey(const Key('pick-model-whisper-large-v3')));
    await reveal(tester, find.byKey(const Key('btn-test-asr')));
    await tester.ensureVisible(find.byKey(const Key('btn-test-asr')));
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('btn-test-asr')));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await settle(tester);
    expect(findT('识别成功'), findsOneWidget);

    // R03 deep role can follow tutor
    await tapAndSettle(tester, find.byKey(const Key('btn-change-tutorDeep')));
    await tapAndSettle(tester, find.byKey(const Key('pick-follow-tutor')));
    expect(find.text('沿用伴学对话'), findsOneWidget);

    // R04 test on unconfigured provider (DeepSeek has no key) -> explains
    await reveal(tester, find.byKey(const Key('btn-test-tutor')));
    await tester.ensureVisible(find.byKey(const Key('btn-test-tutor')));
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('btn-test-tutor')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await settle(tester);
    expect(findT('先填写接口地址和密钥'), findsOneWidget);
    await shot(tester, 'qa_roles');

    // back to 我的: summary shows the new organize/asr models
    await systemBack(tester);
    final rolesTile = find.byKey(const Key('tile-roles'));
    expect(find.descendant(of: rolesTile, matching: findT('qwen3.8-flash')), findsOneWidget);
    expect(find.descendant(of: rolesTile, matching: findT('whisper-large-v3')), findsOneWidget);

    // M09 delete custom provider -> roles become 未设置
    await tapAndSettle(tester, find.byKey(const Key('tile-providers')));
    await tapAndSettle(tester, find.text('测试中转'));
    await tapAndSettle(tester, find.byKey(const Key('btn-delete-provider')));
    await tapAndSettle(tester, find.byKey(const Key('btn-confirm-delete')));
    expect(find.text('测试中转'), findsNothing);
    await systemBack(tester);
    expect(find.descendant(of: find.byKey(const Key('tile-roles')), matching: findT('整理 未设置')), findsOneWidget);
  });

  testWidgets('QA-M10 内置服务商（百炼）没有模型列表接口时给出说明', (tester) async {
    await openMine(tester);
    await tapAndSettle(tester, find.byKey(const Key('tile-providers')));
    await tapAndSettle(tester, find.byKey(const Key('provider-bailian')));
    await tester.enterText(find.byKey(const Key('field-api-key')), 'k');
    await tapAndSettle(tester, find.byKey(const Key('btn-fetch-models')));
    expect(findT('没有公开的模型列表接口'), findsOneWidget);
    expect(find.byKey(const Key('model-qwen-audio-3.1-asr-flash')), findsOneWidget);
  });
}

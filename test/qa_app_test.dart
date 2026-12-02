// QA: use the app like a learner — home, player (只看 / 影子跟读), seek bar,
// word panel, AI 伴学, 整理译文, flashcards, favorites. Real pages and
// database; platform plugins and HTTP are faked (see test/support).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:vlog_english/models/models.dart';
import 'package:vlog_english/services/asr/asr.dart';
import 'package:vlog_english/services/llm_client.dart';
import 'package:vlog_english/services/models_config/model_config.dart';
import 'package:vlog_english/state/controllers.dart';

import 'package:vlog_english/ui/widgets/app_buttons.dart';

import 'support/fake_plugins.dart';
import 'support/harness_env.dart' show installMediaChannel, mediaCalls;
import 'support/qa_app.dart';

final chatBodies = <Map<String, dynamic>>[];

http.Response j(Object body, int status) => http.Response.bytes(
  utf8.encode(body is String ? body : jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

http.Client fakeLlm() => MockClient((r) async {
  final body = jsonDecode(r.body) as Map<String, dynamic>;
  chatBodies.add(body);
  final msgs = (body['messages'] as List).cast<Map>();
  final last = msgs.last['content'] as String;
  String content;
  if (body['response_format'] != null) {
    // organize: echo every id, translate as 「译：…」
    final m = RegExp(r'\{.*\}', dotAll: true).firstMatch(last)!;
    final items = (jsonDecode(m.group(0)!)['sentences'] as List).cast<Map>();
    content = jsonEncode({
      'sentences': [
        for (final it in items) {'id': it['id'], 'en': it['en'], 'zh': '译：${it['en']}'},
      ],
    });
  } else {
    content = '「harbor」是港口的意思。\n```json\n{"suggest_cards":[{"front":"harbor","back_zh":"港口"}]}\n```';
  }
  return j({
    'choices': [
      {
        'message': {'content': content},
      },
    ],
  }, 200);
});

Future<void> configureLlm(WidgetTester tester) async {
  final settings = tester.element(find.byType(Scaffold).first).read<SettingsController>();
  await tester.runAsync(
    () => settings.update((s) {
      final p = s.providerById('deepseek')!;
      p.apiKey = 'test-key';
    }),
  );
  await settle(tester);
}

Future<void> openDemo(WidgetTester tester, {bool shadow = false}) async {
  if (shadow) {
    await tapAndSettle(tester, find.text('影子跟读').first);
  } else {
    await tapAndSettle(tester, find.text('打开演示短片'));
  }
  expect(find.text(shadow ? '影子跟读' : '只看'), findsWidgets);
  expect(find.text('harbor'), findsWidgets);
}

Future<void> tapAsync(WidgetTester tester, Finder f, {int ms = 200}) async {
  await reveal(tester, f);
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.runAsync(() async {
    await tester.tap(f);
    await Future<void>.delayed(Duration(milliseconds: ms));
  });
  await drain(tester);
  await settle(tester);
}

Future<void> leavePlayer(WidgetTester tester) async {
  await systemBack(tester);
  await drain(tester);
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(loadQaFonts);
  setUp(() {
    chatBodies.clear();
    pluginLog.clear();
    LlmClient.debugHttpClient = fakeLlm();
  });

  testWidgets('QA-H01 底部四个标签都能切换', (tester) async {
    await pumpQaApp(tester);
    expect(find.text('今日学习'), findsOneWidget);
    await shot(tester, 'qa_home');
    await tapAndSettle(tester, find.text('闪卡').last);
    // no cards yet → 开始复习 is disabled
    expect(tester.widget<PillButton>(find.widgetWithText(PillButton, '开始复习')).onPressed, isNull);
    expect(findT('总卡库 0'), findsOneWidget);
    await tapAndSettle(tester, find.text('收藏').last);
    expect(find.text('句子'), findsOneWidget);
    await tapAndSettle(tester, find.text('我的'));
    expect(find.text('模型与识别'), findsOneWidget);
    await tapAndSettle(tester, find.text('首页'));
    expect(find.text('我的影片'), findsOneWidget);
  });

  testWidgets('QA-P01..P06 只看：上一句/下一句/播放/拖动进度条/点句子', (tester) async {
    await pumpQaApp(tester);
    await openDemo(tester);
    expect(pluginLog, contains('video.create'));
    await shot(tester, 'qa_watch');

    // P01 下一句 → seeks to sentence 2 and plays
    pluginLog.clear();
    await tapAndSettle(tester, find.text('下一句'));
    expect(pluginLog.any((e) => e.startsWith('video.seek:')), isTrue);
    expect(pluginLog, contains('video.play'));
    // P02 上一句 goes back to the first line (seek ~800 ms)
    pluginLog.clear();
    await tapAndSettle(tester, find.text('上一句'));
    expect(pluginLog, contains('video.seek:800'));

    // P03 play/pause toggles
    pluginLog.clear();
    final playBtn = find.byIcon(Icons.pause_rounded).evaluate().isNotEmpty
        ? find.byIcon(Icons.pause_rounded)
        : find.byIcon(Icons.play_arrow_rounded);
    await tapAndSettle(tester, playBtn);
    expect(pluginLog.where((e) => e == 'video.play' || e == 'video.pause'), isNotEmpty);

    // P05 seek bar: drag to ~half → seeks there
    pluginLog.clear();
    final slider = find.byType(Slider);
    expect(slider, findsOneWidget);
    await tester.drag(slider, const Offset(60, 0));
    await settle(tester);
    final seeks = pluginLog.where((e) => e.startsWith('video.seek:')).toList();
    expect(seeks, isNotEmpty, reason: 'drag end seeks');

    // P06 tap a later sentence card → seek to its start
    pluginLog.clear();
    await tapAndSettle(tester, find.text('窗户正对水面，光线柔和而温暖。'));
    expect(pluginLog.any((e) => e.startsWith('video.seek:')), isTrue);
    await leavePlayer(tester);
    expect(pluginLog, contains('video.dispose'));
  });

  testWidgets('QA-P07..P09 收藏本句 / 点词加入闪卡 / 收藏单词 → 收藏页与闪卡页可见', (tester) async {
    await pumpQaApp(tester);
    await openDemo(tester);
    // P07 favorite current sentence
    await tapAsync(tester, find.byTooltip('收藏本句'));
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    // P08 tap word → word panel → 加入闪卡
    await tapAndSettle(tester, find.text('harbor').first);
    expect(find.text('选中的词或短语'), findsOneWidget);
    await shot(tester, 'qa_word_panel');
    await tapAsync(tester, find.widgetWithText(InkWell, '加入闪卡').first);
    // P09 收藏 the word
    if (find.text('选中的词或短语').evaluate().isEmpty) {
      await tapAndSettle(tester, find.text('harbor').first);
    }
    await tapAsync(tester, find.widgetWithText(InkWell, '收藏').last);
    await leavePlayer(tester);

    await tapAndSettle(tester, find.text('收藏').last);
    expect(findT('Good morning.'), findsWidgets);
    await tapAndSettle(tester, find.text('单词'));
    expect(findT('harbor'), findsWidgets);
    await shot(tester, 'qa_favorites');

    await tapAndSettle(tester, find.text('闪卡').last);
    expect(findT('总卡库 1'), findsOneWidget);
  });

  testWidgets('QA-P10 再点一次收藏本句会取消收藏', (tester) async {
    await pumpQaApp(tester);
    await openDemo(tester);
    await tapAsync(tester, find.byTooltip('收藏本句'));
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    await tapAsync(tester, find.byTooltip('收藏本句'));
    expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
    await leavePlayer(tester);
  });

  testWidgets('QA-T01..T04 AI 伴学：未配置提示 → 配置后问答 → 建议卡加入闪卡 → 关闭', (tester) async {
    await pumpQaApp(tester);
    await openDemo(tester);
    await tapAndSettle(tester, find.byTooltip('AI 伴学'));
    expect(find.text('AI 伴学'), findsWidgets);
    // T01 not configured → friendly message, no request
    await tapAsync(tester, find.text('讲这句'));
    expect(findT('还没有设置伴学模型'), findsOneWidget);
    expect(chatBodies, isEmpty);
    // T02 configure (DeepSeek key) → ask
    await configureLlm(tester);
    await tester.enterText(find.byType(TextField).last, 'harbor 是什么意思？');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
    if (chatBodies.isEmpty) {
      await tapAsync(tester, find.byIcon(Icons.send_rounded));
    }
    expect(chatBodies, hasLength(1));
    expect(chatBodies.single['model'], 'deepseek-flash');
    expect(findT('港口的意思'), findsOneWidget);
    expect(findT('suggest_cards'), findsNothing); // JSON block is hidden, shown as a card
    expect(find.text('港口'), findsOneWidget);
    await shot(tester, 'qa_tutor');
    // T03 suggested card → 加入闪卡
    await tapAsync(tester, find.widgetWithText(InkWell, '加入闪卡').first);
    expect(findT('已把「harbor」加入闪卡'), findsOneWidget);
    // T04 model chip switches to 深入 → uses the deep model
    await tapAndSettle(tester, findT('deepseek-flash').first);
    expect(findT('深入'), findsWidgets);
    await tapAsync(tester, find.text('讲这句'));
    expect(chatBodies.last['model'], 'deepseek-v4-pro');
    await tapAndSettle(tester, find.byIcon(Icons.close_rounded).last);
    expect(find.text('讲这句'), findsNothing);
    await leavePlayer(tester);
  });

  testWidgets('QA-P11 整理译文：未配置时提示，配置后逐句翻译且时间轴不变', (tester) async {
    await pumpQaApp(tester);
    await openDemo(tester);
    await tapAsync(tester, find.text('整理译文'));
    expect(findT('模型'), findsWidgets); // explains what to configure
    expect(chatBodies, isEmpty);
    await configureLlm(tester);
    final library = tester.element(find.byType(Scaffold).first).read<LibraryController>();
    final before = (await tester.runAsync(() => library.sentencesFor('demo-harbor-cafe')))!;
    await tapAsync(tester, find.text('整理译文'), ms: 500);
    expect(findT('整理完成'), findsOneWidget);
    final after = (await tester.runAsync(() => library.sentencesFor('demo-harbor-cafe')))!;
    expect(after.length, before.length);
    for (var i = 0; i < after.length; i++) {
      expect(after[i].startMs, before[i].startMs);
      expect(after[i].endMs, before[i].endMs);
      expect(after[i].zhText, startsWith('译：'));
    }
    await leavePlayer(tester);
  });

  testWidgets('QA-SH01..SH05 影子跟读：原句 → 录音 → 停止 → 回放 → 单句循环', (tester) async {
    await pumpQaApp(tester);
    await openDemo(tester, shadow: true);
    await shot(tester, 'qa_shadow');
    // SH01 原句 plays the line (seek to start + play)
    pluginLog.clear();
    await tapAndSettle(tester, find.text('原句'));
    expect(pluginLog, contains('video.seek:800'));
    expect(pluginLog, contains('video.play'));
    // SH02 回放 disabled before recording
    final replay = tester.widget<InkWell>(find.widgetWithText(InkWell, '回放').first);
    expect(replay.onTap, isNull);
    // SH03 record → stop
    pluginLog.clear();
    await tapAsync(tester, find.byIcon(Icons.mic_rounded).first, ms: 300);
    expect(pluginLog, contains('record.start'));
    expect(findT('正在录音'), findsOneWidget);
    await tapAsync(tester, find.byIcon(Icons.stop_rounded).first, ms: 300);
    expect(pluginLog, contains('record.stop'));
    expect(findT('录音已保存'), findsOneWidget);
    // SH04 回放 plays my recording
    await tapAsync(tester, find.text('回放'), ms: 1000);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(tester);
    expect(pluginLog.any((e) => e.startsWith('audio.source:')), isTrue);
    // SH06 单句循环 chip toggles on/off
    await tapAndSettle(tester, find.text('单句循环'));
    await tapAndSettle(tester, find.text('单句循环'));
    // SH05 today stats count the shadowed line
    await leavePlayer(tester);
    final library = tester.element(find.byType(Scaffold).first).read<LibraryController>();
    expect(library.today.shadowedSentences, greaterThanOrEqualTo(1));
  });

  testWidgets('QA-F01..F04 闪卡：开始复习 → 翻面 → 记住了/没记住 → 完成；四六级对照', (tester) async {
    await pumpQaApp(tester);
    final study = tester.element(find.byType(Scaffold).first).read<StudyController>();
    await tester.runAsync(() async {
      await study.addCard(front: 'harbor', backZh: '港口', source: CardSource.tap);
      await study.addCard(front: 'sunrise', backZh: '日出', source: CardSource.tap);
    });
    await tapAndSettle(tester, find.text('闪卡').last);
    expect(findT('总卡库 2'), findsOneWidget);
    await tapAndSettle(tester, find.text('开始复习'));
    expect(find.text('1 / 2'), findsOneWidget);
    await tapAndSettle(tester, find.text('点击翻面'));
    await shot(tester, 'qa_review');
    await tapAsync(tester, find.text('记住了'));
    expect(find.text('2 / 2'), findsOneWidget);
    await tapAndSettle(tester, find.text('点击翻面'));
    await tapAsync(tester, find.text('没记住'));
    expect(findT('本组复习完成'), findsOneWidget);
    // F04 CET compare
    await reveal(tester, find.text('对照四级 / 六级词表'));
    await tapAndSettle(tester, find.text('对照四级 / 六级词表'));
    await tapAndSettle(tester, find.text('六级（含四级）'));
    await tapAndSettle(tester, find.text('四级'));
    await tapAndSettle(tester, find.text('只看未加入'));
    expect(find.byType(ListView), findsWidgets);
  });

  testWidgets('QA-H02 YouTube 链接：非法链接给出提示，不卡在进度框', (tester) async {
    await pumpQaApp(tester);
    await tapAndSettle(tester, find.text('YouTube 链接'));
    expect(find.text('粘贴 YouTube 链接'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'hello world');
    await tapAsync(tester, find.text('开始导入'), ms: 300);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('QA-H03 导入本地视频：取消选择不报错', (tester) async {
    await pumpQaApp(tester);
    await tapAsync(tester, find.text('导入本地视频'));
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('我的影片'), findsOneWidget);
  });

  testWidgets('QA-H05 导入本地视频 + SRT：出现在列表并能逐句播放', (tester) async {
    await pumpQaApp(tester);
    final dir = Directory.systemTemp.createTempSync('qa_pick');
    final mp4 = File('${dir.path}/my_vlog.mp4')
      ..writeAsBytesSync(File('assets/demo/harbor_cafe.mp4').readAsBytesSync());
    final srt = File('${dir.path}/my_vlog.srt')
      ..writeAsStringSync(
        '1\n00:00:01,000 --> 00:00:03,500\nHello there, my friends.\n\n'
        '2\n00:00:04,000 --> 00:00:06,000\nLet us make some coffee.\n',
      );
    filePicks
      ..add([mp4.path])
      ..add([srt.path]);
    await tapAsync(tester, find.text('导入本地视频'));
    expect(find.text('要一起导入字幕吗？'), findsOneWidget);
    await tapAsync(tester, find.text('选择字幕'), ms: 800);
    expect(find.text('只看'), findsWidgets);
    expect(find.text('friends'), findsOneWidget);
    expect(find.text('coffee'), findsOneWidget);
    await leavePlayer(tester);
    expect(findT('my_vlog'), findsWidgets);
  });

  testWidgets('QA-A01..A03 本地视频无字幕：去设置识别 → 配置识别后「开始转写」→ 分段上传 → 句子出现且可整理', (tester) async {
    await pumpQaApp(tester);
    installMediaChannel();
    final uploads = <int>[];
    AsrClient.debugHttpClient = MockClient((r) async {
      uploads.add(r.bodyBytes.length);
      return j({
        'text': 'Good morning everyone. Welcome to my cafe.',
        'segments': [
          {'start': 0.5, 'end': 2.0, 'text': 'Good morning everyone.'},
          {'start': 2.4, 'end': 4.0, 'text': 'Welcome to my cafe.'},
        ],
      }, 200);
    });
    addTearDown(() => AsrClient.debugHttpClient = null);
    final dir = Directory.systemTemp.createTempSync('qa_asr');
    final mp4 = File('${dir.path}/no_caption.mp4')
      ..writeAsBytesSync(File('assets/demo/harbor_cafe.mp4').readAsBytesSync());
    filePicks.add([mp4.path]);
    await tapAsync(tester, find.text('导入本地视频'));
    await tapAsync(tester, find.text('稍后再说'), ms: 800);
    // A01 not configured → 去设置识别 opens settings
    await tapAndSettle(tester, find.text('去设置识别'));
    expect(find.byKey(const Key('tile-roles')), findsOneWidget);
    await systemBack(tester);
    // A02 configure an OpenAI-compatible ASR provider + role
    final settings = tester.element(find.byType(Scaffold).first).read<SettingsController>();
    await tester.runAsync(
      () => settings.update((s) {
        s.providers.add(
          ModelProvider(
            id: 'custom-qa',
            name: 'QA 识别',
            format: ApiFormat.openai,
            baseUrl: 'https://asr.example/v1',
            apiKey: 'k',
            models: ['whisper-1'],
          ),
        );
        s.roles[ModelRole.asr] = const RoleBinding(providerId: 'custom-qa', model: 'whisper-1');
      }),
    );
    await drain(tester);
    expect(find.text('开始转写'), findsOneWidget);
    // A03 run it
    await tapAsync(tester, find.text('开始转写'), ms: 3000);
    for (var i = 0; i < 40 && !present(findT('识别完成')); i++) {
      await drain(tester, 3);
    }
    expect(findT('识别完成'), findsOneWidget);
    expect(mediaCalls, contains('decodeToWav'));
    expect(mediaCalls, isNot(contains('sliceAudio')));
    expect(uploads, isNotEmpty);
    expect(find.text('Welcome'), findsWidgets);
    await shot(tester, 'qa_asr_done');
    await leavePlayer(tester);
  });

  testWidgets('QA-A04 只返回文字的识别服务：解码一次、只上传一次、句子仍带时间并出现在播放页', (tester) async {
    await pumpQaApp(tester);
    installMediaChannel();
    final uploads = <int>[];
    AsrClient.debugHttpClient = MockClient((r) async {
      uploads.add(r.bodyBytes.length);
      // Text only, like qwen-audio-*-filetrans behind new-api.
      return j({'task': 'transcribe', 'text': 'Good morning everyone. Welcome to my cafe. 。Let us make some coffee today.'}, 200);
    });
    addTearDown(() => AsrClient.debugHttpClient = null);
    final dir = Directory.systemTemp.createTempSync('qa_asr');
    final mp4 = File('${dir.path}/no_caption.mp4')
      ..writeAsBytesSync(File('assets/demo/harbor_cafe.mp4').readAsBytesSync());
    filePicks.add([mp4.path]);
    await tapAsync(tester, find.text('导入本地视频'));
    await tapAsync(tester, find.text('稍后再说'), ms: 800);
    // A01 not configured → 去设置识别 opens settings
    await tapAndSettle(tester, find.text('去设置识别'));
    expect(find.byKey(const Key('tile-roles')), findsOneWidget);
    await systemBack(tester);
    // A02 configure an OpenAI-compatible ASR provider + role
    final settings = tester.element(find.byType(Scaffold).first).read<SettingsController>();
    await tester.runAsync(
      () => settings.update((s) {
        s.providers.add(
          ModelProvider(
            id: 'custom-qa',
            name: 'QA 识别',
            format: ApiFormat.openai,
            baseUrl: 'https://asr.example/v1',
            apiKey: 'k',
            models: ['whisper-1'],
          ),
        );
        s.roles[ModelRole.asr] = const RoleBinding(providerId: 'custom-qa', model: 'whisper-1');
      }),
    );
    await drain(tester);
    expect(find.text('开始转写'), findsOneWidget);
    // A03 run it
    await tapAsync(tester, find.text('开始转写'), ms: 3000);
    for (var i = 0; i < 40 && !present(findT('识别完成')); i++) {
      await drain(tester, 3);
    }
    expect(uploads.length, 1, reason: '70 秒短片只需 1 次上传，而不是按 20 秒切成 4 次');
    expect(mediaCalls, contains('decodeToWav'));
    expect(mediaCalls, isNot(contains('sliceAudio')));
    expect(find.text('Welcome'), findsWidgets);
    expect(findT('共 3 句'), findsOneWidget);
    await leavePlayer(tester);
  });

  testWidgets('QA-A05 识别返回空文本：不反复调用，中文报错点名识别步骤', (tester) async {
    await pumpQaApp(tester);
    installMediaChannel();
    final uploads = <int>[];
    AsrClient.debugHttpClient = MockClient((r) async {
      uploads.add(r.bodyBytes.length);
      return j({'text': ''}, 200);
    });
    addTearDown(() => AsrClient.debugHttpClient = null);
    final dir = Directory.systemTemp.createTempSync('qa_asr');
    final mp4 = File('${dir.path}/no_caption.mp4')
      ..writeAsBytesSync(File('assets/demo/harbor_cafe.mp4').readAsBytesSync());
    filePicks.add([mp4.path]);
    await tapAsync(tester, find.text('导入本地视频'));
    await tapAsync(tester, find.text('稍后再说'), ms: 800);
    // A01 not configured → 去设置识别 opens settings
    await tapAndSettle(tester, find.text('去设置识别'));
    expect(find.byKey(const Key('tile-roles')), findsOneWidget);
    await systemBack(tester);
    // A02 configure an OpenAI-compatible ASR provider + role
    final settings = tester.element(find.byType(Scaffold).first).read<SettingsController>();
    await tester.runAsync(
      () => settings.update((s) {
        s.providers.add(
          ModelProvider(
            id: 'custom-qa',
            name: 'QA 识别',
            format: ApiFormat.openai,
            baseUrl: 'https://asr.example/v1',
            apiKey: 'k',
            models: ['whisper-1'],
          ),
        );
        s.roles[ModelRole.asr] = const RoleBinding(providerId: 'custom-qa', model: 'whisper-1');
      }),
    );
    await drain(tester);
    expect(find.text('开始转写'), findsOneWidget);
    // A03 run it
    await tapAsync(tester, find.text('开始转写'), ms: 3000);
    for (var i = 0; i < 40 && !present(findT('识别完成')); i++) {
      await drain(tester, 3);
    }
    expect(uploads.length, 1);
    expect(findT('识别步骤'), findsWidgets);
    await leavePlayer(tester);
  });

  testWidgets('QA-H04 删除影片：演示短片不可删；导入的影片取消保留、确认后移除', (tester) async {
    await pumpQaApp(tester);
    expect(find.byTooltip('删除'), findsNothing); // demo is protected
    final dir = Directory.systemTemp.createTempSync('qa_del');
    final mp4 = File('${dir.path}/to_delete.mp4')
      ..writeAsBytesSync(File('assets/demo/harbor_cafe.mp4').readAsBytesSync());
    filePicks.add([mp4.path]);
    await tapAsync(tester, find.text('导入本地视频'));
    await tapAsync(tester, find.text('稍后再说'), ms: 800);
    expect(findT('还没有带时间轴的字幕'), findsOneWidget);
    await leavePlayer(tester);
    await tapAndSettle(tester, find.byTooltip('删除'));
    expect(find.text('删除这部影片？'), findsOneWidget);
    await tapAndSettle(tester, find.text('取消'));
    expect(findT('to_delete'), findsWidgets);
    await tapAndSettle(tester, find.byTooltip('删除'));
    await tapAsync(tester, find.widgetWithText(FilledButton, '删除'));
    expect(findT('to_delete'), findsNothing);
    expect(findT('港口咖啡馆的早晨'), findsWidgets);
  });
}

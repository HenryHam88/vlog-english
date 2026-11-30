import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vlog_english/app.dart';
import 'package:vlog_english/data/app_database.dart';

import 'fake_plugins.dart';

Future<void> loadQaFonts() async {
  Future<ByteData> of(String path) async => ByteData.sublistView(Uint8List.fromList(await File(path).readAsBytes()));
  const cjk = '/tmp/NotoSansSC-Regular.otf';
  if (File(cjk).existsSync()) {
    for (final family in ['sans-serif', 'Roboto', 'NotoSansSC', 'FlutterTest']) {
      await (FontLoader(family)..addFont(of(cjk))).load();
    }
  }
  final icons =
      '${Platform.environment['FLUTTER_ROOT'] ?? '/workspace/toolchains/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  if (File(icons).existsSync()) {
    await (FontLoader('MaterialIcons')..addFont(of(icons))).load();
  }
}

late AppDatabase qaDb;

Future<void> pumpQaApp(WidgetTester tester, {Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  installFakePlugins();
  final tmp = Directory.systemTemp.createTempSync('qa_app').path;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => tmp,
  );
  sqfliteFfiInit();
  final path = '${Directory.systemTemp.createTempSync('qa_db').path}/qa.db';
  final db = (await tester.runAsync(() async {
    final d = await databaseFactoryFfiNoIsolate.openDatabase(path, options: OpenDatabaseOptions(singleInstance: false));
    await AppDatabase.createSchemaForTest(d);
    return d;
  }))!;
  qaDb = AppDatabase(testDb: db);
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(1080, 2340);
  addTearDown(tester.view.reset);
  // Big assets are decoded on a background isolate; warm them in real time.
  await tester.runAsync(() async {
    for (final a in ['assets/cet/cet4.txt', 'assets/cet/cet6.txt', 'assets/demo/harbor_cafe.json']) {
      rootBundle.evict(a);
      await rootBundle.loadString(a);
    }
  });
  await tester.pumpWidget(VlogEnglishApp(database: qaDb));
  for (var i = 0; i < 50 && find.text('我的').evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await settle(tester);
  if (find.text('我的').evaluate().isEmpty) {
    debugDumpApp();
    throw StateError('app shell did not appear');
  }
}

/// pumpAndSettle with a cap: the player keeps a ticker alive.
Future<void> settle(WidgetTester tester, [int frames = 30]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (!tester.binding.hasScheduledFrame) break;
  }
}

/// Scrolls the main list until [f] is built (lazy lists), both directions.
bool present(Finder f) {
  try {
    return f.evaluate().isNotEmpty;
  } on StateError {
    return false;
  }
}

Future<void> reveal(WidgetTester tester, Finder f) async {
  if (present(f)) return;
  final candidates = find.byType(Scrollable).hitTestable().evaluate().toList();
  if (candidates.isEmpty) return;
  // the tallest vertical list on top
  candidates.sort((a, b) => (b.size?.height ?? 0).compareTo(a.size?.height ?? 0));
  final target = find.byElementPredicate((e) => e == candidates.first);
  for (final dy in [-300.0, 300.0]) {
    for (var i = 0; i < 20 && !present(f); i++) {
      await tester.drag(target, Offset(0, dy), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));
    }
    if (present(f)) return;
  }
}

Future<void> tapAndSettle(WidgetTester tester, Finder f, {int frames = 30}) async {
  await reveal(tester, f);
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await settle(tester, frames);
}

/// Screenshots only when QA_SHOTS=1 (run with --update-goldens).
Future<void> shot(WidgetTester tester, String name) async {
  if (Platform.environment['QA_SHOTS'] != '1') return;
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('../docs/screenshots/qa/$name.png'));
}

void dumpTexts(WidgetTester tester) {
  final texts = tester
      .widgetList<Text>(find.byType(Text))
      .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
      .toList();
  // ignore: avoid_print
  print('TEXTS: ${texts.join(' | ')}');
}

/// Text, RichText or SelectableText whose content contains [s].
Finder findT(String s) => find.byWidgetPredicate((w) {
  if (w is Text) return (w.data ?? w.textSpan?.toPlainText() ?? '').contains(s);
  if (w is SelectableText) return (w.data ?? w.textSpan?.toPlainText() ?? '').contains(s);
  return false;
}, description: 'text containing "$s"');

String resultCardText(WidgetTester tester) {
  final card = find.byKey(const Key('test-result'));
  if (card.evaluate().isEmpty) return '<no result card>';
  return tester
      .widgetList(
        find.descendant(of: card.last, matching: find.byWidgetPredicate((w) => w is Text || w is SelectableText)),
      )
      .map((w) => w is Text ? w.data : (w as SelectableText).data)
      .join(' / ');
}

/// Android system back (gesture / key).
Future<void> systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await settle(tester);
}

/// Alternate real time and fake frames so mixed real/fake async chains finish.
Future<void> drain(WidgetTester tester, [int rounds = 10]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

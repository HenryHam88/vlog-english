// Shared setup for tests that run the real app services in the Dart VM.
// The Android MediaExtractor channel is replaced by ffmpeg so the same Dart
// pipeline code (slicing, offsets, attach) runs unchanged.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vlog_english/data/app_database.dart';

Future<AppDatabase> openTestDatabase() async {
  sqfliteFfiInit();
  final dir = Directory.systemTemp.createTempSync('vlog_db');
  final db = await databaseFactoryFfi.openDatabase('${dir.path}/test.db');
  await AppDatabase.createSchemaForTest(db);
  return AppDatabase(testDb: db);
}

/// Real network allowed (flutter_test blocks HTTP by default).
void allowRealNetwork() {
  HttpOverrides.global = null;
}

final mediaCalls = <String>[];

void installFakePlatform({String? tempDir}) {
  final tmp = tempDir ?? Directory.systemTemp.createTempSync('vlog_harness').path;
  SharedPreferences.setMockInitialValues({});
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp);
  installMediaChannel();
}

/// The app's native MediaExtractor/MediaMuxer channel, stood in by ffmpeg.
void installMediaChannel() {
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(const MethodChannel('vlog_english/media'), (call) async {
    final a = (call.arguments as Map).cast<String, dynamic>();
    mediaCalls.add(call.method);
    switch (call.method) {
      case 'audioDurationMs':
        final r = await Process.run('ffprobe', [
          '-v',
          'error',
          '-show_entries',
          'format=duration',
          '-of',
          'csv=p=0',
          a['src'] as String,
        ]);
        final sec = double.tryParse((r.stdout as String).trim());
        return sec == null ? null : (sec * 1000).round();
      case 'decodeToWav':
        final dr = await Process.run('ffmpeg', [
          '-y', '-v', 'error', '-i', a['src'] as String, '-vn', '-ac', '1', '-ar', '16000', '-c:a', 'pcm_s16le', a['dest'] as String,
        ]);
        if (dr.exitCode != 0) throw PlatformException(code: 'decode', message: '${dr.stderr}');
        final pr = await Process.run('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', a['dest'] as String]);
        return ((double.parse((pr.stdout as String).trim())) * 1000).round();
      case 'sliceAudio':
      case 'extractAudio':
        final args = <String>['-y', '-v', 'error'];
        if (call.method == 'sliceAudio') {
          args.addAll(['-ss', '${(a['startMs'] as int) / 1000}', '-to', '${(a['endMs'] as int) / 1000}']);
        }
        args.addAll(['-i', a['src'] as String, '-vn', '-ac', '1', '-c:a', 'aac', '-b:a', '48k', a['dest'] as String]);
        final r = await Process.run('ffmpeg', args);
        if (r.exitCode != 0) throw PlatformException(code: 'slice', message: '${r.stderr}');
        return a['dest'];
    }
    return null;
  });
}

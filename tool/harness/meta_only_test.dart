import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:vlog_english/services/youtube_service.dart';

void main() {
  final ids = (Platform.environment['HARNESS_IDS'] ?? 'jNQXAC9IVRw,arj7oStGLkU').split(',');
  for (final id in ids) {
    test('meta $id', () async {
      final m = await YoutubeService().fetch(id);
      stdout.writeln('[$id] "${m.title}" dur=${m.duration} captions=${m.cues.length} lang=${m.captionLanguage} err=${m.captionError?.split('\n').first}');
      if (m.cues.isNotEmpty) stdout.writeln('   first: ${m.cues.first.startMs}-${m.cues.first.endMs} ${m.cues.first.text}');
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}

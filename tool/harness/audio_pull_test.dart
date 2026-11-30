// Real-network harness: run with
//   HARNESS_IDS=id1,id2 flutter test tool/harness/audio_pull_test.dart
// Uses the same YoutubeService the app uses.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vlog_english/services/youtube_service.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

void main() {
  final ids = (Platform.environment['HARNESS_IDS'] ?? 'jNQXAC9IVRw')
      .split(',')
      .where((s) => s.trim().isNotEmpty);
  final out = Platform.environment['HARNESS_OUT'] ?? '/tmp/vlog_harness';
  for (final id in ids) {
    test('pull $id', () async {
      final svc = YoutubeService();
      final meta = await svc.fetch(id);
      stdout.writeln('[$id] title="${meta.title}" dur=${meta.duration} '
          'captions=${meta.cues.length} lang=${meta.captionLanguage} err=${meta.captionError?.split("\n").first}');
      final yt = YoutubeExplode();
      try {
        final m = await yt.videos.streamsClient.getManifest(id);
        final pick = YoutubeService.pickAudioStream(m);
        stdout.writeln('   default-client audio streams=${m.audioOnly.length} '
            'pick=${pick?.tag} ${pick?.container.name} ${pick?.size.totalBytes}B track=${pick?.audioTrack?.displayName}');
      } catch (e) {
        stdout.writeln('   manifest error: $e');
      } finally {
        yt.close();
      }
      final sw = Stopwatch()..start();
      final path = await svc.downloadAudio(
        videoId: id,
        destDir: out,
        fileStem: id,
      );
      final len = await File(path).length();
      stdout.writeln('[$id] downloaded $path $len bytes in ${sw.elapsedMilliseconds}ms');
      final probe = await Process.run('ffprobe', ['-v', 'error', '-show_entries',
          'format=duration:stream=codec_name,sample_rate,channels', '-of', 'compact', path]);
      stdout.writeln('[$id] ffprobe: ${(probe.stdout as String).trim().replaceAll('\n', ' | ')}');
      final dec = await Process.run('ffmpeg', ['-v', 'error', '-i', path, '-f', 'null', '-']);
      stdout.writeln('[$id] full decode exit=${dec.exitCode} ${(dec.stderr as String).trim()}');
      expect(len, greaterThan(1000));
      expect(dec.exitCode, 0);
    }, timeout: const Timeout(Duration(minutes: 4)));
  }
}

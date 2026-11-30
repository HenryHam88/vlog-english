// Stress: pull the same video's audio N times in a row (REPEAT_ID, REPEAT_N)
// and print per-client diagnostics on failure.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vlog_english/services/youtube_service.dart';

import '../../test/support/harness_env.dart';

void main() {
  allowRealNetwork();
  final id = Platform.environment['REPEAT_ID'] ?? 'jNQXAC9IVRw';
  final n = int.parse(Platform.environment['REPEAT_N'] ?? '5');
  test('repeat audio pull $id x$n', () async {
    var ok = 0;
    for (var i = 0; i < n; i++) {
      final sw = Stopwatch()..start();
      try {
        final path = await YoutubeService().downloadAudio(
            videoId: id, destDir: '/tmp/vlog_repeat', fileStem: '$id-$i');
        ok++;
        stdout.writeln('REPEAT $i ok ${File(path).lengthSync()}B ${sw.elapsedMilliseconds}ms');
      } catch (e) {
        stdout.writeln('REPEAT $i FAIL ${sw.elapsedMilliseconds}ms ${YoutubeService.lastAudioAttempts}');
      }
    }
    stdout.writeln('REPEAT summary $ok/$n');
  }, timeout: const Timeout(Duration(minutes: 12)));
}

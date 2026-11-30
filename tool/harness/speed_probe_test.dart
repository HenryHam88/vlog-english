import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

void main() {
  test('speed', () async {
    Logger.root.level = Level.ALL;
    Logger.root.onRecord.listen((r) => stdout.writeln('LOG ${r.level} ${r.message.length > 300 ? r.message.substring(0, 300) : r.message}'));
    final id = Platform.environment['HARNESS_IDS'] ?? 'arj7oStGLkU';
    final yt = YoutubeExplode();
    final m = await yt.videos.streamsClient.getManifest(id);
    final s = m.audioOnly.where((e) => e.container.name == 'mp4').reduce((a, b) => a.bitrate.bitsPerSecond < b.bitrate.bitsPerSecond ? a : b);
    stdout.writeln('throttled=${s.isThrottled} size=${s.size.totalBytes} track=${s.audioTrack} frags=${s.fragments.length}');
    File('/tmp/yt_url.txt').writeAsStringSync(s.url.toString());
    final sw = Stopwatch()..start();
    var got = 0; var last = 0;
    await for (final d in yt.videos.streamsClient.get(s)) {
      got += d.length;
      if (sw.elapsedMilliseconds - last > 5000) { last = sw.elapsedMilliseconds; stdout.writeln('  ${sw.elapsedMilliseconds}ms $got B ${(got / sw.elapsedMilliseconds).toStringAsFixed(1)} KB/s'); }
      if (sw.elapsedMilliseconds > 30000) break;
    }
    stdout.writeln('done $got in ${sw.elapsedMilliseconds}');
    yt.close();
  }, timeout: const Timeout(Duration(seconds: 60)));
}

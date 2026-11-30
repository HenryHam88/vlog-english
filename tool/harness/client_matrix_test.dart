import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

void main() {
  final ids = (Platform.environment['HARNESS_IDS'] ?? 'arj7oStGLkU').split(',');
  const visionos = YoutubeApiClient({
    'context': {
      'client': {
        'clientName': 'VISIONOS',
        'clientVersion': '1.02',
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice17,1',
        'userAgent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
        'osName': 'visionOS',
        'osVersion': '26.5.23O471',
        'hl': 'en',
        'timeZone': 'UTC',
        'utcOffsetMinutes': 0,
      },
    },
  }, 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false', headers: {'X-Youtube-Client-Name': '101'});
  final only = Platform.environment['HARNESS_CLIENTS'];
  final clients = <String, YoutubeApiClient>{
    'visionos': visionos,
    'androidSdkless': YoutubeApiClient.androidSdkless,
    'android': YoutubeApiClient.android,
    'androidVr': YoutubeApiClient.androidVr,
    'ios': YoutubeApiClient.ios,
    'tv': YoutubeApiClient.tv,
    'safari': YoutubeApiClient.safari,
    'mweb': YoutubeApiClient.mweb,
    'tvSimplyEmbedded': YoutubeApiClient.tvSimplyEmbedded,
  };
  for (final id in ids) {
    for (final e in clients.entries.where((e) => only == null || only.split(',').contains(e.key))) {
      test('$id ${e.key}', () async {
        final yt = YoutubeExplode();
        final h = http.Client();
        try {
          final m = await yt.videos.streamsClient.getManifest(id, ytClients: [e.value]);
          final a = m.audioOnly.where((s) => s.container.name == 'mp4').toList();
          if (a.isEmpty) { stdout.writeln('${e.key}: no mp4 audio (${m.audioOnly.length} audio)'); return; }
          a.sort((x, y) => x.bitrate.bitsPerSecond.compareTo(y.bitrate.bitsPerSecond));
          final s = a.first;
          final ua = (e.value.payload['context'] as Map)['client']['userAgent'] as String?;
          for (final mode in ['param', 'header']) {
            final sw = Stopwatch()..start();
            final to = (s.size.totalBytes < 1048576 ? s.size.totalBytes : 1048576) - 1;
            final url = mode == 'param' ? s.url.replace(queryParameters: {...s.url.queryParameters, 'range': '0-$to'}) : s.url;
            final req = http.Request('GET', url);
            if (mode == 'header') req.headers['Range'] = 'bytes=0-$to';
            if (ua != null) req.headers['User-Agent'] = ua;
            final r = await h.send(req).timeout(const Duration(seconds: 20));
            final body = await r.stream.toBytes().timeout(const Duration(seconds: 30));
            stdout.writeln('${e.key} [$mode] c=${s.url.queryParameters['c']} status=${r.statusCode} got=${body.length} in ${sw.elapsedMilliseconds}ms size=${s.size.totalBytes} tracks=${a.map((x) => x.audioTrack?.displayName).toSet()}');
          }
        } catch (err) {
          stdout.writeln('${e.key}: ERROR ${err.toString().split('\n').first}');
        } finally {
          yt.close();
          h.close();
        }
      }, timeout: const Timeout(Duration(minutes: 2)));
    }
  }
}

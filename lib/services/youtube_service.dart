import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/models.dart';

class YoutubeImportException implements Exception {
  YoutubeImportException(this.message);
  final String message;
  @override
  String toString() => message;
}

class YoutubeImport {
  const YoutubeImport({
    required this.videoId,
    required this.title,
    this.duration,
    this.cues = const [],
    this.captionLanguage,
    this.captionError,
  });

  final String videoId;
  final String title;
  final Duration? duration;
  final List<TimedCue> cues;
  final String? captionLanguage;

  /// Why official captions could not be read (diagnostics only).
  final String? captionError;
}

class YoutubeService {
  /// Public caption fetch is fragile and ToS-sensitive. Failures must be
  /// explained in Chinese. Missing official captions is not a hard failure:
  /// the caller may pull audio and transcribe instead.
  Future<YoutubeImport> fetch(String urlOrId) async {
    final id = parseVideoId(urlOrId);
    if (id == null) {
      throw YoutubeImportException('这不像是有效的 YouTube 链接或视频编号。');
    }
    final yt = YoutubeExplode();
    try {
      String title;
      Duration? duration;
      try {
        final video = await _retry(() => yt.videos.get(id));
        title = video.title;
        duration = video.duration;
      } on VideoUnplayableException catch (e) {
        if (e is! VideoUnavailableException) {
          throw YoutubeImportException('这个视频不能在应用外播放（可能是会员、年龄或地区限制）。可以换一个视频，或改用「导入本地视频」。');
        }
        // "Unavailable" is also what YouTube answers when it rate-limits the
        // watch page; the lighter oEmbed endpoint usually still works.
        title = await _oembedTitle(id);
      } catch (_) {
        title = await _oembedTitle(id);
      }
      List<TimedCue> cues = const [];
      String? lang;
      String? captionError;
      try {
        final manifest = await _retry(() => yt.videos.closedCaptions.getManifest(id));
        for (final track in rankTracks(manifest.tracks.toList())) {
          try {
            final caption = await _retry(() => yt.videos.closedCaptions.get(track), backoffMs: 1500);
            final got = [
              for (var i = 0; i < caption.captions.length; i++)
                TimedCue(
                  index: i + 1,
                  startMs: caption.captions[i].offset.inMilliseconds,
                  endMs: (caption.captions[i].offset + caption.captions[i].duration).inMilliseconds,
                  text: caption.captions[i].text.replaceAll('\n', ' ').trim(),
                ),
            ].where((c) => c.text.isNotEmpty && c.endMs > c.startMs).toList();
            if (got.isNotEmpty) {
              cues = [
                for (var i = 0; i < got.length; i++)
                  TimedCue(index: i + 1, startMs: got[i].startMs, endMs: got[i].endMs, text: got[i].text),
              ];
              lang = track.language.code;
              break;
            }
          } catch (e) {
            captionError = 'track ${track.language.code}: $e';
            continue;
          }
        }
      } catch (e) {
        // Caption fetch is the fragile part; video metadata may still be usable.
        captionError = 'manifest: $e';
      }
      return YoutubeImport(
        videoId: id,
        title: title,
        duration: duration,
        cues: cues,
        captionLanguage: lang,
        captionError: captionError,
      );
    } catch (e) {
      if (e is YoutubeImportException) rethrow;
      throw YoutubeImportException(
        '无法打开这个 YouTube 视频。可能是网络到不了 YouTube，公开字幕接口也并不稳定，并且受使用条款限制。\n'
        '请稍后重试。如果仍然失败，可以改用「导入本地视频」并附上 SRT / VTT。',
      );
    } finally {
      yt.close();
    }
  }

  /// Innertube clients tried in order when pulling audio. VISIONOS currently
  /// serves plain HTTPS audio without a PO token or JS challenge; the others
  /// are fallbacks if YouTube changes that again.
  static const visionOsClient = YoutubeApiClient(
    {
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
    },
    'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
    headers: {'X-Youtube-Client-Name': '101'},
  );

  static List<YoutubeApiClient> get audioClients => [
    visionOsClient,
    YoutubeApiClient.androidSdkless,
    YoutubeApiClient.ios,
    YoutubeApiClient.tv,
  ];

  static const _chunkBytes = 2 * 1024 * 1024;

  /// Downloads audio-only media into [destDir] / [fileStem] plus the container extension.
  /// The file stays in the app sandbox; the user is not sent to Downloads.
  ///
  /// v0.1.2 relied on youtube_explode's default ANDROID client and its stream
  /// helper. YouTube now answers those URLs with 403, and the helper re-fetched
  /// the manifest forever, so the progress stayed at 0 %. This version tries
  /// several clients, downloads with explicit byte ranges and a per-chunk
  /// timeout, and gives up with a clear error instead of hanging.
  Future<String> downloadAudio({
    required String videoId,
    required String destDir,
    required String fileStem,
    void Function(int received, int? total)? onProgress,
    http.Client? httpClient,
    List<YoutubeApiClient>? clients,
  }) async {
    final yt = YoutubeExplode();
    final h = httpClient ?? http.Client();
    Object? lastError;
    final attempts = <String>[];
    try {
      // Up to three rounds: YouTube intermittently answers "unavailable" /
      // rate-limited for a few seconds; a short pause usually clears it.
      for (var round = 0; round < 3; round++) {
        if (round > 0) await Future<void>.delayed(Duration(seconds: round == 1 ? 5 : 12));
        for (final client in clients ?? audioClients) {
          final cname = _clientName(client);
          StreamManifest manifest;
          try {
            manifest = await yt.videos.streamsClient
                .getManifest(videoId, ytClients: [client])
                .timeout(const Duration(seconds: 30));
          } catch (e) {
            lastError = e;
            attempts.add('$cname manifest: ${e.runtimeType}');
            continue;
          }
          final info = pickAudioStream(manifest);
          if (info == null) {
            lastError = YoutubeImportException('no audio');
            attempts.add('$cname: no audio stream');
            continue;
          }
          final ext = _extFor(info);
          final dest = File('$destDir/$fileStem.$ext');
          await dest.parent.create(recursive: true);
          try {
            await _downloadRanged(
              h,
              info.url,
              info.size.totalBytes,
              dest,
              userAgent: _clientUa(client),
              onProgress: onProgress,
            );
            return dest.path;
          } catch (e) {
            lastError = e;
            attempts.add('$cname download: ${e is YoutubeImportException ? e.message : e.runtimeType}');
            if (await dest.exists()) await dest.delete();
            continue;
          }
        }
      }
      lastAudioAttempts = List.unmodifiable(attempts);
      if (lastError is YoutubeImportException && lastError.message != 'no audio' && lastError.message != 'forbidden') {
        throw lastError;
      }
      throw YoutubeImportException(
        '无法拉取这个视频的音轨（YouTube 拒绝了所有下载方式）。可能是地区限制、会员 / 年龄限制，或 YouTube 刚改了接口。\n'
        '可以稍后重试，或改用「导入本地视频」并附上 SRT / VTT。',
      );
    } on YoutubeImportException {
      rethrow;
    } catch (e) {
      throw YoutubeImportException(
        '无法拉取这个视频的音轨。可能是网络到不了 YouTube、地区限制，或接口受使用条款影响。\n'
        '可以改用「导入本地视频」并附上 SRT / VTT。',
      );
    } finally {
      yt.close();
      if (httpClient == null) h.close();
    }
  }

  /// Per-client outcome of the last failed [downloadAudio] (diagnostics).
  static List<String> lastAudioAttempts = const [];

  static String _clientName(YoutubeApiClient c) {
    final ctx = c.payload['context'];
    if (ctx is Map && ctx['client'] is Map) {
      return '${(ctx['client'] as Map)['clientName']}';
    }
    return 'client';
  }

  static String? _clientUa(YoutubeApiClient c) {
    final ctx = c.payload['context'];
    if (ctx is Map && ctx['client'] is Map) {
      return (ctx['client'] as Map)['userAgent'] as String?;
    }
    return null;
  }

  static String _extFor(AudioOnlyStreamInfo info) {
    final n = info.container.name.toLowerCase();
    if (n == 'mp4' || n == 'm4a') return 'm4a';
    if (n.isEmpty) return 'm4a';
    return n;
  }

  /// Range download with bounded retries. Throws on 403 so the caller can try
  /// another client.
  static Future<void> _downloadRanged(
    http.Client h,
    Uri url,
    int total,
    File dest, {
    String? userAgent,
    void Function(int received, int? total)? onProgress,
  }) async {
    if (await dest.exists()) await dest.delete();
    final sink = dest.openWrite();
    var received = 0;
    try {
      while (total <= 0 || received < total) {
        final to = total > 0
            ? (received + _chunkBytes > total ? total : received + _chunkBytes) - 1
            : received + _chunkBytes - 1;
        var attempt = 0;
        List<int>? body;
        int status = 0;
        while (true) {
          attempt++;
          try {
            final req = http.Request('GET', url)..headers['Range'] = 'bytes=$received-$to';
            if (userAgent != null) req.headers['User-Agent'] = userAgent;
            final res = await h.send(req).timeout(const Duration(seconds: 20));
            status = res.statusCode;
            if (status == 403 || status == 410) {
              await res.stream.drain<void>();
              throw YoutubeImportException('forbidden');
            }
            if (status != 200 && status != 206) {
              await res.stream.drain<void>();
              throw HttpException('status $status');
            }
            body = await res.stream.toBytes().timeout(const Duration(seconds: 60));
            break;
          } on YoutubeImportException {
            rethrow;
          } catch (_) {
            if (attempt >= 3) rethrow;
            await Future<void>.delayed(Duration(milliseconds: 600 * attempt));
          }
        }
        if (body.isEmpty) break;
        sink.add(body);
        received += body.length;
        onProgress?.call(received, total > 0 ? total : null);
        // A 200 means the server ignored Range and sent the whole file.
        if (status == 200 || total <= 0 && body.length < _chunkBytes) break;
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (received < 1024 || (total > 0 && received < total)) {
      throw YoutubeImportException('音轨只下载了一部分（$received / $total 字节）。请检查网络后重试。');
    }
  }

  /// Prefers the original-language track (YouTube now adds AI-dubbed tracks),
  /// then a compact, non-HLS mp4/m4a stream that fits common ASR size limits.
  static AudioOnlyStreamInfo? pickAudioStream(StreamManifest manifest) {
    var audio = manifest.audioOnly.where((s) => s.container.name.toLowerCase() != 'm3u8').toList();
    if (audio.isEmpty) return null;
    final withTracks = audio.where((s) => s.audioTrack != null).toList();
    if (withTracks.isNotEmpty) {
      bool original(AudioOnlyStreamInfo s) => s.audioTrack!.displayName.toLowerCase().contains('original');
      final orig = withTracks.where(original).toList();
      final def = withTracks.where((s) => s.audioTrack!.audioIsDefault).toList();
      if (orig.isNotEmpty) {
        audio = orig;
      } else if (def.isNotEmpty) {
        audio = def;
      }
    }
    bool compact(AudioOnlyStreamInfo s) {
      final n = s.container.name.toLowerCase();
      return n == 'mp4' || n == 'm4a' || n == 'aac' || n == 'mp3';
    }

    var pool = audio.where(compact).toList();
    if (pool.isEmpty) pool = audio;
    pool.sort((a, b) => a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond));
    // Speech recognition does not need high bitrate: take the smallest.
    return pool.first;
  }

  /// Title via oEmbed; throws [YoutubeImportException] when the video
  /// really does not exist or the network is down.
  static Future<String> _oembedTitle(String id) async {
    try {
      final res = await http
          .get(Uri.parse('https://www.youtube.com/oembed?format=json&url=https://www.youtube.com/watch?v=$id'))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final d = jsonDecode(utf8.decode(res.bodyBytes));
        if (d is Map && d['title'] != null) return '${d['title']}';
      }
      if (res.statusCode == 404 || res.statusCode == 400) {
        throw YoutubeImportException('找不到这个视频，可能已删除或设为私享。');
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        throw YoutubeImportException('这个视频不允许外部播放或已设为私享。');
      }
    } on YoutubeImportException {
      rethrow;
    } catch (_) {}
    throw YoutubeImportException(
      '无法打开这个 YouTube 视频。可能是网络到不了 YouTube，或 YouTube 暂时限制了请求。\n'
      '请稍后重试。如果仍然失败，可以改用「导入本地视频」并附上 SRT / VTT。',
    );
  }

  static Future<T> _retry<T>(Future<T> Function() fn, {int backoffMs = 500}) async {
    Object? last;
    for (var i = 0; i < 3; i++) {
      try {
        return await fn().timeout(const Duration(seconds: 25));
      } catch (e) {
        last = e;
        if (e is VideoUnplayableException && e is! VideoUnavailableException) rethrow;
        if (i < 2) {
          final limited = e is RequestLimitExceededException;
          await Future<void>.delayed(Duration(milliseconds: backoffMs * (i + 1) * (limited ? 2 : 1)));
        }
      }
    }
    throw last!;
  }

  /// English (human) first, then English auto, then other human tracks.
  /// Only one format per language is tried (srv3 parses best); only English
  /// tracks are used, because the app teaches English. Returns at most a few
  /// candidates so a broken track does not cost many requests.
  static List<ClosedCaptionTrackInfo> rankTracks(List<ClosedCaptionTrackInfo> all) {
    bool en(ClosedCaptionTrackInfo t) => t.language.code.toLowerCase().startsWith('en');
    int fmt(ClosedCaptionTrackInfo t) => switch (t.format.formatCode) {
      'srv3' => 0,
      'srv1' => 1,
      'srv2' => 2,
      _ => 3,
    };
    final english = all.where(en).toList()
      ..sort((a, b) {
        final auto = (a.isAutoGenerated ? 1 : 0) - (b.isAutoGenerated ? 1 : 0);
        if (auto != 0) return auto;
        return fmt(a) - fmt(b);
      });
    final out = <ClosedCaptionTrackInfo>[];
    final seen = <String>{};
    for (final t in english) {
      final key = '${t.language.code}-${t.isAutoGenerated}';
      if (seen.add(key) || out.length < 2) out.add(t);
      if (out.length >= 3) break;
    }
    return out;
  }

  static String? parseVideoId(String input) {
    final t = input.trim();
    if (t.isEmpty) return null;
    if (RegExp(r'^[\w-]{11}$').hasMatch(t)) return t;
    final uri = Uri.tryParse(t);
    if (uri == null) return null;
    if (uri.queryParameters['v'] != null && RegExp(r'^[\w-]{11}$').hasMatch(uri.queryParameters['v']!)) {
      return uri.queryParameters['v'];
    }
    if (uri.host.contains('youtu.be') && uri.pathSegments.isNotEmpty) {
      final id = uri.pathSegments.first;
      if (RegExp(r'^[\w-]{11}$').hasMatch(id)) return id;
    }
    if (uri.pathSegments.contains('embed') || uri.pathSegments.contains('shorts')) {
      final id = uri.pathSegments.last;
      if (RegExp(r'^[\w-]{11}$').hasMatch(id)) return id;
    }
    return null;
  }
}

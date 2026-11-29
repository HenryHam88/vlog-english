import 'dart:io';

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
  });

  final String videoId;
  final String title;
  final Duration? duration;
  final List<TimedCue> cues;
  final String? captionLanguage;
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
      final video = await yt.videos.get(id);
      List<TimedCue> cues = const [];
      String? lang;
      try {
        final manifest = await yt.videos.closedCaptions.getManifest(video.id);
        final track = _pickTrack(manifest);
        if (track != null) {
          lang = track.language.code;
          final caption = await yt.videos.closedCaptions.get(track);
          cues = [
            for (var i = 0; i < caption.captions.length; i++)
              TimedCue(
                index: i + 1,
                startMs: caption.captions[i].offset.inMilliseconds,
                endMs: (caption.captions[i].offset + caption.captions[i].duration)
                    .inMilliseconds,
                text: caption.captions[i].text.replaceAll('\n', ' ').trim(),
              ),
          ].where((c) => c.text.isNotEmpty && c.endMs > c.startMs).toList();
        }
      } catch (_) {
        // Caption fetch is the fragile part; video metadata may still be usable.
      }
      return YoutubeImport(
        videoId: video.id.value,
        title: video.title,
        duration: video.duration,
        cues: cues,
        captionLanguage: lang,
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

  /// Downloads audio-only media into [destDir] / [fileStem] plus the container extension.
  /// The file stays in the app sandbox; the user is not sent to Downloads.
  Future<String> downloadAudio({
    required String videoId,
    required String destDir,
    required String fileStem,
    void Function(int received, int? total)? onProgress,
  }) async {
    final yt = YoutubeExplode();
    try {
      final manifest = await yt.videos.streamsClient.getManifest(videoId);
      final info = pickAudioStream(manifest);
      if (info == null) {
        throw YoutubeImportException(
          '无法获取这个视频的音轨。可能是地区限制、网络到不了 YouTube，或接口受使用条款影响。\n'
          '可以改用「导入本地视频」并附上 SRT / VTT。',
        );
      }
      final ext = info.container.name.isEmpty ? 'mp4' : info.container.name;
      final dest = File('$destDir/$fileStem.$ext');
      await dest.parent.create(recursive: true);
      if (await dest.exists()) await dest.delete();
      final sink = dest.openWrite();
      var received = 0;
      final total = info.size.totalBytes;
      try {
        await for (final data in yt.videos.streamsClient.get(info)) {
          received += data.length;
          sink.add(data);
          onProgress?.call(received, total > 0 ? total : null);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (received <= 0 || !await dest.exists()) {
        throw YoutubeImportException(
          '音轨下载后是空的。请检查网络后重试，或改用本地视频和 SRT。',
        );
      }
      return dest.path;
    } catch (e) {
      if (e is YoutubeImportException) rethrow;
      throw YoutubeImportException(
        '无法拉取这个视频的音轨。可能是网络到不了 YouTube、地区限制，或接口受使用条款影响。\n'
        '可以改用「导入本地视频」并附上 SRT / VTT。',
      );
    } finally {
      yt.close();
    }
  }

  /// Prefers a compact, non-HLS audio-only stream that fits common ASR
  /// size limits when possible.
  static AudioOnlyStreamInfo? pickAudioStream(StreamManifest manifest) {
    final audio = manifest.audioOnly
        .where((s) => s.container.name.toLowerCase() != 'm3u8')
        .toList();
    if (audio.isEmpty) return null;
    bool compact(AudioOnlyStreamInfo s) {
      final n = s.container.name.toLowerCase();
      return n == 'mp4' || n == 'm4a' || n == 'aac' || n == 'mp3';
    }

    var pool = audio.where(compact).toList();
    if (pool.isEmpty) pool = audio;
    const budget = 7 * 1024 * 1024;
    final small = pool.where((s) => s.size.totalBytes <= budget).toList();
    final use = small.isNotEmpty ? small : pool;
    use.sort((a, b) => a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond));
    return small.isNotEmpty ? use.last : use.first;
  }

  ClosedCaptionTrackInfo? _pickTrack(ClosedCaptionManifest manifest) {
    final all = manifest.tracks.toList();
    if (all.isEmpty) return null;
    ClosedCaptionTrackInfo? match(bool Function(ClosedCaptionTrackInfo t) test) {
      for (final t in all) {
        if (test(t)) return t;
      }
      return null;
    }

    return match((t) => t.language.code.toLowerCase().startsWith('en') && !t.isAutoGenerated) ??
        match((t) => t.language.code.toLowerCase().startsWith('en')) ??
        match((t) => !t.isAutoGenerated) ??
        all.first;
  }

  static String? parseVideoId(String input) {
    final t = input.trim();
    if (t.isEmpty) return null;
    if (RegExp(r'^[\w-]{11}$').hasMatch(t)) return t;
    final uri = Uri.tryParse(t);
    if (uri == null) return null;
    if (uri.queryParameters['v'] != null &&
        RegExp(r'^[\w-]{11}$').hasMatch(uri.queryParameters['v']!)) {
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

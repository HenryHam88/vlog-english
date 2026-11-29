import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

import '../models/models.dart';

/// Unified clock for local files, asset demo clips, and YouTube playback.
class PlaybackClock extends ChangeNotifier {
  PlaybackClock();

  VideoPlayerController? fileController;
  YoutubePlayerController? youtubeController;
  bool get isYoutube => youtubeController != null;

  bool _ready = false;
  bool get ready => _ready;
  String? error;

  Timer? _ticker;
  Duration? _pauseAt;
  VoidCallback? _onPausedAtEnd;

  Duration get position {
    if (fileController != null && fileController!.value.isInitialized) {
      return fileController!.value.position;
    }
    if (youtubeController != null) {
      return youtubeController!.value.position;
    }
    return Duration.zero;
  }

  Duration get duration {
    if (fileController != null && fileController!.value.isInitialized) {
      return fileController!.value.duration;
    }
    if (youtubeController != null) {
      return youtubeController!.metadata.duration;
    }
    return Duration.zero;
  }

  bool get isPlaying {
    if (fileController != null) return fileController!.value.isPlaying;
    if (youtubeController != null) return youtubeController!.value.isPlaying;
    return false;
  }

  double get aspectRatio {
    if (fileController != null && fileController!.value.isInitialized) {
      final r = fileController!.value.aspectRatio;
      return r > 0 ? r : 16 / 9;
    }
    return 16 / 9;
  }

  Future<void> attach(VideoItem video) async {
    await disposeControllers();
    _ready = false;
    error = null;
    notifyListeners();
    try {
      if (video.isYoutube) {
        final id = video.youtubeId;
        if (id == null || id.isEmpty) {
          throw StateError('缺少 YouTube 视频编号。');
        }
        youtubeController = YoutubePlayerController(
          initialVideoId: id,
          flags: const YoutubePlayerFlags(
            autoPlay: false,
            mute: false,
            enableCaption: false,
            hideControls: true,
            disableDragSeek: false,
          ),
        )..addListener(_onChanged);
      } else if (video.isAsset) {
        fileController = VideoPlayerController.asset(video.uri)
          ..addListener(_onChanged);
        await fileController!.initialize();
      } else {
        fileController = VideoPlayerController.file(File(video.uri))
          ..addListener(_onChanged);
        await fileController!.initialize();
      }
      _ready = true;
      _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
        _checkPauseAt();
        notifyListeners();
      });
    } catch (e) {
      error = '无法打开视频：$e';
    }
    notifyListeners();
  }

  void _onChanged() {
    _checkPauseAt();
    notifyListeners();
  }

  void _checkPauseAt() {
    final limit = _pauseAt;
    if (limit == null) return;
    if (position >= limit) {
      _pauseAt = null;
      final cb = _onPausedAtEnd;
      _onPausedAtEnd = null;
      unawaited(pause());
      cb?.call();
    }
  }

  Future<void> play() async {
    _pauseAt = null;
    if (fileController != null) await fileController!.play();
    youtubeController?.play();
    notifyListeners();
  }

  Future<void> pause() async {
    if (fileController != null) await fileController!.pause();
    youtubeController?.pause();
    notifyListeners();
  }

  Future<void> toggle() async {
    if (isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  /// Drop a pending [playUntil] auto-pause so a mid-line seek does not
  /// pause at the old sentence end or open a stale "your turn" window.
  void cancelPauseWindow() {
    _pauseAt = null;
    _onPausedAtEnd = null;
  }

  Future<void> seek(Duration d) async {
    final max = duration;
    var t = d;
    if (t < Duration.zero) t = Duration.zero;
    if (max > Duration.zero && t > max) t = max;
    if (fileController != null) await fileController!.seekTo(t);
    youtubeController?.seekTo(t);
    notifyListeners();
  }

  /// Play [start, end) and pause automatically when the end is reached.
  Future<void> playUntil(Duration start, Duration end, {VoidCallback? onDone}) async {
    _onPausedAtEnd = onDone;
    _pauseAt = end;
    await seek(start);
    await play();
  }

  Future<void> disposeControllers() async {
    _ticker?.cancel();
    _ticker = null;
    _pauseAt = null;
    _onPausedAtEnd = null;
    final f = fileController;
    fileController = null;
    f?.removeListener(_onChanged);
    await f?.dispose();
    final y = youtubeController;
    youtubeController = null;
    y?.removeListener(_onChanged);
    y?.dispose();
  }

  @override
  void dispose() {
    unawaited(disposeControllers());
    super.dispose();
  }
}

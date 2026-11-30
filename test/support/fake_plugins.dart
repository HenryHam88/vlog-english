import 'dart:io';
// Fake platform plugins so the REAL pages (player, shadowing, settings) can be
// driven in widget tests. Every call is recorded in [pluginLog] so tests can
// assert that a button really reached the platform (play, seek, record...).
import 'dart:async';

import 'package:audioplayers_platform_interface/audioplayers_platform_interface.dart';
import 'package:cross_file/cross_file.dart';
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:record_platform_interface/record_platform_interface.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';

final pluginLog = <String>[];

class FakeVideoPlayer extends VideoPlayerPlatform with MockPlatformInterfaceMixin {
  final _events = <int, StreamController<VideoEvent>>{};
  final positions = <int, Duration>{};
  var _next = 1;
  Duration duration = const Duration(seconds: 60);

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource dataSource) async => _create();
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => _create();
  int _create() {
    final id = _next++;
    _events[id] = StreamController<VideoEvent>();
    positions[id] = Duration.zero;
    scheduleMicrotask(
      () => _events[id]!.add(
        VideoEvent(eventType: VideoEventType.initialized, duration: duration, size: const Size(1280, 720)),
      ),
    );
    pluginLog.add('video.create');
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;
  @override
  Future<void> dispose(int playerId) async => pluginLog.add('video.dispose');
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> play(int playerId) async {
    pluginLog.add('video.play');
    _events[playerId]?.add(VideoEvent(eventType: VideoEventType.isPlayingStateUpdate, isPlaying: true));
  }

  @override
  Future<void> pause(int playerId) async {
    pluginLog.add('video.pause');
    _events[playerId]?.add(VideoEvent(eventType: VideoEventType.isPlayingStateUpdate, isPlaying: false));
  }

  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {
    pluginLog.add('video.seek:${position.inMilliseconds}');
    positions[playerId] = position;
  }

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<Duration> getPosition(int playerId) async => positions[playerId] ?? Duration.zero;
  @override
  Widget buildView(int playerId) => const ColoredBox(color: Color(0xFF223344));
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const ColoredBox(color: Color(0xFF223344));
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
}

class FakeRecord extends RecordPlatform with MockPlatformInterfaceMixin {
  bool recording = false;
  final _state = StreamController<RecordState>.broadcast();
  @override
  Future<void> create(String recorderId) async {}
  @override
  Future<void> start(String recorderId, RecordConfig config, {required String path}) async {
    recording = true;
    pluginLog.add('record.start');
    _state.add(RecordState.record);
  }

  @override
  Future<Stream<Uint8List>> startStream(String recorderId, RecordConfig config) async => const Stream.empty();
  @override
  Future<String?> stop(String recorderId) async {
    recording = false;
    pluginLog.add('record.stop');
    _state.add(RecordState.stop);
    return '/tmp/fake_recording.m4a';
  }

  @override
  Future<void> pause(String recorderId) async {}
  @override
  Future<void> resume(String recorderId) async {}
  @override
  Future<bool> isRecording(String recorderId) async => recording;
  @override
  Future<bool> isPaused(String recorderId) async => false;
  @override
  Future<bool> hasPermission(String recorderId, {bool request = true}) async => true;
  @override
  Future<void> dispose(String recorderId) async {}
  @override
  Future<Amplitude> getAmplitude(String recorderId) async => Amplitude(current: -30, max: -10);
  @override
  Future<bool> isEncoderSupported(String recorderId, AudioEncoder encoder) async => true;
  @override
  Future<List<InputDevice>> listInputDevices(String recorderId) async => const [];
  @override
  Future<void> cancel(String recorderId) async {}
  @override
  Stream<RecordState> onStateChanged(String recorderId) => _state.stream;
}

class FakeAudioplayers extends AudioplayersPlatformInterface with MockPlatformInterfaceMixin {
  final _events = <String, StreamController<AudioEvent>>{};
  StreamController<AudioEvent> _ctl(String id) => _events.putIfAbsent(id, StreamController<AudioEvent>.broadcast);
  @override
  Future<void> create(String playerId) async => pluginLog.add('audio.create');
  @override
  Future<void> dispose(String playerId) async {}
  @override
  Future<void> pause(String playerId) async {}
  @override
  Future<void> stop(String playerId) async => pluginLog.add('audio.stop');
  @override
  Future<void> resume(String playerId) async => pluginLog.add('audio.resume');
  @override
  Future<void> release(String playerId) async {}
  @override
  Future<void> seek(String playerId, Duration position) async {}
  @override
  Future<void> setBalance(String playerId, double balance) async {}
  @override
  Future<void> setVolume(String playerId, double volume) async {}
  @override
  Future<void> setReleaseMode(String playerId, ReleaseMode releaseMode) async {}
  @override
  Future<void> setPlaybackRate(String playerId, double playbackRate) async {}
  @override
  Future<void> setSourceUrl(String playerId, String url, {bool? isLocal, String? mimeType}) async {
    pluginLog.add('audio.source:$url');
    scheduleMicrotask(() => _ctl(playerId).add(const AudioEvent(eventType: AudioEventType.prepared, isPrepared: true)));
  }

  @override
  Future<void> setSourceBytes(String playerId, Uint8List bytes, {String? mimeType}) async {}
  @override
  Future<void> setAudioContext(String playerId, AudioContext audioContext) async {}
  @override
  Future<void> setPlayerMode(String playerId, PlayerMode playerMode) async {}
  @override
  Future<int?> getDuration(String playerId) async => 1000;
  @override
  Future<int?> getCurrentPosition(String playerId) async => 0;
  @override
  Future<void> emitLog(String playerId, String message) async {}
  @override
  Future<void> emitError(String playerId, String code, String message) async {}
  @override
  Stream<AudioEvent> getEventStream(String playerId) => _ctl(playerId).stream;
}

class FakeGlobalAudio extends GlobalAudioplayersPlatformInterface with MockPlatformInterfaceMixin {
  @override
  Future<void> init() async {}
  @override
  Future<void> setGlobalAudioContext(AudioContext ctx) async {}
  @override
  Future<void> emitGlobalLog(String message) async {}
  @override
  Future<void> emitGlobalError(String code, String message) async {}
  @override
  Stream<GlobalAudioEvent> getGlobalEventStream() => const Stream.empty();
}

class FakeWakelock extends WakelockPlusPlatformInterface with MockPlatformInterfaceMixin {
  @override
  Future<void> toggle({required bool enable}) async {}
  @override
  Future<bool> get enabled async => false;
}

late FakeVideoPlayer fakeVideo;
late FakeRecord fakeRecord;

/// Queue of answers for the next FilePicker.pickFiles calls; empty = cancel.
final filePicks = <List<String>>[];

class FakeFilePicker extends FilePickerPlatform with MockPlatformInterfaceMixin {
  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    pluginLog.add('picker.${type.name}');
    if (filePicks.isEmpty) return const [];
    return [for (final p in filePicks.removeAt(0)) _LocalPick(File(p))];
  }
}

final class _LocalPick extends PlatformFile {
  _LocalPick(this.file);
  final File file;
  @override
  String get name => file.uri.pathSegments.last;
  @override
  Uri get uri => file.uri;
  @override
  XFile get xFile => XFile(file.path);
  @override
  int? lengthSync() => file.lengthSync();
  @override
  Future<int?> length() async => file.lengthSync();
  @override
  Future<Uint8List> readAsBytes() => file.readAsBytes();
  @override
  Stream<Uint8List> readAsByteStream() => file.openRead().map(Uint8List.fromList);
}

void installFakePlugins() {
  FilePickerPlatform.instance = FakeFilePicker();
  filePicks.clear();
  fakeVideo = FakeVideoPlayer();
  fakeRecord = FakeRecord();
  VideoPlayerPlatform.instance = fakeVideo;
  RecordPlatform.instance = fakeRecord;
  AudioplayersPlatformInterface.instance = FakeAudioplayers();
  GlobalAudioplayersPlatformInterface.instance = FakeGlobalAudio();
  WakelockPlusPlatformInterface.instance = FakeWakelock();
  PackageInfo.setMockInitialValues(
    appName: '看片跟读',
    packageName: 'io.github.henryham88.vlog_english',
    version: '0.1.3',
    buildNumber: '4',
    buildSignature: '',
  );
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  // permission_handler: everything granted.
  m.setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/permissions/methods'), (call) async {
    if (call.method == 'requestPermissions') {
      return {for (final p in (call.arguments as List)) p: 1};
    }
    if (call.method == 'checkPermissionStatus') return 1;
    return null;
  });
  // flutter_secure_storage: in-memory.
  final secure = <String, String>{};
  m.setMockMethodCallHandler(const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'), (call) async {
    final a = (call.arguments as Map?)?.cast<String, dynamic>() ?? {};
    switch (call.method) {
      case 'read':
        return secure[a['key']];
      case 'write':
        secure[a['key'] as String] = a['value'] as String;
        return null;
      case 'delete':
        secure.remove(a['key']);
        return null;
      case 'readAll':
        return secure;
      case 'containsKey':
        return secure.containsKey(a['key']);
    }
    return null;
  });
}

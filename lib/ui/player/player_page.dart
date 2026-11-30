import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart' hide PlayerMode;
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

import '../../models/models.dart';
import '../../services/models_config/model_config.dart';
import '../../services/user_facing_error.dart';
import '../../services/playback.dart';
import '../../state/controllers.dart';
import '../flashcards/flashcards_page.dart';
import '../settings/settings_page.dart';
import '../widgets/app_buttons.dart';
import 'seek_bar.dart';
import 'sentence_roller.dart';
import 'tutor_panel.dart';
import 'word_panel.dart';

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.video, required this.mode});

  final VideoItem video;
  final PlayerMode mode;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final PlaybackClock _clock = PlaybackClock();
  final _scroll = ScrollController();
  final _recorder = AudioRecorder();
  final _player = AudioPlayer();

  List<Sentence> _sentences = [];
  int _index = 0;
  bool _loopLine = false;
  bool _favorited = false;
  bool _recording = false;
  bool _yourTurn = false;
  bool _scrubbing = false;
  int _sessionGen = 0;
  String? _recPath;
  _Panel _panel = _Panel.none;
  String? _status;
  bool _busy = false;

  VideoItem get _video => widget.video;
  bool get _shadow => widget.mode == PlayerMode.shadowing;

  late final LibraryController _library;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    _library = context.read<LibraryController>();
    _library.addListener(_onLibrary);
    _clock.addListener(_onTick);
    _boot();
  }

  Future<void> _boot() async {
    final library = context.read<LibraryController>();
    final study = context.read<StudyController>();
    final list = await library.sentencesFor(_video.id);
    await _clock.attach(_video);
    if (!mounted) return;
    final pipe = _library.pipelineOf(_video.id);
    setState(() {
      _sentences = list;
      if (pipe != null) {
        _status = pipe.message;
        _busy = pipe.running;
      }
    });
    if (list.isNotEmpty) {
      _favorited = await study.isFavorited(
        kind: FavoriteKind.sentence,
        textEn: list.first.enText,
        sentenceId: list.first.id,
      );
      if (mounted) setState(() {});
    }
  }

  void _onLibrary() {
    if (!mounted) return;
    unawaited(_reloadSentences());
  }

  Future<void> _reloadSentences() async {
    final list = await _library.sentencesFor(_video.id);
    if (!mounted) return;
    final pipe = _library.pipelineOf(_video.id);
    final sameLen = list.length == _sentences.length;
    final sameText = sameLen &&
        (list.isEmpty ||
            (list.last.enText == _sentences.last.enText &&
                list.last.zhText == _sentences.last.zhText &&
                list.first.zhText == _sentences.first.zhText));
    if (sameText && pipe?.message == _status) {
      // Still refresh status when a pipeline is running or just finished.
      if (pipe == null && _status != null && _sentences.isNotEmpty) {
        setState(() => _status = null);
      }
      return;
    }
    setState(() {
      _sentences = list;
      if (pipe != null) {
        _status = pipe.message;
        _busy = pipe.running;
      } else if (list.isNotEmpty) {
        _busy = false;
        if (_status != null && _status!.contains('正在')) {
          _status = '字幕已就绪，共 ${list.length} 句。';
        }
      }
    });
    if (list.isNotEmpty) {
      _syncIndexTo(_clock.position);
    }
  }

  void _onTick() {
    if (!mounted || _sentences.isEmpty || _yourTurn || _scrubbing) return;
    _syncIndexTo(_clock.position);
  }

  /// Same mapping used during playback, after a seek, and while scrubbing.
  int _indexAt(Duration pos) {
    if (_sentences.isEmpty) return 0;
    for (var k = 0; k < _sentences.length; k++) {
      if (_sentences[k].contains(pos) ||
          (k == _sentences.length - 1 && pos >= _sentences[k].start)) {
        return k;
      }
      if (pos < _sentences[k].start) {
        return k == 0 ? 0 : k - 1;
      }
    }
    return _index;
  }

  void _syncIndexTo(Duration pos, {bool scroll = true, bool favorite = true}) {
    final i = _indexAt(pos);
    if (i == _index) return;
    setState(() => _index = i);
    if (scroll) _scrollTo(i);
    if (favorite) _syncFavorite();
  }

  void _onScrubStart() {
    _sessionGen++;
    _clock.cancelPauseWindow();
    setState(() {
      _scrubbing = true;
      _yourTurn = false;
    });
  }

  void _onScrubUpdate(Duration pos) {
    if (_sentences.isNotEmpty) {
      _syncIndexTo(pos, favorite: false);
    }
  }

  Future<void> _onScrubEnd(Duration pos) async {
    _sessionGen++;
    _clock.cancelPauseWindow();
    setState(() {
      _scrubbing = false;
      _yourTurn = false;
    });
    await _clock.seek(pos);
    if (!mounted) return;
    _syncIndexTo(_clock.position);
    if (_sentences.isNotEmpty) await _syncFavorite();
  }

  Future<void> _syncFavorite() async {
    if (_sentences.isEmpty) return;
    final s = _sentences[_index];
    final v = await context.read<StudyController>().isFavorited(
          kind: FavoriteKind.sentence,
          textEn: s.enText,
          sentenceId: s.id,
        );
    if (mounted) setState(() => _favorited = v);
  }

  void _scrollTo(int i) {
    if (!_scroll.hasClients) return;
    // Approximate card height; clamp.
    final offset = (i * 132.0) - 24;
    _scroll.animateTo(
      offset.clamp(0, _scroll.position.maxScrollExtent),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _goTo(int i, {bool play = true}) async {
    if (i < 0 || i >= _sentences.length) return;
    _sessionGen++;
    _clock.cancelPauseWindow();
    setState(() {
      _index = i;
      _yourTurn = false;
      _recording = false;
    });
    _scrollTo(i);
    _syncFavorite();
    final s = _sentences[i];
    if (_shadow) {
      await _playLine(s);
    } else if (play) {
      await _clock.seek(s.start);
      await _clock.play();
    } else {
      await _clock.seek(s.start);
      await _clock.pause();
    }
  }

  Future<void> _playLine(Sentence s) async {
    _sessionGen++;
    setState(() {
      _yourTurn = false;
      _status = null;
    });
    // Auto-pause a bit longer than the line: the pause window starts at the
    // line end; "your turn" lasts 1.25× line duration (min 1.2s).
    await _clock.playUntil(s.start, s.end, onDone: () {
      if (!mounted) return;
      unawaited(_enterYourTurn(s));
    });
  }

  Future<void> _enterYourTurn(Sentence s) async {
    if (!_shadow) return;
    final gen = _sessionGen;
    setState(() => _yourTurn = true);
    final settings = context.read<SettingsController>().settings;
    if (settings.autoRecordOnPause) {
      await _startRecord();
    }
    final wait = Duration(
      milliseconds: (s.duration.inMilliseconds * 1.25).round().clamp(1200, 20000),
    );
    await Future<void>.delayed(wait);
    if (!mounted || gen != _sessionGen) return;
    if (_recording) await _stopRecord();
    if (_loopLine && !_recording) {
      await _playLine(s);
    }
  }

  Future<void> _startRecord() async {
    final ok = await Permission.microphone.request();
    if (!ok.isGranted) {
      setState(() => _status = '需要麦克风权限才能跟读录音。');
      return;
    }
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'shadow', '${_current.id}.m4a');
    await Directory(p.dirname(path)).create(recursive: true);
    await _recorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc, numChannels: 1),
      path: path,
    );
    if (!mounted) return;
    setState(() {
      _recording = true;
      _recPath = path;
      _status = '正在录音…';
    });
  }

  Future<void> _stopRecord() async {
    final path = await _recorder.stop();
    if (!mounted) return;
    setState(() {
      _recording = false;
      if (path != null) _recPath = path;
      _status = '录音已保存。可以对照原句回放。';
    });
    await context.read<LibraryController>().logShadow();
  }

  Future<void> _playRecording() async {
    if (_recPath == null) return;
    await _player.stop();
    await _player.play(DeviceFileSource(_recPath!));
  }

  Future<void> _playOriginal() async {
    await _playLine(_current);
  }

  Sentence get _current => _sentences[_index];

  Future<void> _toggleFavorite() async {
    if (_sentences.isEmpty) return;
    final study = context.read<StudyController>();
    final s = _current;
    await study.toggleFavorite(
          kind: FavoriteKind.sentence,
          textEn: s.enText,
          textZh: s.zhText,
          videoId: _video.id,
          sentenceId: s.id,
        );
    await _syncFavorite();
  }

  Future<void> _importSrt() async {
    final library = context.read<LibraryController>();
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['srt', 'vtt', 'txt'],
    );
    if (picked.isEmpty || picked.first.path == null) return;
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await library.attachSubtitles(_video, picked.first.path!);
      final list = await library.sentencesFor(_video.id);
      if (!mounted) return;
      setState(() {
        _sentences = list;
        _index = 0;
      });
    } catch (e) {
      if (mounted) setState(() => _status = userFacingError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runAsr() async {
    setState(() {
      _busy = true;
      _status = '正在分离音轨并识别，请稍候…';
    });
    final library = context.read<LibraryController>();
    try {
      await library.transcribeWithAsr(_video);
      final list = await library.sentencesFor(_video.id);
      if (!mounted) return;
      setState(() {
        _sentences = list;
        _index = 0;
        _status = '识别完成，共 ${list.length} 句。时间轴未改动。';
      });
    } catch (e) {
      if (mounted) setState(() => _status = userFacingError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _organize() async {
    setState(() {
      _busy = true;
      final model = context.read<SettingsController>().settings.resolve(ModelRole.organize)?.model;
      _status = '正在用 ${model ?? 'AI'} 翻译并轻度整理英文（不会改时间轴）…';
    });
    final library = context.read<LibraryController>();
    try {
      await library.organizeWithAi(_video);
      final list = await library.sentencesFor(_video.id);
      if (!mounted) return;
      setState(() {
        _sentences = list;
        _status = '整理完成。';
      });
    } catch (e) {
      if (mounted) setState(() => _status = userFacingError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _contextBlob {
    final buf = StringBuffer();
    buf.writeln('影片：${_video.title}');
    if (_sentences.isNotEmpty) {
      final s = _current;
      buf.writeln('当前句子 #${s.sortIndex}（${s.startMs}–${s.endMs} ms）：');
      buf.writeln(s.enText);
      if (s.zhText.isNotEmpty) buf.writeln(s.zhText);
    }
    final study = context.read<StudyController>();
    final related = study.cards.where((c) => c.firstVideoId == _video.id).take(12);
    if (related.isNotEmpty) {
      buf.writeln('本片已确认的闪卡：');
      for (final c in related) {
        buf.writeln('- ${c.front}：${c.backZh}');
      }
    }
    buf.writeln('字幕摘录：');
    for (final s in _sentences.take(40)) {
      buf.writeln('[${s.sortIndex}] ${s.enText}');
    }
    return buf.toString();
  }

  @override
  void dispose() {
    WakelockPlus.disable();
    _library.removeListener(_onLibrary);
    _clock.removeListener(_onTick);
    _clock.dispose();
    _scroll.dispose();
    unawaited(_recorder.dispose());
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = _shadow ? '影子跟读' : '只看';
    return Scaffold(
      appBar: AppBar(
        leading: CircleIconBtn(
          icon: Icons.arrow_back_rounded,
          background: Colors.transparent,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Column(
          children: [
            Text(title),
            Text(
              _video.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          CircleIconBtn(
            icon: _favorited ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            tooltip: '收藏本句',
            foreground: _favorited ? scheme.error : null,
            background: Colors.transparent,
            onPressed: _sentences.isEmpty ? null : _toggleFavorite,
          ),
          CircleIconBtn(
            icon: Icons.auto_awesome_rounded,
            tooltip: 'AI 伴学',
            background: Colors.transparent,
            onPressed: () => setState(() => _panel = _panel == _Panel.tutor ? _Panel.none : _Panel.tutor),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(
        children: [
          _VideoPane(
            clock: _clock,
            poster: _video.posterPath,
            title: _video.title,
            onSeek: _onScrubEnd,
            onDragStart: _onScrubStart,
            onDragUpdate: _onScrubUpdate,
          ),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Text(_status!, style: Theme.of(context).textTheme.bodySmall),
            ),
          Expanded(
            child: Stack(
              children: [
                Column(
                  children: [
                    if (_sentences.isEmpty)
                      Expanded(child: _EmptyCaptions(
                        busy: _busy,
                        message: _library.pipelineOf(_video.id)?.message ?? _status,
                        running: _library.pipelineOf(_video.id)?.running ?? _busy,
                        failed: _library.pipelineOf(_video.id)?.error ?? false,
                        isYoutube: _video.isYoutube,
                        hasAsr: context.watch<SettingsController>().settings.hasAsr,
                        onImport: _importSrt,
                        onAsr: _runAsr,
                        onSettings: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => Scaffold(
                                appBar: AppBar(title: const Text('模型与识别')),
                                body: const SettingsPage(),
                              ),
                            ),
                          );
                        },
                      ))
                    else
                      Expanded(
                        child: SentenceRoller(
                          sentences: _sentences,
                          currentIndex: _index,
                          controller: _scroll,
                          onTapSentence: (i) => _goTo(i, play: !_shadow),
                          onTapWord: (s, w) => setState(() {
                            _index = _sentences.indexWhere((e) => e.id == s.id);
                            _panel = _Panel.word;
                            _word = w;
                          }),
                          onLongPressSentence: (s) => setState(() {
                            _index = _sentences.indexWhere((e) => e.id == s.id);
                            _panel = _Panel.word;
                            _word = s.enText;
                          }),
                        ),
                      ),
                    _Controls(
                      shadow: _shadow,
                      playing: _clock.isPlaying,
                      yourTurn: _yourTurn,
                      recording: _recording,
                      hasRecording: _recPath != null,
                      loopLine: _loopLine,
                      canPrev: _index > 0,
                      canNext: _index < _sentences.length - 1,
                      onPrev: () => _goTo(_index - 1),
                      onNext: () => _goTo(_index + 1),
                      onTogglePlay: () async {
                        final library = context.read<LibraryController>();
                        if (_shadow) {
                          await _playLine(_current);
                        } else {
                          await _clock.toggle();
                          if (_clock.isPlaying) {
                            await library.logWatch();
                          }
                        }
                      },
                      onRecord: () async {
                        if (_recording) {
                          await _stopRecord();
                        } else {
                          await _startRecord();
                        }
                      },
                      onPlayMine: _playRecording,
                      onPlayOrig: _playOriginal,
                      onToggleLoop: () => setState(() => _loopLine = !_loopLine),
                      onOrganize: _organize,
                      onImportSrt: _importSrt,
                      onCards: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => FlashcardsPage(videoId: _video.id, videoTitle: _video.title),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                if (_panel == _Panel.tutor)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: TutorPanel(
                      contextBlob: _contextBlob,
                      sentence: _sentences.isEmpty ? null : _current,
                      videoId: _video.id,
                      seed: _tutorSeed,
                      onClose: () => setState(() {
                        _panel = _Panel.none;
                        _tutorSeed = null;
                      }),
                    ),
                  ),
                if (_panel == _Panel.word && _sentences.isNotEmpty)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: WordPanel(
                      video: _video,
                      sentence: _current,
                      initialText: _word ?? '',
                      onClose: () => setState(() => _panel = _Panel.none),
                      onAskAi: (text) {
                        setState(() {
                          _word = text;
                          _panel = _Panel.tutor;
                          _tutorSeed = '请讲解：「$text」\n所在句子：${_current.enText}';
                        });
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String? _word;
  String? _tutorSeed;
}

enum _Panel { none, tutor, word }

class _VideoPane extends StatelessWidget {
  const _VideoPane({
    required this.clock,
    this.poster,
    required this.title,
    required this.onSeek,
    this.onDragStart,
    this.onDragUpdate,
  });
  final PlaybackClock clock;
  final String? poster;
  final String title;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onDragStart;
  final ValueChanged<Duration>? onDragUpdate;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: clock,
      builder: (context, _) {
        Widget content;
        if (clock.youtubeController != null && clock.ready) {
          content = YoutubePlayer(
            controller: clock.youtubeController!,
            showVideoProgressIndicator: false,
            bottomActions: const [],
          );
        } else if (clock.fileController != null && clock.ready) {
          content = FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: clock.fileController!.value.size.width,
              height: clock.fileController!.value.size.height,
              child: VideoPlayer(clock.fileController!),
            ),
          );
        } else {
          content = _Poster(poster: poster, title: title, error: clock.error);
        }
        return AspectRatio(
          aspectRatio: 16 / 9,
          child: ColoredBox(
            color: Colors.black,
            child: Stack(
              fit: StackFit.expand,
              children: [
                content,
                if (clock.error != null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        clock.error!,
                        style: const TextStyle(color: Colors.white),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.72),
                        ],
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 28, 8, 4),
                      child: VideoSeekBar(
                        position: clock.position,
                        duration: clock.duration,
                        onSeek: onSeek,
                        onDragStart: onDragStart,
                        onDragUpdate: onDragUpdate,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Poster extends StatelessWidget {
  const _Poster({this.poster, required this.title, this.error});
  final String? poster;
  final String title;
  final String? error;

  @override
  Widget build(BuildContext context) {
    Widget image;
    if (poster != null && poster!.startsWith('assets/')) {
      image = Image.asset(poster!, fit: BoxFit.cover);
    } else if (poster != null && File(poster!).existsSync()) {
      image = Image.file(File(poster!), fit: BoxFit.cover);
    } else {
      image = Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF9EB6C4), Color(0xFFE6D5B8), Color(0xFF8FA68B)],
          ),
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        image,
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Color(0x66000000)],
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              title,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyCaptions extends StatelessWidget {
  const _EmptyCaptions({
    required this.busy,
    required this.onImport,
    required this.onAsr,
    required this.onSettings,
    this.message,
    this.running = false,
    this.failed = false,
    this.isYoutube = false,
    this.hasAsr = false,
  });
  final bool busy;
  final VoidCallback onImport;
  final VoidCallback onAsr;
  final VoidCallback onSettings;
  final String? message;
  final bool running;
  final bool failed;
  final bool isYoutube;
  final bool hasAsr;

  @override
  Widget build(BuildContext context) {
    final body = message?.trim().isNotEmpty == true
        ? message!
        : running
            ? (isYoutube ? '没有公开字幕，正在准备音轨…' : '正在准备音轨…')
            : isYoutube
                ? '还没有带时间轴的字幕。导入时会先尝试公开字幕；没有的话会自动转写音轨。请先在「我的 → 模型与识别」配置语音识别。若拉取失败，再导入本地 SRT。'
                : '请导入本地 SRT / VTT，或在「我的 → 模型与识别」配置语音识别后，对这段视频的音轨做转写。';
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (running)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 2.6),
              ),
            )
          else
            Icon(
              failed ? Icons.info_outline_rounded : Icons.subtitles_off_outlined,
              size: 40,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          const SizedBox(height: 12),
          Text(
            running ? '正在生成同步字幕' : '还没有带时间轴的字幕',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          if (!running) ...[
            const SizedBox(height: 18),
            if (!hasAsr)
              PillButton(
                label: '去设置识别',
                icon: Icons.tune_rounded,
                expand: true,
                onPressed: onSettings,
              ),
            if (!hasAsr) const SizedBox(height: 10),
            PillButton(
              label: hasAsr ? '开始转写' : '用语音识别生成字幕',
              icon: Icons.mic_none_rounded,
              expand: true,
              tone: hasAsr ? PillTone.primary : PillTone.neutral,
              onPressed: busy ? null : onAsr,
            ),
            const SizedBox(height: 10),
            PillOutlineButton(
              label: '导入 SRT / VTT',
              icon: Icons.subtitles_outlined,
              expand: true,
              onPressed: busy ? null : onImport,
            ),
          ],
        ],
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.shadow,
    required this.playing,
    required this.yourTurn,
    required this.recording,
    required this.hasRecording,
    required this.loopLine,
    required this.canPrev,
    required this.canNext,
    required this.onPrev,
    required this.onNext,
    required this.onTogglePlay,
    required this.onRecord,
    required this.onPlayMine,
    required this.onPlayOrig,
    required this.onToggleLoop,
    required this.onOrganize,
    required this.onImportSrt,
    required this.onCards,
  });

  final bool shadow;
  final bool playing;
  final bool yourTurn;
  final bool recording;
  final bool hasRecording;
  final bool loopLine;
  final bool canPrev;
  final bool canNext;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onTogglePlay;
  final VoidCallback onRecord;
  final VoidCallback onPlayMine;
  final VoidCallback onPlayOrig;
  final VoidCallback onToggleLoop;
  final VoidCallback onOrganize;
  final VoidCallback onImportSrt;
  final VoidCallback onCards;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        children: [
          if (yourTurn)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                recording ? '正在跟读，再说一遍…' : '现在轮到你了，点录音开始跟读。不会自动跳到下一句。',
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ),
          Row(
            children: [
              Expanded(
                child: PillButton(
                  label: '上一句',
                  icon: Icons.skip_previous_rounded,
                  tone: PillTone.neutral,
                  onPressed: canPrev ? onPrev : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: PillButton(
                  label: playing ? '暂停' : (shadow ? '跟读' : '播放'),
                  icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  onPressed: onTogglePlay,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: PillButton(
                  label: '下一句',
                  icon: Icons.skip_next_rounded,
                  tone: PillTone.neutral,
                  onPressed: canNext ? onNext : null,
                ),
              ),
            ],
          ),
          if (shadow) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: PillButton(
                    label: recording ? '停止录音' : '录音',
                    icon: recording ? Icons.stop_rounded : Icons.mic_rounded,
                    tone: recording ? PillTone.danger : PillTone.tinted,
                    onPressed: onRecord,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: PillButton(
                    label: '回放',
                    icon: Icons.headset_rounded,
                    tone: PillTone.neutral,
                    onPressed: hasRecording ? onPlayMine : null,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: PillButton(
                    label: '原句',
                    icon: Icons.volume_up_rounded,
                    tone: PillTone.neutral,
                    onPressed: onPlayOrig,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                SoftChip(
                  label: '单句循环',
                  icon: Icons.repeat_one_rounded,
                  selected: loopLine,
                  onTap: onToggleLoop,
                ),
                const SizedBox(width: 8),
                SoftChip(label: '整理译文', icon: Icons.translate_rounded, onTap: onOrganize),
                const SizedBox(width: 8),
                SoftChip(label: '本片闪卡', icon: Icons.style_outlined, onTap: onCards),
              ],
            ),
          ] else ...[
            const SizedBox(height: 8),
            Row(
              children: [
                SoftChip(label: '整理译文', icon: Icons.translate_rounded, onTap: onOrganize),
                const SizedBox(width: 8),
                SoftChip(label: '本片闪卡', icon: Icons.style_outlined, onTap: onCards),
                const SizedBox(width: 8),
                SoftChip(label: '导入字幕', icon: Icons.subtitles_outlined, onTap: onImportSrt),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

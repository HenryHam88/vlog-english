import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/app_database.dart';
import '../models/models.dart';
import '../services/asr/asr.dart';
import '../services/cet_service.dart';
import '../services/llm_client.dart';
import '../services/models_config/model_config.dart';
import '../services/media_extract.dart';
import '../services/settings_store.dart';
import '../services/subtitle_parser.dart';
import '../services/youtube_service.dart';
import '../services/user_facing_error.dart';

const _uuid = Uuid();

class ThemeController extends ChangeNotifier {
  ThemeController(this._settings);
  final SettingsController _settings;

  ThemePref get pref => _settings.settings.theme;

  ThemeMode get themeMode => switch (pref) {
        ThemePref.system => ThemeMode.system,
        ThemePref.light => ThemeMode.light,
        ThemePref.dark => ThemeMode.dark,
      };

  Future<void> setPref(ThemePref value) => _settings.update((s) => s.theme = value);
}

class SettingsController extends ChangeNotifier {
  SettingsController({SettingsStore? store}) : _store = store ?? SettingsStore();

  final SettingsStore _store;
  AppSettings settings = AppSettings();
  bool loaded = false;

  Future<void> load() async {
    settings = await _store.load();
    loaded = true;
    notifyListeners();
  }

  Future<void> deleteProvider(String id) async {
    await update((s) {
      s.providers.removeWhere((p) => p.id == id && !p.builtin);
      for (final r in ModelRole.values) {
        if (s.roles[r]?.providerId == id) s.roles[r] = RoleBinding.none;
      }
    });
    await _store.forgetKey(id);
  }

  Future<void> update(void Function(AppSettings) fn) async {
    fn(settings);
    await _store.save(settings);
    notifyListeners();
  }
}

class LibraryController extends ChangeNotifier {
  LibraryController(this._db, this._settings);

  final AppDatabase _db;
  final SettingsController _settings;
  final YoutubeService _youtube = YoutubeService();

  List<VideoItem> videos = [];
  TodayStats today = const TodayStats();
  bool ready = false;
  String? error;
  final Map<String, PipelineStatus> pipelines = {};
  final Set<String> _pipelineLocks = {};

  PipelineStatus? pipelineOf(String videoId) => pipelines[videoId];

  void _setPipeline(
    String id,
    String message, {
    double? fraction,
    bool running = true,
    bool error = false,
  }) {
    pipelines[id] = PipelineStatus(
      message: message,
      fraction: fraction,
      running: running,
      error: error,
    );
    notifyListeners();
  }

  void _clearPipeline(String id) {
    if (pipelines.remove(id) != null) notifyListeners();
  }

  Future<void> load() async {
    try {
      await _seedDemoIfNeeded();
      videos = await _db.allVideos();
      today = await _db.todayStats();
      ready = true;
      error = null;
    } catch (e) {
      error = userFacingError(e);
    }
    notifyListeners();
  }

  Future<void> refreshToday() async {
    today = await _db.todayStats();
    notifyListeners();
  }

  Future<void> _seedDemoIfNeeded() async {
    final existing = await _db.videoById('demo-harbor-cafe');
    if (existing != null) return;
    final raw = await rootBundle.loadString('assets/demo/harbor_cafe.json');
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final video = VideoItem(
      id: 'demo-harbor-cafe',
      title: json['title'] as String? ?? '港口咖啡馆的早晨',
      sourceType: VideoSourceType.demo,
      uri: 'assets/demo/harbor_cafe.mp4',
      durationMs: json['duration_ms'] as int?,
      posterPath: 'assets/demo/harbor_cafe_poster.jpg',
      captionSource: CaptionSource.demo,
      createdAt: DateTime.now(),
      lastOpenedAt: DateTime.now(),
    );
    await _db.upsertVideo(video);
    final sentences = <Sentence>[];
    final list = (json['sentences'] as List?) ?? const [];
    for (final item in list) {
      final m = item as Map<String, dynamic>;
      final index = m['index'] as int;
      sentences.add(
        Sentence(
          id: 'demo-harbor-cafe-$index',
          videoId: video.id,
          sortIndex: index,
          startMs: m['start_ms'] as int,
          endMs: m['end_ms'] as int,
          enText: m['en'] as String,
          zhText: m['zh'] as String? ?? '',
          rawEn: m['en'] as String,
        ),
      );
    }
    await _db.replaceSentences(video.id, sentences);
  }

  Future<List<Sentence>> sentencesFor(String videoId) => _db.sentencesFor(videoId);

  Future<void> touch(VideoItem video) async {
    final updated = video.copyWith(lastOpenedAt: DateTime.now());
    await _db.upsertVideo(updated);
    await load();
  }

  Future<void> deleteVideo(String id) async {
    if (id == 'demo-harbor-cafe') {
      // Allow hiding? Keep demo always; user can still delete local copies only.
    }
    await _db.deleteVideo(id);
    _clearPipeline(id);
    await load();
  }

  Future<VideoItem> importLocal({
    required String videoPath,
    required String title,
    String? subtitlePath,
    List<TimedCue>? cues,
    CaptionSource captionSource = CaptionSource.none,
  }) async {
    final id = _uuid.v4();
    final dir = await getApplicationDocumentsDirectory();
    final ext = p.extension(videoPath).isEmpty ? '.mp4' : p.extension(videoPath);
    final dest = p.join(dir.path, 'videos', '$id$ext');
    await Directory(p.dirname(dest)).create(recursive: true);
    await File(videoPath).copy(dest);

    var source = captionSource;
    var parsed = cues ?? const <TimedCue>[];
    if (parsed.isEmpty && subtitlePath != null) {
      final raw = await File(subtitlePath).readAsString();
      parsed = SubtitleParser.parse(raw, fileName: subtitlePath);
      source = subtitlePath.toLowerCase().endsWith('.vtt')
          ? CaptionSource.vtt
          : CaptionSource.srt;
    }
    final video = VideoItem(
      id: id,
      title: title,
      sourceType: VideoSourceType.local,
      uri: dest,
      captionSource: parsed.isEmpty ? CaptionSource.none : source,
      createdAt: DateTime.now(),
      lastOpenedAt: DateTime.now(),
      sentenceCount: parsed.length,
    );
    await _db.upsertVideo(video);
    if (parsed.isNotEmpty) {
      await _db.replaceSentences(id, _cuesToSentences(id, parsed));
    }
    await load();
    return (await _db.videoById(id))!;
  }

  Future<VideoItem> importYoutube(
    String url, {
    void Function(String message, double? fraction)? onProgress,
  }) async {
    onProgress?.call('正在获取视频信息…', null);
    final result = await _youtube.fetch(url);
    final id = 'yt-${result.videoId}';
    final existing = await _db.videoById(id);
    final decision = CaptionImportDecision.decide(
      officialCues: result.cues,
      hasAsr: _settings.settings.hasAsr,
    );

    var captionSource = existing?.captionSource ?? CaptionSource.none;
    var sentenceCount = existing?.sentenceCount ?? 0;
    if (decision.plan == CaptionImportPlan.official) {
      captionSource = CaptionSource.official;
      sentenceCount = result.cues.length;
    }

    final video = VideoItem(
      id: id,
      title: result.title,
      sourceType: VideoSourceType.youtube,
      uri: 'https://www.youtube.com/watch?v=${result.videoId}',
      youtubeId: result.videoId,
      durationMs: result.duration?.inMilliseconds ?? existing?.durationMs,
      captionSource: captionSource,
      createdAt: existing?.createdAt ?? DateTime.now(),
      lastOpenedAt: DateTime.now(),
      sentenceCount: sentenceCount,
    );
    await _db.upsertVideo(video);
    if (decision.plan == CaptionImportPlan.official) {
      await _db.replaceSentences(id, _cuesToSentences(id, result.cues));
    }
    await load();
    var item = (await _db.videoById(id))!;

    if (decision.plan == CaptionImportPlan.official) {
      if (_settings.settings.hasOrganize) {
        onProgress?.call('正在翻译并整理字幕…', null);
        _setPipeline(id, '正在翻译并整理字幕…');
        try {
          await organizeWithAi(item);
          item = (await _db.videoById(id))!;
        } catch (_) {
          // Keep English cards; 「整理译文」 remains available.
        }
        _clearPipeline(id);
      }
      return item;
    }

    if (item.hasCaptions) {
      return item;
    }

    if (decision.plan == CaptionImportPlan.configureAsr) {
      _setPipeline(
        id,
        '没有公开字幕。请到「我的 → 模型与识别」配置语音识别，配置后可在播放页点「开始转写」。也可以导入本地 SRT。',
        running: false,
        error: true,
      );
      return item;
    }

    // Visible immediately, before the background job's first await.
    _setPipeline(id, '没有公开字幕，正在准备拉取音轨…');
    unawaited(transcribeWithAsr(item).catchError((Object _) {}));
    return item;
  }

  Future<void> attachSubtitles(VideoItem video, String subtitlePath) async {
    final raw = await File(subtitlePath).readAsString();
    final cues = SubtitleParser.parse(raw, fileName: subtitlePath);
    if (cues.isEmpty) {
      throw CaptionPipelineException('没能从这份字幕文件里读出带时间的句子，请确认是 SRT 或 VTT。');
    }
    final source = subtitlePath.toLowerCase().endsWith('.vtt')
        ? CaptionSource.vtt
        : CaptionSource.srt;
    await _db.replaceSentences(video.id, _cuesToSentences(video.id, cues));
    await _db.upsertVideo(video.copyWith(captionSource: source, sentenceCount: cues.length));
    await load();
  }

  Future<void> attachCues(VideoItem video, List<TimedCue> cues, CaptionSource source) async {
    if (cues.isEmpty) {
      throw CaptionPipelineException('没有可用的句子。');
    }
    await _db.replaceSentences(video.id, _cuesToSentences(video.id, cues));
    await _db.upsertVideo(video.copyWith(captionSource: source, sentenceCount: cues.length));
    await load();
  }

  Future<void> transcribeWithAsr(VideoItem video) async {
    if (video.isAsset) {
      throw CaptionPipelineException('演示短片已经带有字幕，无需识别。');
    }
    if (_pipelineLocks.contains(video.id)) return;
    if (video.isYoutube && (video.youtubeId == null || video.youtubeId!.isEmpty)) {
      throw CaptionPipelineException('缺少 YouTube 视频编号，无法拉取音轨。');
    }
    if (!_settings.settings.hasAsr) {
      const msg =
          '还没有配置语音识别。请到「我的 → 模型与识别」给「语音识别」选一个已填密钥的服务商和模型；也可以直接导入本地 SRT / VTT 字幕。';
      _setPipeline(video.id, msg, running: false, error: true);
      throw CaptionPipelineException(msg);
    }
    _pipelineLocks.add(video.id);
    String? audioPath;
    try {
      final cache = await getTemporaryDirectory();
      final dir = p.join(cache.path, 'asr');
      await Directory(dir).create(recursive: true);
      if (video.isYoutube) {
        _setPipeline(video.id, '没有公开字幕，正在拉取音轨…');
        audioPath = await _youtube.downloadAudio(
          videoId: video.youtubeId!,
          destDir: dir,
          fileStem: video.id,
          onProgress: (received, total) {
            final frac = (total != null && total > 0) ? received / total : null;
            final pct = frac == null ? '' : ' ${(frac * 100).clamp(0, 100).round()}%';
            _setPipeline(video.id, '没有公开字幕，正在拉取音轨$pct…', fraction: frac);
          },
        );
      } else {
        _setPipeline(video.id, '正在分离音轨…');
        audioPath = p.join(dir, '${video.id}.m4a');
        await MediaExtract.extractAudio(video.uri, audioPath);
      }
      await _transcribePreparedAudio(video, audioPath);
      if (_settings.settings.hasOrganize) {
        _setPipeline(video.id, '正在翻译并整理字幕…');
        try {
          await organizeWithAi(video);
        } catch (_) {}
      }
      _clearPipeline(video.id);
    } catch (e) {
      final msg = userFacingError(e, fallback: '转写没有完成。请稍后重试，或改用本地视频和 SRT。');
      _setPipeline(video.id, msg, running: false, error: true);
      throw CaptionPipelineException(msg);
    } finally {
      _pipelineLocks.remove(video.id);
      final path = audioPath;
      if (path != null) {
        try {
          final file = File(path);
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    }
  }

  /// Window used when the provider returns text without timestamps.
  static const untimedWindowMs = 20 * 1000;

  Future<void> _transcribePreparedAudio(VideoItem video, String audioPath) async {
    final asr = AsrClient.forSettings(_settings.settings);
    final fileLen = await File(audioPath).length();
    var durationMs = await MediaExtract.durationMs(audioPath) ?? 0;
    if (durationMs <= 0) durationMs = video.durationMs ?? 0;
    final plan = TranscribePlan.decide(
      durationMs: durationMs,
      fileBytes: fileLen,
      maxUploadBytes: asr.maxUploadBytes,
    );

    if (plan.single) {
      _setPipeline(video.id, '正在转写音轨…');
      final r = await asr.transcribe(audioPath);
      if (r.timed && r.cues.isNotEmpty) {
        await attachCues(video, splitLongCues(r.cues), CaptionSource.asr);
        return;
      }
      if (!r.timed && r.text.isNotEmpty && durationMs > 0 && durationMs <= untimedWindowMs * 2) {
        await attachCues(video, spreadUntimedText(r.text, startMs: 0, endMs: durationMs), CaptionSource.asr);
        return;
      }
      if (durationMs <= 0 || r.timed) {
        throw CaptionPipelineException('识别完成，但没有得到带时间戳的句子。请改用本地 SRT / VTT。');
      }
      // Untimed answer for a long file: redo in short windows below.
    }

    var windowMs = plan.single ? untimedWindowMs : plan.windowMs;
    var all = <TimedCue>[];
    var start = 0;
    while (start < durationMs) {
      final end = start + windowMs > durationMs ? durationMs : start + windowMs;
      final total = (durationMs / windowMs).ceil();
      final index = (start / windowMs).floor() + 1;
      _setPipeline(
        video.id,
        '正在转写音轨（第 $index/$total 段）…',
        fraction: (index - 1) / total,
      );
      final slice = p.join(p.dirname(audioPath), '${video.id}_$start.m4a');
      try {
        try {
          await MediaExtract.sliceAudio(src: audioPath, dest: slice, startMs: start, endMs: end);
        } catch (_) {
          if (all.isEmpty && fileLen <= asr.maxUploadBytes) {
            // Slicing unavailable: one whole-file request is the best we can do.
            _setPipeline(video.id, '正在转写整段音轨…');
            final r = await asr.transcribe(audioPath);
            final cues = r.timed
                ? splitLongCues(r.cues)
                : spreadUntimedText(r.text, startMs: 0, endMs: durationMs);
            if (cues.isEmpty) {
              throw CaptionPipelineException('识别完成，但没有得到句子。请改用本地 SRT / VTT。');
            }
            await attachCues(video, cues, CaptionSource.asr);
            return;
          }
          rethrow;
        }
        final r = await asr.transcribe(slice);
        if (!r.timed && windowMs > untimedWindowMs) {
          // Provider ignores timestamps: restart with short windows so the
          // estimated times stay within a few seconds.
          windowMs = untimedWindowMs;
          all = <TimedCue>[];
          start = 0;
          continue;
        }
        final local = r.timed
            ? splitLongCues(r.cues)
            : spreadUntimedText(r.text, startMs: 0, endMs: end - start);
        all.addAll(offsetCues(local, offsetMs: start, startIndex: all.length + 1));
        if (all.isNotEmpty) await attachCues(video, all, CaptionSource.asr);
      } finally {
        try {
          final f = File(slice);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      start = end;
    }
    if (all.isEmpty) {
      throw CaptionPipelineException('识别完成，但没有得到句子。请改用本地 SRT / VTT。');
    }
  }

  Future<void> organizeWithAi(VideoItem video) async {
    final sentences = await _db.sentencesFor(video.id);
    if (sentences.isEmpty) {
      throw CaptionPipelineException('还没有字幕，无法整理。请先导入 SRT 或进行语音识别。');
    }
    final client = LlmClient(_settings.settings);
    const size = 35;
    for (var i = 0; i < sentences.length; i += size) {
      final end = (i + size > sentences.length) ? sentences.length : i + size;
      final batch = sentences.sublist(i, end);
      final patches = await client.organize(batch: batch);
      final byId = {for (final s in batch) s.id: s};
      for (final patch in patches) {
        final original = byId[patch.id];
        if (original == null) continue;
        await _db.updateSentenceText(
          patch.id,
          en: patch.en,
          zh: patch.zh,
        );
      }
    }
    await load();
  }

  Future<void> logWatch() async {
    await _db.logEvent('watch');
    await refreshToday();
  }

  Future<void> logShadow() async {
    await _db.logEvent('shadow');
    await refreshToday();
  }

  List<Sentence> _cuesToSentences(String videoId, List<TimedCue> cues) {
    return [
      for (final c in cues)
        Sentence(
          id: '$videoId-${c.index}',
          videoId: videoId,
          sortIndex: c.index,
          startMs: c.startMs,
          endMs: c.endMs,
          enText: c.text,
          zhText: '',
          rawEn: c.text,
        ),
    ];
  }
}

class StudyController extends ChangeNotifier {
  StudyController(this._db);

  final AppDatabase _db;
  final CetService _cet = CetService();

  List<VocabCard> cards = [];
  List<FavoriteItem> favorites = [];
  CetLists? cetLists;
  bool ready = false;

  Future<void> load() async {
    cards = await _db.allCards();
    favorites = await _db.allFavorites();
    cetLists ??= await _cet.load();
    ready = true;
    notifyListeners();
  }

  Future<List<VocabCard>> cardsForVideo(String videoId) => _db.cardsForVideo(videoId);

  Future<VocabCard> addCard({
    required String front,
    required String backZh,
    required CardSource source,
    String? phonetic,
    String? exampleEn,
    String? exampleZh,
    String? videoId,
    String? sentenceId,
  }) async {
    final lemma = WordTokenizer.normalizeLemma(front);
    if (lemma.isEmpty) {
      throw StateError('请先选一个单词或短语。');
    }
    final existing = await _db.cardByLemma(lemma);
    if (existing != null) {
      if (videoId != null) await _db.linkCardVideo(existing.id, videoId);
      await load();
      return existing;
    }
    final card = VocabCard(
      id: _uuid.v4(),
      lemma: lemma,
      front: front.trim(),
      backZh: backZh.trim(),
      phonetic: phonetic,
      exampleEn: exampleEn,
      exampleZh: exampleZh,
      source: source,
      firstVideoId: videoId,
      sentenceId: sentenceId,
      status: CardStatus.fresh,
      createdAt: DateTime.now(),
    );
    await _db.upsertCard(card, videoId: videoId);
    await _db.logEvent('card_add', videoId: videoId);
    await load();
    return card;
  }

  Future<void> review(VocabCard card, {required bool remembered}) async {
    final now = DateTime.now();
    VocabCard next;
    if (!remembered) {
      next = card.copyWith(
        status: CardStatus.learning,
        intervalDays: 0,
        dueAt: now,
        reps: 0,
      );
    } else {
      final interval = card.intervalDays <= 0
          ? 1.0
          : card.intervalDays < 3
              ? 3.0
              : card.intervalDays < 7
                  ? 7.0
                  : card.intervalDays < 14
                      ? 14.0
                      : 30.0;
      next = card.copyWith(
        status: CardStatus.known,
        intervalDays: interval,
        dueAt: now.add(Duration(days: interval.round())),
        reps: card.reps + 1,
      );
    }
    await _db.updateCard(next);
    await _db.logEvent('card_review');
    await load();
  }

  Future<void> deleteCard(String id) async {
    await _db.deleteCard(id);
    await load();
  }

  Future<FavoriteItem> toggleFavorite({
    required FavoriteKind kind,
    required String textEn,
    String? textZh,
    String? videoId,
    String? sentenceId,
  }) async {
    final existing = await _db.findFavorite(
      kind: kind,
      textEn: textEn,
      sentenceId: kind == FavoriteKind.sentence ? sentenceId : null,
    );
    if (existing != null) {
      await _db.deleteFavorite(existing.id);
      await load();
      return existing;
    }
    final item = FavoriteItem(
      id: _uuid.v4(),
      kind: kind,
      textEn: textEn,
      textZh: textZh,
      videoId: videoId,
      sentenceId: sentenceId,
      createdAt: DateTime.now(),
    );
    await _db.upsertFavorite(item);
    await load();
    return item;
  }

  Future<bool> isFavorited({
    required FavoriteKind kind,
    required String textEn,
    String? sentenceId,
  }) async {
    final existing = await _db.findFavorite(
      kind: kind,
      textEn: textEn,
      sentenceId: kind == FavoriteKind.sentence ? sentenceId : null,
    );
    return existing != null;
  }

  Future<void> removeFavorite(String id) async {
    await _db.deleteFavorite(id);
    await load();
  }

  List<CetGapEntry> cetGaps({
    required bool cet6,
    Set<String>? videoLemmas,
    bool onlyUnlearned = false,
  }) {
    final lists = cetLists;
    if (lists == null) return const [];
    final ordered = cet6 ? lists.cet6All : lists.cet4;
    var entries = CetService.compare(
      orderedList: ordered,
      cards: cards,
      videoLemmas: videoLemmas,
    );
    if (onlyUnlearned) {
      entries = entries.where((e) => !e.known).toList();
    }
    return entries;
  }
}


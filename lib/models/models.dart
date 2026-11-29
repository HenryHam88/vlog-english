enum VideoSourceType { demo, local, youtube }

enum CaptionSource { official, srt, vtt, asr, demo, none }

enum PlayerMode { watch, shadowing }

enum FavoriteKind { sentence, word }

enum CardSource { tap, favorite, ai }

enum CardStatus { fresh, learning, known }

enum ThemePref { system, light, dark }

enum AsrProvider {
  aliyunBailian,
  funasrSenseVoice,
  whisperX,
  openaiWhisper,
  groqWhisper,
  tencent,
  xunfei,
  azureMai,
  deepgram,
}

extension AsrProviderX on AsrProvider {
  String get id => name;

  String get label => switch (this) {
        AsrProvider.aliyunBailian => '阿里云百炼',
        AsrProvider.funasrSenseVoice => 'FunASR / SenseVoice',
        AsrProvider.whisperX => 'WhisperX（自建服务）',
        AsrProvider.openaiWhisper => 'OpenAI Whisper',
        AsrProvider.groqWhisper => 'Groq Whisper',
        AsrProvider.tencent => '腾讯云',
        AsrProvider.xunfei => '讯飞',
        AsrProvider.azureMai => 'Azure MAI-Transcribe-2',
        AsrProvider.deepgram => 'Deepgram',
      };

  String get hint => switch (this) {
        AsrProvider.aliyunBailian =>
          '默认模型 qwen-audio-3.1-asr-flash；长音频可用 qwen-audio-3.1-asr-flash-filetrans。接口为百炼 DashScope。',
        AsrProvider.funasrSenseVoice =>
          '填写你自己的 FunASR / SenseVoice 服务地址。推荐兼容 OpenAI /v1/audio/transcriptions 的网关。',
        AsrProvider.whisperX =>
          'WhisperX 通常需要一台可访问的服务器，请填写其 OpenAI 兼容接口。本应用不会在手机上直接跑 WhisperX。',
        AsrProvider.openaiWhisper =>
          '模型 whisper-1，响应格式 verbose_json。需要能访问 api.openai.com。',
        AsrProvider.groqWhisper =>
          '模型 whisper-large-v3-turbo，OpenAI 兼容接口。需要能访问 Groq。',
        AsrProvider.tencent => '填写腾讯云语音识别的接口地址与密钥，详见腾讯云文档。',
        AsrProvider.xunfei => '填写讯飞语音听写或转写接口地址与密钥，详见讯飞开放平台。',
        AsrProvider.azureMai =>
          '填写 Azure 语音 / MAI-Transcribe-2 的终结点与密钥。需要能访问 Azure。',
        AsrProvider.deepgram => '填写 Deepgram 的接口地址与密钥。需要能访问 Deepgram。',
      };

  String get defaultBaseUrl => switch (this) {
        AsrProvider.aliyunBailian => 'https://dashscope.aliyuncs.com',
        AsrProvider.openaiWhisper => 'https://api.openai.com',
        AsrProvider.groqWhisper => 'https://api.groq.com/openai',
        AsrProvider.deepgram => 'https://api.deepgram.com',
        _ => '',
      };

  String get defaultModel => switch (this) {
        AsrProvider.aliyunBailian => 'qwen-audio-3.1-asr-flash',
        AsrProvider.openaiWhisper => 'whisper-1',
        AsrProvider.groqWhisper => 'whisper-large-v3-turbo',
        AsrProvider.azureMai => 'MAI-Transcribe-2',
        AsrProvider.funasrSenseVoice => 'sensevoice',
        AsrProvider.whisperX => 'whisperx',
        AsrProvider.deepgram => 'nova-2',
        AsrProvider.tencent => '',
        AsrProvider.xunfei => '',
      };
}

class VideoItem {
  const VideoItem({
    required this.id,
    required this.title,
    required this.sourceType,
    required this.uri,
    this.youtubeId,
    this.durationMs,
    this.posterPath,
    this.captionSource = CaptionSource.none,
    required this.createdAt,
    this.lastOpenedAt,
    this.sentenceCount = 0,
  });

  final String id;
  final String title;
  final VideoSourceType sourceType;
  final String uri;
  final String? youtubeId;
  final int? durationMs;
  final String? posterPath;
  final CaptionSource captionSource;
  final DateTime createdAt;
  final DateTime? lastOpenedAt;
  final int sentenceCount;

  bool get isYoutube => sourceType == VideoSourceType.youtube;
  bool get isAsset => sourceType == VideoSourceType.demo;
  bool get hasCaptions => captionSource != CaptionSource.none && sentenceCount > 0;

  VideoItem copyWith({
    String? title,
    String? uri,
    String? youtubeId,
    int? durationMs,
    String? posterPath,
    CaptionSource? captionSource,
    DateTime? lastOpenedAt,
    int? sentenceCount,
  }) {
    return VideoItem(
      id: id,
      title: title ?? this.title,
      sourceType: sourceType,
      uri: uri ?? this.uri,
      youtubeId: youtubeId ?? this.youtubeId,
      durationMs: durationMs ?? this.durationMs,
      posterPath: posterPath ?? this.posterPath,
      captionSource: captionSource ?? this.captionSource,
      createdAt: createdAt,
      lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
      sentenceCount: sentenceCount ?? this.sentenceCount,
    );
  }
}

class Sentence {
  const Sentence({
    required this.id,
    required this.videoId,
    required this.sortIndex,
    required this.startMs,
    required this.endMs,
    required this.enText,
    required this.zhText,
    this.rawEn,
  });

  final String id;
  final String videoId;
  final int sortIndex;
  final int startMs;
  final int endMs;
  final String enText;
  final String zhText;
  final String? rawEn;

  Duration get start => Duration(milliseconds: startMs);
  Duration get end => Duration(milliseconds: endMs);
  Duration get duration => Duration(milliseconds: (endMs - startMs).clamp(0, 1 << 30));

  bool contains(Duration position) {
    final ms = position.inMilliseconds;
    return ms >= startMs && ms < endMs;
  }

  Sentence copyWith({String? enText, String? zhText, int? startMs, int? endMs}) {
    return Sentence(
      id: id,
      videoId: videoId,
      sortIndex: sortIndex,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      enText: enText ?? this.enText,
      zhText: zhText ?? this.zhText,
      rawEn: rawEn,
    );
  }
}

class FavoriteItem {
  const FavoriteItem({
    required this.id,
    required this.kind,
    required this.textEn,
    this.textZh,
    this.videoId,
    this.sentenceId,
    required this.createdAt,
    this.videoTitle,
  });

  final String id;
  final FavoriteKind kind;
  final String textEn;
  final String? textZh;
  final String? videoId;
  final String? sentenceId;
  final DateTime createdAt;
  final String? videoTitle;
}

class VocabCard {
  const VocabCard({
    required this.id,
    required this.lemma,
    required this.front,
    required this.backZh,
    this.phonetic,
    this.exampleEn,
    this.exampleZh,
    required this.source,
    this.firstVideoId,
    this.sentenceId,
    required this.status,
    this.dueAt,
    this.intervalDays = 0,
    this.reps = 0,
    required this.createdAt,
  });

  final String id;
  final String lemma;
  final String front;
  final String backZh;
  final String? phonetic;
  final String? exampleEn;
  final String? exampleZh;
  final CardSource source;
  final String? firstVideoId;
  final String? sentenceId;
  final CardStatus status;
  final DateTime? dueAt;
  final double intervalDays;
  final int reps;
  final DateTime createdAt;

  bool get isKnown => status == CardStatus.known;

  VocabCard copyWith({
    String? front,
    String? backZh,
    String? phonetic,
    String? exampleEn,
    String? exampleZh,
    CardStatus? status,
    DateTime? dueAt,
    double? intervalDays,
    int? reps,
  }) {
    return VocabCard(
      id: id,
      lemma: lemma,
      front: front ?? this.front,
      backZh: backZh ?? this.backZh,
      phonetic: phonetic ?? this.phonetic,
      exampleEn: exampleEn ?? this.exampleEn,
      exampleZh: exampleZh ?? this.exampleZh,
      source: source,
      firstVideoId: firstVideoId,
      sentenceId: sentenceId,
      status: status ?? this.status,
      dueAt: dueAt ?? this.dueAt,
      intervalDays: intervalDays ?? this.intervalDays,
      reps: reps ?? this.reps,
      createdAt: createdAt,
    );
  }
}

class TimedCue {
  const TimedCue({
    required this.index,
    required this.startMs,
    required this.endMs,
    required this.text,
  });

  final int index;
  final int startMs;
  final int endMs;
  final String text;
}

class OrganizePatch {
  const OrganizePatch({required this.id, this.en, this.zh});
  final String id;
  final String? en;
  final String? zh;
}

class WordSpan {
  const WordSpan({
    required this.text,
    required this.isWord,
    required this.start,
    required this.end,
  });

  final String text;
  final bool isWord;
  final int start;
  final int end;
}

class TodayStats {
  const TodayStats({
    this.watchedSentences = 0,
    this.shadowedSentences = 0,
    this.newCards = 0,
  });
  final int watchedSentences;
  final int shadowedSentences;
  final int newCards;
}

class CetGapEntry {
  const CetGapEntry({
    required this.word,
    required this.orderIndex,
    required this.inCards,
    required this.known,
    this.appearedInVideo = false,
  });

  final String word;
  final int orderIndex;
  final bool inCards;
  final bool known;
  final bool appearedInVideo;
}

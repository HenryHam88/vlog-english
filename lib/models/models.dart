enum VideoSourceType { demo, local, youtube }

enum CaptionSource { official, srt, vtt, asr, demo, none }

enum PlayerMode { watch, shadowing }

enum FavoriteKind { sentence, word }

enum CardSource { tap, favorite, ai }

enum CardStatus { fresh, learning, known }

enum ThemePref { system, light, dark }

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

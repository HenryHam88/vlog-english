import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/models.dart';

class AppDatabase {
  AppDatabase({this._testDb});

  final Database? _testDb;
  Database? _db;

  Future<Database> get db async {
    final injected = _testDb;
    if (injected != null) return injected;
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    _db = await openDatabase(
      p.join(dir, 'vlog_english.db'),
      version: 1,
      onCreate: _onCreate,
      onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
    );
    return _db!;
  }

  /// Creates the schema on an injected database (tests / harness).
  static Future<void> createSchemaForTest(Database db) => AppDatabase()._onCreate(db, 1);

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE videos (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        source_type TEXT NOT NULL,
        uri TEXT NOT NULL,
        youtube_id TEXT,
        duration_ms INTEGER,
        poster_path TEXT,
        caption_source TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        last_opened_at INTEGER
      )
    ''');
    await db.execute('''
      CREATE TABLE sentences (
        id TEXT PRIMARY KEY,
        video_id TEXT NOT NULL,
        sort_index INTEGER NOT NULL,
        start_ms INTEGER NOT NULL,
        end_ms INTEGER NOT NULL,
        en_text TEXT NOT NULL,
        zh_text TEXT NOT NULL,
        raw_en TEXT,
        FOREIGN KEY (video_id) REFERENCES videos(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_sentences_video ON sentences(video_id, sort_index)',
    );
    await db.execute('''
      CREATE TABLE favorites (
        id TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        text_en TEXT NOT NULL,
        text_zh TEXT,
        video_id TEXT,
        sentence_id TEXT,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE cards (
        id TEXT PRIMARY KEY,
        lemma TEXT NOT NULL UNIQUE,
        front TEXT NOT NULL,
        back_zh TEXT NOT NULL,
        phonetic TEXT,
        example_en TEXT,
        example_zh TEXT,
        source TEXT NOT NULL,
        first_video_id TEXT,
        sentence_id TEXT,
        status TEXT NOT NULL,
        due_at INTEGER,
        interval_days REAL NOT NULL DEFAULT 0,
        reps INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE card_videos (
        card_id TEXT NOT NULL,
        video_id TEXT NOT NULL,
        PRIMARY KEY (card_id, video_id),
        FOREIGN KEY (card_id) REFERENCES cards(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE events (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        kind TEXT NOT NULL,
        video_id TEXT,
        created_at INTEGER NOT NULL
      )
    ''');
  }

  // ---- videos ----

  Future<void> upsertVideo(VideoItem v) async {
    final d = await db;
    await d.insert('videos', _videoMap(v), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<VideoItem>> allVideos() async {
    final d = await db;
    final rows = await d.rawQuery('''
      SELECT v.*,
        (SELECT COUNT(*) FROM sentences s WHERE s.video_id = v.id) AS sentence_count
      FROM videos v
      ORDER BY COALESCE(v.last_opened_at, v.created_at) DESC
    ''');
    return rows.map(_videoFrom).toList();
  }

  Future<VideoItem?> videoById(String id) async {
    final d = await db;
    final rows = await d.rawQuery('''
      SELECT v.*,
        (SELECT COUNT(*) FROM sentences s WHERE s.video_id = v.id) AS sentence_count
      FROM videos v WHERE v.id = ?
    ''', [id]);
    if (rows.isEmpty) return null;
    return _videoFrom(rows.first);
  }

  Future<void> deleteVideo(String id) async {
    final d = await db;
    await d.delete('sentences', where: 'video_id = ?', whereArgs: [id]);
    await d.delete('card_videos', where: 'video_id = ?', whereArgs: [id]);
    await d.delete('videos', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> replaceSentences(String videoId, List<Sentence> list) async {
    final d = await db;
    await d.transaction((txn) async {
      await txn.delete('sentences', where: 'video_id = ?', whereArgs: [videoId]);
      for (final s in list) {
        await txn.insert('sentences', _sentenceMap(s));
      }
    });
  }

  Future<List<Sentence>> sentencesFor(String videoId) async {
    final d = await db;
    final rows = await d.query(
      'sentences',
      where: 'video_id = ?',
      whereArgs: [videoId],
      orderBy: 'sort_index ASC',
    );
    return rows.map(_sentenceFrom).toList();
  }

  Future<void> updateSentenceText(String id, {String? en, String? zh}) async {
    final d = await db;
    final map = <String, Object?>{};
    if (en != null) map['en_text'] = en;
    if (zh != null) map['zh_text'] = zh;
    if (map.isEmpty) return;
    await d.update('sentences', map, where: 'id = ?', whereArgs: [id]);
  }

  // ---- favorites ----

  Future<void> upsertFavorite(FavoriteItem f) async {
    final d = await db;
    await d.insert('favorites', {
      'id': f.id,
      'kind': f.kind.name,
      'text_en': f.textEn,
      'text_zh': f.textZh,
      'video_id': f.videoId,
      'sentence_id': f.sentenceId,
      'created_at': f.createdAt.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteFavorite(String id) async {
    final d = await db;
    await d.delete('favorites', where: 'id = ?', whereArgs: [id]);
  }

  Future<FavoriteItem?> findFavorite({
    required FavoriteKind kind,
    required String textEn,
    String? sentenceId,
  }) async {
    final d = await db;
    final rows = sentenceId == null
        ? await d.query(
            'favorites',
            where: 'kind = ? AND text_en = ?',
            whereArgs: [kind.name, textEn],
            limit: 1,
          )
        : await d.query(
            'favorites',
            where: 'kind = ? AND text_en = ? AND sentence_id = ?',
            whereArgs: [kind.name, textEn, sentenceId],
            limit: 1,
          );
    if (rows.isEmpty) return null;
    return _favoriteFrom(rows.first);
  }

  Future<List<FavoriteItem>> allFavorites({FavoriteKind? kind}) async {
    final d = await db;
    final rows = await d.rawQuery('''
      SELECT f.*, v.title AS video_title
      FROM favorites f
      LEFT JOIN videos v ON v.id = f.video_id
      ${kind == null ? '' : 'WHERE f.kind = ?'}
      ORDER BY f.created_at DESC
    ''', kind == null ? const [] : [kind.name]);
    return rows.map(_favoriteFrom).toList();
  }

  // ---- cards ----

  Future<VocabCard?> cardByLemma(String lemma) async {
    final d = await db;
    final rows = await d.query('cards', where: 'lemma = ?', whereArgs: [lemma], limit: 1);
    if (rows.isEmpty) return null;
    return _cardFrom(rows.first);
  }

  Future<void> upsertCard(VocabCard c, {String? videoId}) async {
    final d = await db;
    await d.insert('cards', _cardMap(c), conflictAlgorithm: ConflictAlgorithm.replace);
    if (videoId != null) {
      await d.insert('card_videos', {
        'card_id': c.id,
        'video_id': videoId,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  Future<void> updateCard(VocabCard c) async {
    final d = await db;
    await d.update('cards', _cardMap(c), where: 'id = ?', whereArgs: [c.id]);
  }

  Future<void> deleteCard(String id) async {
    final d = await db;
    await d.delete('card_videos', where: 'card_id = ?', whereArgs: [id]);
    await d.delete('cards', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<VocabCard>> allCards() async {
    final d = await db;
    final rows = await d.query('cards', orderBy: 'created_at DESC');
    return rows.map(_cardFrom).toList();
  }

  Future<List<VocabCard>> cardsForVideo(String videoId) async {
    final d = await db;
    final rows = await d.rawQuery('''
      SELECT c.* FROM cards c
      INNER JOIN card_videos cv ON cv.card_id = c.id
      WHERE cv.video_id = ?
      ORDER BY c.created_at DESC
    ''', [videoId]);
    return rows.map(_cardFrom).toList();
  }

  Future<void> linkCardVideo(String cardId, String videoId) async {
    final d = await db;
    await d.insert('card_videos', {
      'card_id': cardId,
      'video_id': videoId,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  // ---- events / today ----

  Future<void> logEvent(String kind, {String? videoId}) async {
    final d = await db;
    await d.insert('events', {
      'kind': kind,
      'video_id': videoId,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<TodayStats> todayStats() async {
    final d = await db;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
    Future<int> count(String kind) async {
      final rows = await d.rawQuery(
        'SELECT COUNT(*) AS c FROM events WHERE kind = ? AND created_at >= ?',
        [kind, start],
      );
      return Sqflite.firstIntValue(rows) ?? 0;
    }

    return TodayStats(
      watchedSentences: await count('watch'),
      shadowedSentences: await count('shadow'),
      newCards: await count('card_add'),
    );
  }

  Map<String, Object?> _videoMap(VideoItem v) => {
        'id': v.id,
        'title': v.title,
        'source_type': v.sourceType.name,
        'uri': v.uri,
        'youtube_id': v.youtubeId,
        'duration_ms': v.durationMs,
        'poster_path': v.posterPath,
        'caption_source': v.captionSource.name,
        'created_at': v.createdAt.millisecondsSinceEpoch,
        'last_opened_at': v.lastOpenedAt?.millisecondsSinceEpoch,
      };

  VideoItem _videoFrom(Map<String, Object?> r) => VideoItem(
        id: r['id'] as String,
        title: r['title'] as String,
        sourceType: VideoSourceType.values.byName(r['source_type'] as String),
        uri: r['uri'] as String,
        youtubeId: r['youtube_id'] as String?,
        durationMs: r['duration_ms'] as int?,
        posterPath: r['poster_path'] as String?,
        captionSource: CaptionSource.values.byName(r['caption_source'] as String),
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
        lastOpenedAt: r['last_opened_at'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(r['last_opened_at'] as int),
        sentenceCount: (r['sentence_count'] as int?) ?? 0,
      );

  Map<String, Object?> _sentenceMap(Sentence s) => {
        'id': s.id,
        'video_id': s.videoId,
        'sort_index': s.sortIndex,
        'start_ms': s.startMs,
        'end_ms': s.endMs,
        'en_text': s.enText,
        'zh_text': s.zhText,
        'raw_en': s.rawEn,
      };

  Sentence _sentenceFrom(Map<String, Object?> r) => Sentence(
        id: r['id'] as String,
        videoId: r['video_id'] as String,
        sortIndex: r['sort_index'] as int,
        startMs: r['start_ms'] as int,
        endMs: r['end_ms'] as int,
        enText: r['en_text'] as String,
        zhText: r['zh_text'] as String,
        rawEn: r['raw_en'] as String?,
      );

  FavoriteItem _favoriteFrom(Map<String, Object?> r) => FavoriteItem(
        id: r['id'] as String,
        kind: FavoriteKind.values.byName(r['kind'] as String),
        textEn: r['text_en'] as String,
        textZh: r['text_zh'] as String?,
        videoId: r['video_id'] as String?,
        sentenceId: r['sentence_id'] as String?,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
        videoTitle: r['video_title'] as String?,
      );

  Map<String, Object?> _cardMap(VocabCard c) => {
        'id': c.id,
        'lemma': c.lemma,
        'front': c.front,
        'back_zh': c.backZh,
        'phonetic': c.phonetic,
        'example_en': c.exampleEn,
        'example_zh': c.exampleZh,
        'source': c.source.name,
        'first_video_id': c.firstVideoId,
        'sentence_id': c.sentenceId,
        'status': c.status.name,
        'due_at': c.dueAt?.millisecondsSinceEpoch,
        'interval_days': c.intervalDays,
        'reps': c.reps,
        'created_at': c.createdAt.millisecondsSinceEpoch,
      };

  VocabCard _cardFrom(Map<String, Object?> r) => VocabCard(
        id: r['id'] as String,
        lemma: r['lemma'] as String,
        front: r['front'] as String,
        backZh: r['back_zh'] as String,
        phonetic: r['phonetic'] as String?,
        exampleEn: r['example_en'] as String?,
        exampleZh: r['example_zh'] as String?,
        source: CardSource.values.byName(r['source'] as String),
        firstVideoId: r['first_video_id'] as String?,
        sentenceId: r['sentence_id'] as String?,
        status: CardStatus.values.byName(r['status'] as String),
        dueAt: r['due_at'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(r['due_at'] as int),
        intervalDays: (r['interval_days'] as num).toDouble(),
        reps: r['reps'] as int,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
      );
}

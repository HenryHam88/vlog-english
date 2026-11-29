import 'package:flutter/services.dart';

import '../models/models.dart';
import 'subtitle_parser.dart';

class CetLists {
  const CetLists({required this.cet4, required this.cet6Extra});

  /// Official-style alphabetical CET-4 lemmas.
  final List<String> cet4;

  /// Additional CET-6 lemmas (not already in CET-4), alphabetical.
  final List<String> cet6Extra;

  /// Full CET-6 list (CET-4 ∪ extra) in A–Z order.
  List<String> get cet6All {
    final all = [...cet4, ...cet6Extra]..sort();
    return all;
  }

  Set<String> get cet4Set => cet4.toSet();
  Set<String> get cet6ExtraSet => cet6Extra.toSet();
  Set<String> get cet6AllSet => {...cet4, ...cet6Extra};
}

class CetService {
  CetLists? _cached;

  Future<CetLists> load() async {
    if (_cached != null) return _cached!;
    final c4 = await _loadAsset('assets/cet/cet4.txt');
    final c6 = await _loadAsset('assets/cet/cet6.txt');
    _cached = CetLists(cet4: c4, cet6Extra: c6);
    return _cached!;
  }

  Future<List<String>> _loadAsset(String path) async {
    final raw = await rootBundle.loadString(path);
    return raw
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim().toLowerCase())
        .where((l) => l.isNotEmpty && !l.startsWith('#'))
        .toList();
  }

  /// Compare [orderedList] against the user's cards.
  /// When [videoLemmas] is set, only entries that appear in the video are kept
  /// (still in official list order).
  static List<CetGapEntry> compare({
    required List<String> orderedList,
    required Iterable<VocabCard> cards,
    Set<String>? videoLemmas,
  }) {
    final byLemma = <String, VocabCard>{};
    for (final c in cards) {
      byLemma[c.lemma] = c;
    }
    final out = <CetGapEntry>[];
    for (var i = 0; i < orderedList.length; i++) {
      final w = orderedList[i];
      final appeared = videoLemmas == null ? false : videoLemmas.contains(w);
      if (videoLemmas != null && !appeared) continue;
      final card = byLemma[w];
      out.add(
        CetGapEntry(
          word: w,
          orderIndex: i,
          inCards: card != null,
          known: card?.isKnown ?? false,
          appearedInVideo: appeared,
        ),
      );
    }
    return out;
  }

  static Set<String> lemmasInSentences(Iterable<Sentence> sentences) {
    final out = <String>{};
    for (final s in sentences) {
      for (final span in WordTokenizer.tokenize(s.enText)) {
        if (!span.isWord) continue;
        final lemma = WordTokenizer.normalizeLemma(span.text);
        if (lemma.length >= 2) out.add(lemma);
      }
    }
    return out;
  }
}

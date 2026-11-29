import 'package:flutter_test/flutter_test.dart';
import 'package:vlog_english/models/models.dart';
import 'package:vlog_english/services/cet_service.dart';
import 'package:vlog_english/services/subtitle_parser.dart';

VocabCard card(String lemma, {bool known = false}) => VocabCard(
      id: lemma,
      lemma: lemma,
      front: lemma,
      backZh: 'x',
      source: CardSource.tap,
      status: known ? CardStatus.known : CardStatus.fresh,
      createdAt: DateTime(2026, 1, 1),
    );

void main() {
  test('lists unlearned words in official (given) order', () {
    const official = ['abandon', 'ability', 'dock', 'harbor', 'window'];
    final entries = CetService.compare(
      orderedList: official,
      cards: [card('ability', known: true), card('dock')],
    );
    expect(entries.map((e) => e.word).toList(), official);
    expect(entries.first.inCards, isFalse);
    expect(entries[1].known, isTrue);
    expect(entries[2].inCards, isTrue);
    expect(entries[2].known, isFalse);
    final missing = entries.where((e) => !e.inCards).map((e) => e.word).toList();
    expect(missing, ['abandon', 'harbor', 'window']);
  });

  test('can restrict to lemmas that appeared in the current video', () {
    const official = ['abandon', 'dock', 'harbor', 'zebra'];
    final entries = CetService.compare(
      orderedList: official,
      cards: [card('harbor', known: true)],
      videoLemmas: {'dock', 'harbor'},
    );
    expect(entries.map((e) => e.word).toList(), ['dock', 'harbor']);
    expect(entries[0].appearedInVideo, isTrue);
    expect(entries[1].known, isTrue);
  });

  test('extracts lemmas from sentences in a stable way', () {
    const sentences = [
      Sentence(
        id: '1',
        videoId: 'v',
        sortIndex: 1,
        startMs: 0,
        endMs: 1000,
        enText: 'The windows face the water, and the boats return to the dock.',
        zhText: '',
      ),
    ];
    final lemmas = CetService.lemmasInSentences(sentences);
    expect(lemmas, containsAll(['window', 'water', 'boat', 'dock']));
    expect(WordTokenizer.normalizeLemma('windows'), 'window');
  });
}

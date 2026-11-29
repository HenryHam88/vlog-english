import 'package:flutter_test/flutter_test.dart';
import 'package:vlog_english/services/subtitle_parser.dart';

void main() {
  group('SRT', () {
    test('parses commas, multi-line cues and skips inverted times', () {
      const raw = '''
1
00:00:00,800 --> 00:00:07,110
Good morning.
I arrived at the cafe.

2
00:00:07,660 --> 00:00:13,040
The windows face the water.

3
00:00:20,000 --> 00:00:10,000
This one is inverted and must be dropped.
''';
      final cues = SubtitleParser.parseSrt(raw);
      expect(cues, hasLength(2));
      expect(cues[0].startMs, 800);
      expect(cues[0].endMs, 7110);
      expect(cues[0].text, 'Good morning.\nI arrived at the cafe.');
      expect(cues[1].startMs, 7660);
      expect(cues[1].text, contains('windows'));
    });

    test('accepts dot milliseconds and optional hours', () {
      const raw = '''
1
00:00:01.500 --> 00:00:02.000
Hello
''';
      final cues = SubtitleParser.parseSrt(raw);
      expect(cues.single.startMs, 1500);
      expect(cues.single.endMs, 2000);
    });
  });

  group('VTT', () {
    test('skips WEBVTT header and cue settings', () {
      const raw = '''
WEBVTT

STYLE
::cue { color: white }

00:00:00.800 --> 00:00:03.000 align:start position:0%
Harbor means a sheltered place.

NOTE this is a comment

00:03.000 --> 00:05.200
Dock is the platform.
''';
      final cues = SubtitleParser.parseVtt(raw);
      expect(cues, hasLength(2));
      expect(cues[0].startMs, 800);
      expect(cues[0].text, 'Harbor means a sheltered place.');
      expect(cues[1].startMs, 3000);
    });
  });

  group('YouTube timedtext XML', () {
    test('reads start and dur in seconds', () {
      const raw = '''
<?xml version="1.0"?>
<transcript>
  <text start="0.8" dur="6.31">Good morning.</text>
  <text start="7.66" dur="5.38">The windows face the water.</text>
</transcript>
''';
      final cues = SubtitleParser.parse(raw);
      expect(cues, hasLength(2));
      expect(cues[0].startMs, 800);
      expect(cues[0].endMs, 7110);
      expect(cues[1].text, 'The windows face the water.');
    });
  });

  group('WordTokenizer', () {
    test('keeps contractions and hyphenated words', () {
      final spans = WordTokenizer.tokenize("I don't like well-known docks.");
      final words = spans.where((s) => s.isWord).map((s) => s.text).toList();
      expect(words, ['I', "don't", 'like', 'well-known', 'docks']);
    });

    test('normalizes simple inflections', () {
      expect(WordTokenizer.normalizeLemma('Boats'), 'boat');
      expect(WordTokenizer.normalizeLemma("cafe's"), 'cafe');
      expect(WordTokenizer.normalizeLemma('windows'), 'window');
      expect(WordTokenizer.normalizeLemma('told'), 'tell');
    });
  });
}

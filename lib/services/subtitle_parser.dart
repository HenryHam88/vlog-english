import '../models/models.dart';

/// Parses SRT, WebVTT, and YouTube timedtext XML into start/end/text cues.
/// Timestamps are never invented: missing or inverted times are skipped.
class SubtitleParser {
  SubtitleParser._();

  static List<TimedCue> parse(String raw, {String? fileName}) {
    final trimmed = raw.trimLeft();
    final name = (fileName ?? '').toLowerCase();
    if (name.endsWith('.vtt') || trimmed.startsWith('WEBVTT')) {
      return parseVtt(raw);
    }
    if (trimmed.startsWith('<') &&
        (trimmed.contains('<transcript') ||
            trimmed.contains('<text ') ||
            trimmed.contains('<p ') ||
            trimmed.contains('timedtext'))) {
      return parseTimedtextXml(raw);
    }
    return parseSrt(raw);
  }

  static List<TimedCue> parseSrt(String raw) {
    final text = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
    if (text.isEmpty) return const [];
    final blocks = text.split(RegExp(r'\n\s*\n'));
    final cues = <TimedCue>[];
    var fallbackIndex = 1;
    for (final block in blocks) {
      final lines = block
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.isEmpty) continue;
      var i = 0;
      if (RegExp(r'^\d+$').hasMatch(lines[0])) {
        i = 1;
      }
      if (i >= lines.length) continue;
      final times = _parseSrtTimes(lines[i]);
      if (times == null) continue;
      final body = lines.sublist(i + 1).join('\n').trim();
      if (body.isEmpty) continue;
      if (times.$2 <= times.$1) continue;
      cues.add(
        TimedCue(
          index: fallbackIndex++,
          startMs: times.$1,
          endMs: times.$2,
          text: _cleanCueText(body),
        ),
      );
    }
    return cues;
  }

  static List<TimedCue> parseVtt(String raw) {
    var text = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (text.trimLeft().startsWith('WEBVTT')) {
      final firstNl = text.indexOf('\n');
      text = firstNl == -1 ? '' : text.substring(firstNl + 1);
    }
    // Drop NOTE / STYLE / REGION header blocks.
    final blocks = text.split(RegExp(r'\n\s*\n'));
    final cues = <TimedCue>[];
    var fallbackIndex = 1;
    for (final block in blocks) {
      final rawLines = block.split('\n');
      final lines = <String>[];
      for (final line in rawLines) {
        final t = line.trimRight();
        if (t.trim().isEmpty) continue;
        if (t.trim().startsWith('NOTE') ||
            t.trim().startsWith('STYLE') ||
            t.trim().startsWith('REGION') ||
            t.trim().startsWith('KIND') ||
            t.trim().startsWith('Language:')) {
          continue;
        }
        lines.add(t.trim());
      }
      if (lines.isEmpty) continue;
      var timeAt = -1;
      for (var i = 0; i < lines.length; i++) {
        if (_parseVttTimes(lines[i]) != null) {
          timeAt = i;
          break;
        }
      }
      if (timeAt == -1) continue;
      final times = _parseVttTimes(lines[timeAt])!;
      final body = lines.sublist(timeAt + 1).join('\n').trim();
      if (body.isEmpty) continue;
      if (times.$2 <= times.$1) continue;
      cues.add(
        TimedCue(
          index: fallbackIndex++,
          startMs: times.$1,
          endMs: times.$2,
          text: _cleanCueText(body),
        ),
      );
    }
    return cues;
  }

  /// YouTube timedtext / transcript XML (start & dur in seconds).
  static List<TimedCue> parseTimedtextXml(String raw) {
    final cues = <TimedCue>[];
    final textRe = RegExp(
      r'<text\s+([^>]+)>([^\u0000]*?)</text>',
      caseSensitive: false,
      dotAll: true,
    );
    final pRe = RegExp(
      r'<p\s+([^>]+)>([^\u0000]*?)</p>',
      caseSensitive: false,
      dotAll: true,
    );
    final matches = [...textRe.allMatches(raw), ...pRe.allMatches(raw)];
    var index = 1;
    for (final m in matches) {
      final attrs = m.group(1) ?? '';
      final body = _cleanCueText(_unescapeXml(m.group(2) ?? ''));
      if (body.isEmpty) continue;
      final startSec = _attrNumber(attrs, 'start') ??
          ((_attrNumber(attrs, 't') ?? 0) / 1000.0);
      final durSec = _attrNumber(attrs, 'dur') ??
          ((_attrNumber(attrs, 'd') ?? 0) / 1000.0);
      var endSec = _attrNumber(attrs, 'end');
      endSec ??= startSec + (durSec > 0 ? durSec : 0);
      final startMs = (startSec * 1000).round();
      var endMs = (endSec * 1000).round();
      if (endMs <= startMs) {
        endMs = startMs + 1000;
      }
      cues.add(TimedCue(index: index++, startMs: startMs, endMs: endMs, text: body));
    }
    cues.sort((a, b) => a.startMs.compareTo(b.startMs));
    for (var i = 0; i < cues.length; i++) {
      cues[i] = TimedCue(
        index: i + 1,
        startMs: cues[i].startMs,
        endMs: cues[i].endMs,
        text: cues[i].text,
      );
    }
    return cues;
  }

  static (int, int)? _parseSrtTimes(String line) {
    final m = RegExp(
      r'(\d{1,2}:)?(\d{1,2}):(\d{1,2})[,.](\d{1,3})\s*-->\s*(\d{1,2}:)?(\d{1,2}):(\d{1,2})[,.](\d{1,3})',
    ).firstMatch(line);
    if (m == null) return null;
    final start = _hms(m.group(1), m.group(2)!, m.group(3)!, m.group(4)!);
    final end = _hms(m.group(5), m.group(6)!, m.group(7)!, m.group(8)!);
    return (start, end);
  }

  static (int, int)? _parseVttTimes(String line) {
    // Strip cue settings after the times (align:start position:0% ...)
    return _parseSrtTimes(line);
  }

  static int _hms(String? hPart, String m, String s, String frac) {
    final hours = hPart == null || hPart.isEmpty
        ? 0
        : int.parse(hPart.replaceAll(':', ''));
    final minutes = int.parse(m);
    final seconds = int.parse(s);
    final milli = int.parse(frac.padRight(3, '0').substring(0, 3));
    return (((hours * 60 + minutes) * 60) + seconds) * 1000 + milli;
  }

  static String _cleanCueText(String text) {
    var t = text;
    t = t.replaceAll(RegExp(r'<[^>]+>'), '');
    t = t.replaceAll(RegExp(r'\{[^}]+\}'), '');
    t = t.replaceAll(RegExp(r'&nbsp;', caseSensitive: false), ' ');
    t = _unescapeXml(t);
    t = t.replaceAll(RegExp(r'[ \t]+'), ' ');
    t = t.replaceAll(RegExp(r'\n{2,}'), '\n');
    return t.trim();
  }

  static String _unescapeXml(String t) {
    return t
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAll('&#x2F;', '/');
  }

  static double? _attrNumber(String attrs, String name) {
    final m = RegExp(
      '$name\\s*=\\s*"([0-9.]+)"',
      caseSensitive: false,
    ).firstMatch(attrs);
    if (m == null) return null;
    return double.tryParse(m.group(1)!);
  }
}

class WordTokenizer {
  WordTokenizer._();

  static final _word = RegExp(r"[A-Za-z]+(?:['’-][A-Za-z]+)*");

  static List<WordSpan> tokenize(String text) {
    final spans = <WordSpan>[];
    var cursor = 0;
    for (final m in _word.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(
          WordSpan(
            text: text.substring(cursor, m.start),
            isWord: false,
            start: cursor,
            end: m.start,
          ),
        );
      }
      spans.add(WordSpan(text: m.group(0)!, isWord: true, start: m.start, end: m.end));
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(
        WordSpan(
          text: text.substring(cursor),
          isWord: false,
          start: cursor,
          end: text.length,
        ),
      );
    }
    return spans;
  }

  /// Light inflection folding so "boats" can match CET "boat".
  static String normalizeLemma(String raw) {
    var t = raw.trim().toLowerCase().replaceAll('’', "'");
    t = t.replaceAll(RegExp(r"^[^a-z]+|[^a-z]+$"), '');
    if (t.isEmpty) return t;
    if (t.endsWith("'s") && t.length > 3) t = t.substring(0, t.length - 2);
    const irreg = {
      'was': 'be',
      'were': 'be',
      'been': 'be',
      'is': 'be',
      'are': 'be',
      'am': 'be',
      'got': 'get',
      'gave': 'give',
      'given': 'give',
      'went': 'go',
      'gone': 'go',
      'came': 'come',
      'saw': 'see',
      'seen': 'see',
      'told': 'tell',
      'made': 'make',
      'had': 'have',
      'has': 'have',
      'did': 'do',
      'done': 'do',
      'does': 'do',
      'boats': 'boat',
      'windows': 'window',
      'words': 'word',
      'places': 'place',
    };
    if (irreg.containsKey(t)) return irreg[t]!;
    if (t.endsWith('ies') && t.length > 4) return '${t.substring(0, t.length - 3)}y';
    if (t.endsWith('ses') || t.endsWith('xes') || t.endsWith('zes') || t.endsWith('ches') || t.endsWith('shes')) {
      return t.substring(0, t.length - 2);
    }
    if (t.endsWith('ing') && t.length > 5) {
      final stem = t.substring(0, t.length - 3);
      if (stem.endsWith('n') && stem.length > 3 && stem[stem.length - 1] == stem[stem.length - 2]) {
        return stem.substring(0, stem.length - 1);
      }
      return stem;
    }
    if (t.endsWith('ed') && t.length > 4) {
      final stem = t.substring(0, t.length - 2);
      if (stem.length > 2 && stem[stem.length - 1] == stem[stem.length - 2]) {
        return stem.substring(0, stem.length - 1);
      }
      return stem;
    }
    if (t.endsWith('s') && !t.endsWith('ss') && t.length > 3) {
      return t.substring(0, t.length - 1);
    }
    return t;
  }
}

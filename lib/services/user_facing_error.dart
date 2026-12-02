import 'package:flutter/services.dart';

import '../models/models.dart';
import 'asr/asr.dart';
import 'llm_client.dart';
import 'models_config/api_error.dart';
import 'youtube_service.dart';

/// An error that already carries a Chinese, user-ready message.
class CaptionPipelineException implements Exception {
  CaptionPipelineException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Turns thrown objects into a short Chinese message with no Dart prefixes
/// such as `Bad state:` or `Exception:`.
String userFacingError(
  Object error, {
  String fallback = '出了点问题，请稍后重试。',
}) {
  if (error is CaptionPipelineException) return _clean(error.message, fallback);
  if (error is YoutubeImportException) return _clean(error.message, fallback);
  if (error is AsrException) return _clean(error.message, fallback);
  if (error is LlmException) return _clean(error.message, fallback);
  if (error is ModelApiException) return _clean(error.message, fallback);
  if (error is StateError) return _clean(error.message, fallback);
  if (error is ArgumentError) {
    return _clean(error.message?.toString() ?? error.toString(), fallback);
  }
  if (error is PlatformException) {
    final msg = (error.message ?? error.details ?? error.code).toString();
    return _clean(msg, fallback);
  }
  return _clean(error.toString(), fallback);
}

String _clean(String raw, String fallback) {
  var s = raw.trim();
  if (s.isEmpty) return fallback;
  s = s.replaceAll(RegExp(r'Bad state:\s*'), '');
  s = s.replaceFirst(
    RegExp(
      r'^(StateError|ArgumentError|UnsupportedError|Exception|Error|Invalid argument(?:\s*\([^)]*\))?):\s*',
    ),
    '',
  );
  s = s.replaceFirst(RegExp(r'^[A-Za-z_][\w.]*Exception:\s*'), '');
  s = s.trim();
  if (s.isEmpty || RegExp(r'^bad state', caseSensitive: false).hasMatch(s)) {
    return fallback;
  }
  return s;
}

/// How to obtain timed captions after a YouTube (or similar) metadata fetch.
enum CaptionImportPlan { official, asr, configureAsr }

/// Pure decision used by the import pipeline and covered by unit tests.
class CaptionImportDecision {
  const CaptionImportDecision({required this.plan, this.cues = const []});

  final CaptionImportPlan plan;
  final List<TimedCue> cues;

  static CaptionImportDecision decide({
    required List<TimedCue> officialCues,
    required bool hasAsr,
  }) {
    if (officialCues.isNotEmpty) {
      return CaptionImportDecision(
        plan: CaptionImportPlan.official,
        cues: officialCues,
      );
    }
    if (hasAsr) {
      return const CaptionImportDecision(plan: CaptionImportPlan.asr);
    }
    return const CaptionImportDecision(plan: CaptionImportPlan.configureAsr);
  }
}

/// Shifts a transcribe-chunk's timestamps and reindexes. Text is unchanged.
List<TimedCue> offsetCues(
  List<TimedCue> cues, {
  required int offsetMs,
  required int startIndex,
}) {
  return [
    for (var i = 0; i < cues.length; i++)
      TimedCue(
        index: startIndex + i,
        startMs: cues[i].startMs + offsetMs,
        endMs: cues[i].endMs + offsetMs,
        text: cues[i].text,
      ),
  ];
}

class PipelineStatus {
  const PipelineStatus({
    required this.message,
    this.fraction,
    this.running = true,
    this.error = false,
  });

  final String message;
  final double? fraction;
  final bool running;
  final bool error;
}

/// How to cut an audio file for ASR. Pure, unit-tested.
class TranscribePlan {
  const TranscribePlan({required this.single, required this.windowMs});
  final bool single;
  final int windowMs;

  static const defaultWindowMs = 150 * 1000;

  static TranscribePlan decide({
    required int durationMs,
    required int fileBytes,
    required int maxUploadBytes,
  }) {
    if (durationMs <= 0) {
      return const TranscribePlan(single: true, windowMs: defaultWindowMs);
    }
    var window = defaultWindowMs;
    if (fileBytes > maxUploadBytes) {
      // Keep each slice at ~80 % of the upload limit.
      final ms = (durationMs * (maxUploadBytes * 0.8) / fileBytes).floor();
      if (ms < window) window = ms < 20000 ? 20000 : ms;
    }
    final single = durationMs <= window && fileBytes <= maxUploadBytes;
    return TranscribePlan(single: single, windowMs: window);
  }
}

/// Turns plain transcript text for the window [startMs, endMs] into timed
/// sentences, spreading time by character length. Used only for providers
/// that return no timestamps; windows are short (≈20 s) so the estimate stays
/// close to speech.
/// Splits transcript text into sentence-sized pieces (run-ons are broken at
/// commas, else every ~16 words).
List<String> splitSentences(String text) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.isEmpty) return const [];
  final parts = <String>[];
  for (final raw in clean.split(RegExp(r'(?<=[.!?。！？])\s+'))) {
    final sentence = raw.trim();
    if (sentence.isEmpty) continue;
    final words = sentence.split(' ');
    if (words.length <= 22) {
      parts.add(sentence);
      continue;
    }
    // Break very long run-ons at commas, else every ~16 words.
    var buf = <String>[];
    for (final w in words) {
      buf.add(w);
      if ((buf.length >= 10 && w.endsWith(',')) || buf.length >= 16) {
        parts.add(buf.join(' '));
        buf = [];
      }
    }
    if (buf.isNotEmpty) parts.add(buf.join(' '));
  }
  return parts;
}

List<TimedCue> spreadUntimedText(String text, {required int startMs, required int endMs}) {
  final parts = splitSentences(text);
  if (parts.isEmpty || endMs <= startMs) return const [];
  final totalChars = parts.fold<int>(0, (a, b) => a + b.length);
  final span = endMs - startMs;
  final out = <TimedCue>[];
  var cursor = startMs.toDouble();
  for (var i = 0; i < parts.length; i++) {
    final len = span * parts[i].length / totalChars;
    final s = cursor.round();
    final e = i == parts.length - 1 ? endMs : (cursor + len).round();
    out.add(TimedCue(index: i + 1, startMs: s, endMs: e <= s ? s + 300 : e, text: parts[i]));
    cursor += len;
  }
  return out;
}

/// Whisper-style segments can run 10–30 s and hold several sentences, which is
/// too long for shadowing. Splits such cues at sentence ends, spreading the
/// cue's own time span by length. Short cues are kept as they are.
List<TimedCue> splitLongCues(List<TimedCue> cues, {int maxMs = 8000}) {
  final out = <TimedCue>[];
  for (final c in cues) {
    final multi = RegExp(r'[.!?。！？]\s+\S').hasMatch(c.text);
    if (c.endMs - c.startMs > maxMs && (multi || c.text.split(' ').length > 22)) {
      out.addAll(spreadUntimedText(c.text, startMs: c.startMs, endMs: c.endMs));
    } else {
      out.add(c);
    }
  }
  return [
    for (var i = 0; i < out.length; i++)
      TimedCue(index: i + 1, startMs: out[i].startMs, endMs: out[i].endMs, text: out[i].text),
  ];
}

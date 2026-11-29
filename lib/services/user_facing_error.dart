import 'package:flutter/services.dart';

import '../models/models.dart';
import 'asr/asr.dart';
import 'deepseek_client.dart';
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
  if (error is DeepseekException) return _clean(error.message, fallback);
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

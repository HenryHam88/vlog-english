import 'dart:io';
import 'dart:math' as math;

import '../../models/models.dart';
import '../asr/asr.dart';
import '../user_facing_error.dart';
import 'pcm.dart';

/// One planned upload window, absolute milliseconds.
class AsrWindow {
  const AsrWindow(this.startMs, this.endMs);
  final int startMs;
  final int endMs;
  int get lengthMs => endMs - startMs;
}

/// Plans big windows (default ≈150 s) whose edges fall inside pauses, so
/// no word is cut and a 9-minute video needs about 4 calls instead of ~27.
List<AsrWindow> planWindows(
  Pcm16 pcm, {
  int targetMs = 150 * 1000,
  int searchMs = 15 * 1000,
  int minTailMs = 20 * 1000,
}) {
  final total = pcm.durationMs;
  if (total <= targetMs + searchMs) return [AsrWindow(0, total)];
  final out = <AsrWindow>[];
  var start = 0;
  while (total - start > targetMs + searchMs) {
    final lo = start + targetMs - searchMs;
    final hi = start + targetMs + searchMs;
    final prof = EnergyProfile.analyze(pcm, lo, hi);
    final pauses = prof.pauses(minMs: 150);
    int cut;
    if (pauses.isEmpty) {
      cut = start + targetMs;
    } else {
      // Longest pause, ties broken toward the target.
      pauses.sort((a, b) {
        final c = b.lengthMs.compareTo(a.lengthMs);
        if (c != 0) return c;
        return (a.centerMs - (start + targetMs)).abs().compareTo((b.centerMs - (start + targetMs)).abs());
      });
      cut = pauses.first.centerMs;
    }
    out.add(AsrWindow(start, cut));
    start = cut;
  }
  if (total - start < minTailMs && out.isNotEmpty) {
    out[out.length - 1] = AsrWindow(out.last.startMs, total);
  } else {
    out.add(AsrWindow(start, total));
  }
  return out;
}

/// Places the sentences of [text] inside [window] using the speech energy of
/// the decoded audio. Cumulative characters are mapped onto cumulative speech
/// time (pauses do not consume characters), then each boundary snaps to the
/// nearest real pause within [snapMs]. Without energy data it degrades to
/// plain proportional spreading.
List<TimedCue> alignSentencesByEnergy(
  String text,
  Pcm16 pcm,
  AsrWindow window, {
  int snapMs = 2500,
}) {
  final parts = splitSentences(text);
  if (parts.isEmpty || window.lengthMs <= 0) return const [];
  final prof = EnergyProfile.analyze(pcm, window.startMs, window.endMs);
  final first = prof.firstActiveMs;
  final last = prof.lastActiveMs;
  if (!prof.hasSpeech || first == null || last == null || last - first < 300) {
    return spreadUntimedText(text, startMs: window.startMs, endMs: window.endMs);
  }
  final speechStart = math.max(window.startMs, first - 80);
  final speechEnd = math.min(window.endMs, last + 120);
  final totalChars = parts.fold<int>(0, (a, b) => a + b.length);
  final totalSpeech = prof.speechMs;
  final pauses = prof.pauses(minMs: 220).where((p) => p.startMs > speechStart && p.endMs < speechEnd).toList();

  // Boundary k sits between sentence k and k+1.
  final ends = <int>[]; // sentence end times
  final starts = <int>[speechStart]; // sentence start times
  var cum = 0;
  var lastUsed = -1;
  var prevBoundary = speechStart;
  for (var k = 0; k < parts.length - 1; k++) {
    cum += parts[k].length;
    final target = prof.timeAtSpeech((totalSpeech * cum / totalChars).round());
    var best = -1;
    var bestScore = double.infinity;
    for (var i = lastUsed + 1; i < pauses.length; i++) {
      final d = (pauses[i].centerMs - target).abs();
      if (pauses[i].centerMs > target + snapMs) break;
      if (d > snapMs) continue;
      final score = d - pauses[i].lengthMs * 0.5;
      if (score < bestScore) {
        bestScore = score;
        best = i;
      }
    }
    int endMs, nextStart;
    if (best >= 0) {
      lastUsed = best;
      final p = pauses[best];
      final pad = math.min(120, p.lengthMs ~/ 3);
      endMs = p.startMs + pad;
      nextStart = p.endMs - pad;
    } else {
      endMs = nextStart = target;
    }
    if (endMs <= prevBoundary + 200) {
      endMs = prevBoundary + 200;
      if (nextStart < endMs) nextStart = endMs;
    }
    ends.add(endMs);
    starts.add(nextStart);
    prevBoundary = nextStart;
  }
  ends.add(speechEnd);
  return [
    for (var i = 0; i < parts.length; i++)
      TimedCue(
        index: i + 1,
        startMs: starts[i],
        endMs: math.max(ends[i], starts[i] + 300),
        text: parts[i],
      ),
  ];
}

/// What happened in one window; shown to the user as a diagnostics line.
class WindowDiag {
  WindowDiag({
    required this.index,
    required this.total,
    required this.bytes,
    required this.durationMs,
    required this.chars,
    this.skippedSilent = false,
  });
  final int index;
  final int total;
  final int bytes;
  final int durationMs;
  final int chars;
  final bool skippedSilent;

  String get line {
    final mb = bytes >= (1 << 20)
        ? '${(bytes / (1 << 20)).toStringAsFixed(1)} MB'
        : '${(bytes / 1024).round()} KB';
    if (skippedSilent) return '第 $index/$total 段：${(durationMs / 1000).round()} 秒，几乎是静音，已跳过（未调用）';
    return '第 $index/$total 段：$mb · ${(durationMs / 1000).round()} 秒 · 返回 $chars 字';
  }
}

/// Runs ASR over big pause-aligned windows of decoded audio.
class WindowedTranscriber {
  WindowedTranscriber({
    required this.pcm,
    required this.transcribe,
    required this.tempDir,
    required this.stem,
    this.targetWindowMs = 150 * 1000,
    this.maxConsecutiveEmpty = 2,
  });

  final Pcm16 pcm;

  /// Uploads one WAV file and returns the provider answer.
  final Future<AsrResult> Function(String wavPath) transcribe;
  final String tempDir;
  final String stem;
  final int targetWindowMs;
  final int maxConsecutiveEmpty;

  /// Number of uploads made (billed calls) so far.
  int calls = 0;
  final List<WindowDiag> diagnostics = [];

  Future<List<TimedCue>> run({
    void Function(String message, double fraction)? onProgress,
    Future<void> Function(List<TimedCue> cuesSoFar)? onPartial,
  }) async {
    if (pcm.isEmpty || pcm.durationMs < 500) {
      throw CaptionPipelineException('解码音轨：解出的音频几乎是空的（${pcm.durationMs} 毫秒），没有上传识别。请换一个视频或导入 SRT。');
    }
    final windows = planWindows(pcm, targetMs: targetWindowMs);
    final all = <TimedCue>[];
    var empties = 0;
    for (var w = 0; w < windows.length; w++) {
      final win = windows[w];
      final idx = w + 1;
      onProgress?.call(
        '正在转写音轨（第 $idx/${windows.length} 段）…${diagnostics.isEmpty ? '' : '\n${diagnostics.last.line}'}',
        w / windows.length,
      );
      final prof = EnergyProfile.analyze(pcm, win.startMs, win.endMs);
      if (!prof.hasSpeech) {
        diagnostics.add(WindowDiag(
          index: idx,
          total: windows.length,
          bytes: 0,
          durationMs: win.lengthMs,
          chars: 0,
          skippedSilent: true,
        ));
        continue;
      }
      final path = '$tempDir/${stem}_win$w.wav';
      final bytes = await pcm.writeWindow(path, win.startMs, win.endMs);
      AsrResult r;
      try {
        calls++;
        r = await transcribe(path);
      } finally {
        try {
          await File(path).delete();
        } catch (_) {}
      }
      final text = r.text.trim().isNotEmpty
          ? r.text.trim()
          : r.cues.map((c) => c.text).join(' ').trim();
      diagnostics.add(WindowDiag(
        index: idx,
        total: windows.length,
        bytes: bytes,
        durationMs: win.lengthMs,
        chars: text.length,
      ));
      if (text.isEmpty) {
        empties++;
        if (empties >= maxConsecutiveEmpty) {
          throw CaptionPipelineException(
            '识别步骤失败：连续 $empties 段音频（有声音）都返回了空文本，已停止，避免继续扣费。\n'
            '${diagnostics.last.line}\n'
            '请检查「语音识别」所选模型是否真的支持该音频，或改用本地 SRT / VTT。',
          );
        }
        continue;
      }
      empties = 0;
      final List<TimedCue> local;
      if (r.timed && r.cues.isNotEmpty) {
        local = offsetCues(splitLongCues(r.cues), offsetMs: win.startMs, startIndex: 1);
      } else {
        local = alignSentencesByEnergy(text, pcm, win);
      }
      all.addAll(offsetCues(local, offsetMs: 0, startIndex: all.length + 1));
      if (onPartial != null) await onPartial(all);
    }
    if (all.isEmpty) {
      throw CaptionPipelineException(
        '识别步骤没有得到任何句子（${diagnostics.map((d) => d.line).join('；')}）。请改用本地 SRT / VTT。',
      );
    }
    return all;
  }
}

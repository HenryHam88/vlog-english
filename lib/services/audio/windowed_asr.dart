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
  int snapMs = 4500,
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
  final weights = [for (final x in parts) _speechWeight(x)];
  final totalChars = weights.fold<int>(0, (a, b) => a + b);
  final totalSpeech = prof.speechMs;
  final pauses = prof.pauses(minMs: 220).where((p) => p.startMs > speechStart && p.endMs < speechEnd).toList();

  // Boundary k sits between sentence k and k+1. Its expected time comes from
  // the character share mapped onto cumulative speech time.
  final nb = parts.length - 1;
  final cums = <int>[];
  var cum = 0;
  for (var k = 0; k < nb; k++) {
    cum += weights[k];
    cums.add(cum);
  }
  var targets = [for (final c in cums) prof.timeAtSpeech((totalSpeech * c / totalChars).round())];
  var assigned = _assignPauses(targets, pauses, snapMs);
  // Refine: matched pauses become anchors; unmatched boundaries are
  // re-estimated between neighbouring anchors, then matching is repeated
  // with a tighter tolerance. This stops early drift from piling up.
  for (var pass = 0; pass < 2; pass++) {
    final anchorChars = <int>[0];
    final anchorSpeech = <int>[0];
    for (var k = 0; k < nb; k++) {
      if (assigned[k] < 0) continue;
      anchorChars.add(cums[k]);
      anchorSpeech.add(prof.speechBefore(pauses[assigned[k]].centerMs));
    }
    anchorChars.add(totalChars);
    anchorSpeech.add(totalSpeech);
    var a = 0;
    targets = [
      for (var k = 0; k < nb; k++)
        () {
          while (a + 1 < anchorChars.length - 1 && anchorChars[a + 1] <= cums[k]) {
            a++;
          }
          final c0 = anchorChars[a], c1 = anchorChars[a + 1];
          final s0 = anchorSpeech[a], s1 = anchorSpeech[a + 1];
          final f = c1 == c0 ? 0.0 : ((cums[k] - c0) / (c1 - c0)).clamp(0.0, 1.0);
          return prof.timeAtSpeech((s0 + (s1 - s0) * f).round());
        }(),
    ];
    assigned = _assignPauses(targets, pauses, snapMs * 4 ~/ 5);
  }

  final ends = <int>[]; // sentence end times
  final starts = <int>[speechStart]; // sentence start times
  var prevBoundary = speechStart;
  for (var k = 0; k < nb; k++) {
    int endMs, nextStart;
    final pi = assigned[k];
    if (pi >= 0) {
      final p = pauses[pi];
      final pad = math.min(120, p.lengthMs ~/ 3);
      endMs = p.startMs + pad;
      nextStart = p.endMs - pad;
    } else {
      endMs = nextStart = targets[k];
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

/// Rough spoken-length weight of a sentence: syllables (vowel groups) with a
/// little extra per word. Tracks speaking time better than raw characters.
int _speechWeight(String sentence) {
  var w = 0;
  for (final raw in sentence.split(RegExp(r'\s+'))) {
    final word = raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (word.isEmpty) continue;
    var syl = RegExp(r'[aeiouy]+').allMatches(word).length;
    if (word.length > 3 && word.endsWith('e') && !word.endsWith('le') && syl > 1) syl--;
    if (RegExp(r'^\d+$').hasMatch(word)) syl = word.length;
    w += (math.max(1, syl) * 4) + 1;
  }
  return math.max(1, w);
}

/// Monotonic assignment of boundaries to pauses (dynamic programming):
/// minimises total |pause centre − expected time| and leaves a boundary
/// unmatched (-1) when no pause is within [snapMs] or matching costs more.
List<int> _assignPauses(List<int> targets, List<Pause> pauses, int snapMs) {
  final n = targets.length;
  final m = pauses.length;
  final result = List<int>.filled(n, -1);
  if (n == 0 || m == 0) return result;
  const inf = 1e18;
  final skip = snapMs / 1000.0 * 0.9; // unmatched costs a little less than the worst snap
  // f[l+1] = best cost where last matched pause index is l (l = -1 → none)
  var f = List<double>.filled(m + 1, inf)..[0] = 0;
  final from = List.generate(n, (_) => List<int>.filled(m + 1, -2)); // predecessor state
  for (var k = 0; k < n; k++) {
    final g = List<double>.filled(m + 1, inf);
    for (var l = 0; l <= m; l++) {
      if (f[l] >= inf) continue;
      // skip boundary k
      if (f[l] + skip < g[l]) {
        g[l] = f[l] + skip;
        from[k][l] = l;
      }
      for (var i = l; i < m; i++) {
        final d = (pauses[i].centerMs - targets[k]).abs();
        if (d > snapMs) {
          if (pauses[i].centerMs > targets[k]) break;
          continue;
        }
        final c = f[l] + d / 1000.0 - math.min(pauses[i].lengthMs, 1000) / 4000.0;
        if (c < g[i + 1]) {
          g[i + 1] = c;
          from[k][i + 1] = l;
        }
      }
    }
    f = g;
  }
  var state = 0;
  for (var l = 0; l <= m; l++) {
    if (f[l] < f[state]) state = l;
  }
  for (var k = n - 1; k >= 0; k--) {
    final prev = from[k][state];
    if (prev != state) result[k] = state - 1; // matched pause index
    state = prev;
  }
  return result;
}

/// Cleans quirks seen from real gateways: CJK full stops injected between
/// English sentences ("... nice. 。I usually ...") and doubled punctuation.
String cleanAsrText(String text) {
  var t = text.replaceAll('。', '. ').replaceAll('！', '! ').replaceAll('？', '? ');
  t = t.replaceAllMapped(RegExp(r'([.!?])\s*\.(?!\.)'), (m) => m[1]!);
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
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
      final text = cleanAsrText(r.text.trim().isNotEmpty
          ? r.text
          : r.cues.map((c) => c.text).join(' '));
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

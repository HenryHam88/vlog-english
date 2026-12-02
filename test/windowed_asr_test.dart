import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vlog_english/models/models.dart';
import 'package:vlog_english/services/asr/asr.dart';
import 'package:vlog_english/services/audio/pcm.dart';
import 'package:vlog_english/services/audio/windowed_asr.dart';
import 'package:vlog_english/services/user_facing_error.dart';

/// Synthetic "speech": noise bursts (one per sentence) separated by pauses
/// with faint background noise. Truth times are known exactly.
class Synth {
  Synth(int sentences, {int seed = 3, double minGap = 0.4, double maxGap = 1.3, double wordsPerSec = 2.6}) {
    final rnd = math.Random(seed);
    final out = <int>[];
    void add(double sec, double amp) {
      final n = (sec * 16000).round();
      for (var i = 0; i < n; i++) {
        final env = amp == 0 ? 1.0 : (0.55 + 0.45 * math.sin(i / 700.0).abs());
        final noise = (rnd.nextDouble() * 2 - 1);
        out.add((noise * (amp == 0 ? 40 : 9000 * env)).round());
      }
    }

    add(0.5, 0);
    var t = 0.5;
    for (var i = 0; i < sentences; i++) {
      final words = 6 + rnd.nextInt(14);
      final dur = words / wordsPerSec;
      final text = List.generate(words, (w) => 'word${i}x$w').join(' ');
      truth.add(TimedCue(index: i + 1, startMs: (t * 1000).round(), endMs: ((t + dur) * 1000).round(), text: '$text.'));
      add(dur, 1);
      final gap = minGap + rnd.nextDouble() * (maxGap - minGap);
      add(gap, 0);
      t += dur + gap;
    }
    pcm = Pcm16(Int16List.fromList(out));
  }
  final truth = <TimedCue>[];
  late final Pcm16 pcm;

  /// What a text-only ASR would return for [w]: sentences that start inside it.
  String textFor(AsrWindow w) =>
      truth.where((c) => c.startMs >= w.startMs - 200 && c.startMs < w.endMs - 200).map((c) => c.text).join(' ');
}

void main() {
  late final Synth synth;
  setUpAll(() => synth = Synth(100)); // ≈ 9 minutes

  test('PCM: WAV 编码再解析保持样本不变，立体声会混成单声道', () {
    final s = Int16List.fromList([0, 100, -100, 32767, -32768]);
    final back = Pcm16.parseWav(Pcm16.encodeWav(s));
    expect(back.samples, s);
    expect(back.durationMs, 0);
    expect(() => Pcm16.parseWav(Uint8List(10)), throwsA(isA<CaptionPipelineException>()));
  });

  test('窗口规划：9 分钟只切 4 段，边界落在停顿里', () {
    final minutes = synth.pcm.durationMs / 60000;
    expect(minutes, greaterThan(8));
    final wins = planWindows(synth.pcm);
    expect(wins.length, inInclusiveRange(3, 5));
    expect(wins.first.startMs, 0);
    expect(wins.last.endMs, synth.pcm.durationMs);
    for (var i = 0; i < wins.length; i++) {
      expect(wins[i].lengthMs, lessThanOrEqualTo(170000));
      if (i > 0) expect(wins[i].startMs, wins[i - 1].endMs);
    }
    // Every cut is inside quiet audio (no truth sentence spans it).
    for (final w in wins.take(wins.length - 1)) {
      final cutting = synth.truth.where((c) => c.startMs < w.endMs && c.endMs > w.endMs);
      expect(cutting, isEmpty, reason: 'cut at ${w.endMs} splits a sentence');
    }
  });

  test('能量对齐：无时间戳文本的句子起点误差中位数 < 0.4 s，最大 < 1.5 s', () {
    final w = planWindows(synth.pcm).first;
    final text = synth.textFor(w);
    final cues = alignSentencesByEnergy(text, synth.pcm, w);
    final truth = synth.truth.where((c) => c.startMs < w.endMs - 200).toList();
    expect(cues.length, truth.length);
    final errs = [for (var i = 0; i < cues.length; i++) (cues[i].startMs - truth[i].startMs).abs()]..sort();
    expect(errs[errs.length ~/ 2], lessThan(400));
    expect(errs.last, lessThan(1500));
    // monotonic
    for (var i = 1; i < cues.length; i++) {
      expect(cues[i].startMs, greaterThanOrEqualTo(cues[i - 1].startMs));
    }
  });

  test('能量对齐明显优于按字数平均分配', () {
    final w = planWindows(synth.pcm).first;
    final text = synth.textFor(w);
    final truth = synth.truth.where((c) => c.startMs < w.endMs - 200).toList();
    double mean(List<TimedCue> cs) =>
        [for (var i = 0; i < cs.length; i++) (cs[i].startMs - truth[i].startMs).abs()].reduce((a, b) => a + b) / cs.length;
    final aligned = mean(alignSentencesByEnergy(text, synth.pcm, w));
    final naive = mean(spreadUntimedText(text, startMs: 0, endMs: w.endMs));
    expect(aligned, lessThan(naive));
  });

  test('整条流程：9 分钟无时间戳 ASR 只上传 ≤5 次，句子全部带时间且整体误差小', () async {
    final dir = Directory.systemTemp.createTempSync('wasr');
    final uploaded = <(int, int)>[]; // (bytes, ms)
    final wins = planWindows(synth.pcm);
    var call = 0;
    final t = WindowedTranscriber(
      pcm: synth.pcm,
      tempDir: dir.path,
      stem: 'v',
      transcribe: (path) async {
        final bytes = File(path).readAsBytesSync();
        final pcm = Pcm16.parseWav(bytes);
        uploaded.add((bytes.length, pcm.durationMs));
        final w = wins[call++];
        expect(pcm.durationMs, closeTo(w.lengthMs, 5));
        return AsrResult(cues: const [], timed: false, text: synth.textFor(w), latencyMs: 1);
      },
    );
    final progress = <String>[];
    final cues = await t.run(onProgress: (m, f) => progress.add(m));
    expect(t.calls, lessThanOrEqualTo(5));
    expect(cues.length, synth.truth.length);
    final errs = [for (var i = 0; i < cues.length; i++) (cues[i].startMs - synth.truth[i].startMs).abs()]..sort();
    expect(errs[errs.length ~/ 2], lessThan(400));
    expect(errs.last, lessThan(2500));
    expect(progress.any((m) => m.contains('第 2/')), isTrue);
    expect(t.diagnostics.last.line, contains('返回'));
    expect(t.diagnostics.first.line, contains('MB'));
    expect(dir.listSync().where((f) => f.path.endsWith('.wav')), isEmpty, reason: '上传后临时窗口文件被清理');
  });

  test('带时间戳的 ASR 结果直接使用并加上窗口偏移', () async {
    final dir = Directory.systemTemp.createTempSync('wasr');
    final p = Pcm16(Int16List.fromList(Synth(8).pcm.samples));
    final t = WindowedTranscriber(
      pcm: p,
      tempDir: dir.path,
      stem: 'v',
      transcribe: (_) async => const AsrResult(
        cues: [TimedCue(index: 1, startMs: 1000, endMs: 2000, text: 'Hello there.')],
        timed: true,
        text: 'Hello there.',
        latencyMs: 1,
      ),
    );
    final cues = await t.run();
    expect(cues.single.startMs, 1000);
  });

  test('护栏：静音窗口不上传（0 次计费）', () async {
    final dir = Directory.systemTemp.createTempSync('wasr');
    final silent = Pcm16(Int16List(16000 * 60));
    var uploads = 0;
    final t = WindowedTranscriber(
      pcm: silent,
      tempDir: dir.path,
      stem: 'v',
      transcribe: (_) async {
        uploads++;
        return const AsrResult(cues: [], timed: false, text: 'x', latencyMs: 1);
      },
    );
    await expectLater(t.run(), throwsA(isA<CaptionPipelineException>()));
    expect(uploads, 0);
    expect(t.diagnostics.single.line, contains('静音'));
  });

  test('护栏：有声音但连续 2 段返回空文本 → 停止，只计费 2 次，中文报错点名识别步骤', () async {
    final dir = Directory.systemTemp.createTempSync('wasr');
    var uploads = 0;
    final t = WindowedTranscriber(
      pcm: synth.pcm, // 4 windows would be needed
      tempDir: dir.path,
      stem: 'v',
      transcribe: (_) async {
        uploads++;
        return const AsrResult(cues: [], timed: false, text: '', latencyMs: 1);
      },
    );
    try {
      await t.run();
      fail('should throw');
    } on CaptionPipelineException catch (e) {
      expect(e.message, contains('识别步骤失败'));
      expect(e.message, contains('连续 2 段'));
      expect(e.message, contains('返回 0 字'));
    }
    expect(uploads, 2);
  });

  test('护栏：一段空、下一段正常 → 继续（不误杀）', () async {
    final dir = Directory.systemTemp.createTempSync('wasr');
    final wins = planWindows(synth.pcm);
    var i = 0;
    final t = WindowedTranscriber(
      pcm: synth.pcm,
      tempDir: dir.path,
      stem: 'v',
      transcribe: (_) async {
        final w = wins[i++];
        return AsrResult(cues: const [], timed: false, text: i == 2 ? '' : synth.textFor(w), latencyMs: 1);
      },
    );
    final cues = await t.run();
    expect(cues, isNotEmpty);
    expect(t.calls, wins.length);
  });

  test('护栏：几乎为空的解码结果不上传', () async {
    final t = WindowedTranscriber(
      pcm: Pcm16(Int16List(100)),
      tempDir: Directory.systemTemp.path,
      stem: 'v',
      transcribe: (_) async => fail('must not upload'),
    );
    await expectLater(t.run(), throwsA(isA<CaptionPipelineException>()));
  });
}

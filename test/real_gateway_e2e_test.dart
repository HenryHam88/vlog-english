// Real end-to-end run against the user's gateway. Skipped unless VLOG_E2E=1.
// Needs TEST_BASE_URL / TEST_API_KEY in the environment (never printed).
//   set -a; source /home/box/secrets/vlog-english/test-api.env; set +a
//   VLOG_E2E=1 flutter test test/real_gateway_e2e_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vlog_english/models/models.dart';
import 'package:vlog_english/services/asr/asr.dart';
import 'package:vlog_english/services/audio/pcm.dart';
import 'package:vlog_english/services/audio/windowed_asr.dart';
import 'package:vlog_english/services/models_config/model_config.dart';
import 'package:vlog_english/services/settings_store.dart';

int e2eBilledCalls = 0;
final _on = Platform.environment['VLOG_E2E'] == '1';
const _model = 'qwen-audio-3.0-asr-flash-filetrans';

AsrClient _client() {
  final env = Platform.environment;
  final p = ModelProvider(
    id: 'e2e',
    name: 'e2e',
    format: ApiFormat.openai,
    baseUrl: env['TEST_BASE_URL']!,
    apiKey: env['TEST_API_KEY']!,
    models: [_model],
  );
  return AsrClient(ResolvedModel(provider: p, model: _model));
}

/// Decodes like the phone's MediaCodec path: any audio → 16 kHz mono WAV.
Future<Pcm16> _decode(String src, {double? seconds}) async {
  final out = '${Directory.systemTemp.path}/e2e_${src.hashCode}.wav';
  final r = await Process.run('ffmpeg', [
    '-y', '-v', 'error', '-i', src, if (seconds != null) ...['-t', '$seconds'],
    '-vn', '-ac', '1', '-ar', '16000', '-c:a', 'pcm_s16le', out,
  ]);
  expect(r.exitCode, 0, reason: '${r.stderr}');
  return Pcm16.readWav(out);
}

String _ts(int ms) {
  final s = ms ~/ 1000;
  return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}.${(ms % 1000 ~/ 100)}';
}

Future<WindowedTranscriber> _run(Pcm16 pcm, String stem, List<TimedCue> out) async {
  final asr = _client();
  // Cache answers by audio hash so offline tuning of the aligner never re-bills.
  Future<AsrResult> cached(String path) async {
    final h = ((await Process.run('md5sum', [path])).stdout as String).split(' ').first;
    final f = File('/tmp/e2e_cache/$h.json');
    if (f.existsSync()) {
      return AsrResult(cues: const [], timed: false, text: (jsonDecode(f.readAsStringSync()) as Map)['text'] as String, latencyMs: 0);
    }
    final r = await asr.transcribe(path);
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(jsonEncode({'text': r.text, 'timed': r.timed}));
    e2eBilledCalls++;
    return r;
  }

  final t = WindowedTranscriber(pcm: pcm, transcribe: cached, tempDir: Directory.systemTemp.path, stem: stem);
  out.addAll(await t.run());
  // ignore: avoid_print
  print('[$stem] ${(pcm.durationMs / 1000).round()} s, ${t.calls} ASR calls (billed so far this run: $e2eBilledCalls), ${out.length} sentences');
  for (final d in t.diagnostics) {
    // ignore: avoid_print
    print('   ${d.line}');
  }
  return t;
}

void main() {
  test('E2E-1 带真值的自然语音（TTS 拼接，60 句）：时间误差', () async {
    final truth = (jsonDecode(File('/tmp/truth/truth.json').readAsStringSync()) as List).cast<Map>();
    final pcm = await _decode('/tmp/truth/truth.m4a');
    final cues = <TimedCue>[];
    final t = await _run(pcm, 'truth', cues);
    // Match each returned sentence to the truth sentence with most shared words.
    Set<String> words(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z ]'), '').split(' ').where((w) => w.isNotEmpty).toSet();
    final errs = <int>[];
    for (final c in cues) {
      final cw = words(c.text);
      var best = -1;
      var bestScore = 0.0;
      for (var i = 0; i < truth.length; i++) {
        final tw = words(truth[i]['text'] as String);
        final score = cw.intersection(tw).length / (cw.union(tw).length);
        // Duplicated sentences exist (clip = list + reversed list): of equal
        // matches take the one closest in time, which is the fair comparison.
        final dt = (c.startMs - ((truth[i]['start'] as num) * 1000)).abs();
        final bestDt = best < 0 ? 1 << 30 : (c.startMs - ((truth[best]['start'] as num) * 1000)).abs();
        if (score > bestScore + 1e-9 || (score > 0.5 && (score - bestScore).abs() < 1e-9 && dt < bestDt)) {
          bestScore = score;
          best = i;
        }
      }
      if (best >= 0 && bestScore > 0.5) errs.add((c.startMs - ((truth[best]['start'] as num) * 1000)).abs().round());
    }
    errs.sort();
    for (final c in cues.where((c) => true)) {
      final i = truth.indexWhere((x) => (c.startMs - (x['start'] as num) * 1000).abs() < 2500);
      if (i >= 0 && (c.startMs - (truth[i]['start'] as num) * 1000).abs() < 900) continue;
      // ignore: avoid_print
      print('   BAD cue ${_ts(c.startMs)}-${_ts(c.endMs)} truth ${i < 0 ? '-' : '${_ts(((truth[i]['start'] as num) * 1000).round())}-${_ts(((truth[i]['end'] as num) * 1000).round())}'} ${c.text}');
    }
    // ignore: avoid_print
    print('matched ${errs.length}/${cues.length} (truth ${truth.length}); start error median ${errs[errs.length ~/ 2]} ms, '
        'p90 ${errs[(errs.length * 0.9).floor()]} ms, max ${errs.last} ms; calls ${t.calls}');
    expect(errs.length, greaterThan(truth.length * 0.8));
    expect(errs[errs.length ~/ 2], lessThan(600));
    expect(t.calls, lessThanOrEqualTo(3));
  }, skip: !_on, timeout: const Timeout(Duration(minutes: 10)));

  test('E2E-2 YouTube 音轨 9 分钟（ytdlp_a.m4a 前 540 秒）', () async {
    final pcm = await _decode('/tmp/ytdlp_a.m4a', seconds: 540);
    final cues = <TimedCue>[];
    final t = await _run(pcm, 'a9', cues);
    for (final c in cues.take(8)) {
      // ignore: avoid_print
      print('   ${_ts(c.startMs)} → ${_ts(c.endMs)}  ${c.text}');
    }
    expect(t.calls, lessThanOrEqualTo(5));
    expect(cues.length, greaterThan(40));
  }, skip: !_on, timeout: const Timeout(Duration(minutes: 10)));

  test('E2E-3 YouTube 音轨 14 分钟完整（ytdlp_b.m4a）', () async {
    final pcm = await _decode('/tmp/ytdlp_b.m4a');
    final cues = <TimedCue>[];
    final t = await _run(pcm, 'b14', cues);
    for (final c in cues.take(6)) {
      // ignore: avoid_print
      print('   ${_ts(c.startMs)} → ${_ts(c.endMs)}  ${c.text}');
    }
    // ignore: avoid_print
    print('   ... last: ${_ts(cues.last.startMs)} → ${_ts(cues.last.endMs)}  ${cues.last.text}');
    expect(t.calls, lessThanOrEqualTo(7));
  }, skip: !_on, timeout: const Timeout(Duration(minutes: 10)));

  test('E2E-4 本地 mp4 的音轨（演示短片）', () async {
    final pcm = await _decode('assets/demo/harbor_cafe.mp4');
    final cues = <TimedCue>[];
    final t = await _run(pcm, 'mp4', cues);
    expect(t.calls, 1);
  }, skip: !_on, timeout: const Timeout(Duration(minutes: 5)));
}

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../user_facing_error.dart';

/// 16 kHz mono 16-bit PCM held in memory (≈1.9 MB per minute).
///
/// The Android side decodes any audio track to this format once
/// (`MediaCodec`), so slicing, silence detection and upload all happen in
/// plain Dart and behave identically on a phone and in tests on a laptop.
class Pcm16 {
  Pcm16(this.samples);

  static const sampleRate = 16000;
  final Int16List samples;

  int get durationMs => samples.length * 1000 ~/ sampleRate;
  bool get isEmpty => samples.isEmpty;

  int _idx(int ms) => (ms * sampleRate ~/ 1000).clamp(0, samples.length);

  /// Reads a RIFF/WAVE file. Accepts only 16-bit PCM; mono is required,
  /// stereo is down-mixed, other rates are rejected (native code writes 16 kHz).
  static Future<Pcm16> readWav(String path) async {
    final bytes = await File(path).readAsBytes();
    return parseWav(bytes);
  }

  static Pcm16 parseWav(Uint8List bytes) {
    if (bytes.length < 44 ||
        String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') {
      throw CaptionPipelineException('音轨解码失败：得到的不是有效的 WAV 文件。');
    }
    final bd = ByteData.sublistView(bytes);
    var pos = 12;
    int channels = 1, rate = sampleRate, bits = 16;
    while (pos + 8 <= bytes.length) {
      final id = String.fromCharCodes(bytes.sublist(pos, pos + 4));
      var size = bd.getUint32(pos + 4, Endian.little);
      final body = pos + 8;
      if (id == 'fmt ') {
        channels = bd.getUint16(body + 2, Endian.little);
        rate = bd.getUint32(body + 4, Endian.little);
        bits = bd.getUint16(body + 14, Endian.little);
      } else if (id == 'data') {
        // Streaming writers may leave 0 / 0xFFFFFFFF in the size field.
        if (size == 0 || body + size > bytes.length) size = bytes.length - body;
        if (bits != 16 || rate != sampleRate || channels < 1) {
          throw CaptionPipelineException('音轨解码失败：WAV 格式不是 16 kHz 16 位（$rate Hz / $bits 位 / $channels 声道）。');
        }
        final frames = size ~/ (2 * channels);
        final out = Int16List(frames);
        for (var i = 0; i < frames; i++) {
          var acc = 0;
          for (var c = 0; c < channels; c++) {
            acc += bd.getInt16(body + (i * channels + c) * 2, Endian.little);
          }
          out[i] = acc ~/ channels;
        }
        return Pcm16(out);
      }
      pos = body + size + (size & 1);
    }
    throw CaptionPipelineException('音轨解码失败：WAV 里没有音频数据。');
  }

  static Uint8List encodeWav(Int16List samples) {
    final dataLen = samples.length * 2;
    final out = Uint8List(44 + dataLen);
    final bd = ByteData.sublistView(out);
    void tag(int o, String s) {
      for (var i = 0; i < 4; i++) {
        out[o + i] = s.codeUnitAt(i);
      }
    }

    tag(0, 'RIFF');
    bd.setUint32(4, 36 + dataLen, Endian.little);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    bd.setUint32(16, 16, Endian.little);
    bd.setUint16(20, 1, Endian.little);
    bd.setUint16(22, 1, Endian.little);
    bd.setUint32(24, sampleRate, Endian.little);
    bd.setUint32(28, sampleRate * 2, Endian.little);
    bd.setUint16(32, 2, Endian.little);
    bd.setUint16(34, 16, Endian.little);
    tag(36, 'data');
    bd.setUint32(40, dataLen, Endian.little);
    out.buffer.asInt16List(44).setRange(0, samples.length, samples);
    return out;
  }

  Int16List slice(int startMs, int endMs) =>
      Int16List.sublistView(samples, _idx(startMs), _idx(endMs));

  Future<int> writeWindow(String path, int startMs, int endMs) async {
    final bytes = encodeWav(slice(startMs, endMs));
    await File(path).writeAsBytes(bytes, flush: true);
    return bytes.length;
  }
}

/// A quiet stretch between speech, in absolute milliseconds.
class Pause {
  const Pause(this.startMs, this.endMs);
  final int startMs;
  final int endMs;
  int get lengthMs => endMs - startMs;
  int get centerMs => (startMs + endMs) ~/ 2;
}

/// Frame-level energy analysis of a PCM range.
class EnergyProfile {
  EnergyProfile._(this.startMs, this.frameMs, this.db, this.active, this.peakDb);

  static const defaultFrameMs = 20;

  final int startMs;
  final int frameMs;
  final List<double> db;
  final List<bool> active;

  /// Loudest frame, dBFS. Digital silence is about -100.
  final double peakDb;

  int get frames => db.length;
  int get endMs => startMs + frames * frameMs;
  double get activeRatio => frames == 0 ? 0 : active.where((a) => a).length / frames;
  bool get hasSpeech => peakDb > -55 && activeRatio > 0.05;

  factory EnergyProfile.analyze(Pcm16 pcm, int startMs, int endMs, {int frameMs = defaultFrameMs}) {
    final from = pcm._idx(startMs);
    final to = pcm._idx(endMs);
    final n = (to - from) * 1000 ~/ (Pcm16.sampleRate * frameMs);
    final perFrame = Pcm16.sampleRate * frameMs ~/ 1000;
    final db = List<double>.filled(n, -100);
    var peak = -100.0;
    for (var f = 0; f < n; f++) {
      var sum = 0.0;
      final o = from + f * perFrame;
      for (var i = 0; i < perFrame; i++) {
        final v = pcm.samples[o + i] / 32768.0;
        sum += v * v;
      }
      final rms = math.sqrt(sum / perFrame);
      db[f] = rms < 1e-5 ? -100 : 20 * math.log(rms) / math.ln10;
      if (db[f] > peak) peak = db[f];
    }
    if (n == 0) return EnergyProfile._(startMs, frameMs, db, const [], -100);
    // Adaptive threshold between the noise floor (10th pct) and speech (90th pct).
    // Digital silence (< -85 dB, e.g. padding or gated audio) must not drag
    // the noise-floor estimate down, or ordinary room noise looks like speech.
    var sorted = [...db.where((d) => d > -85)]..sort();
    if (sorted.isEmpty) sorted = [...db]..sort();
    final floor = sorted[(sorted.length * 0.10).floor().clamp(0, sorted.length - 1)];
    final loud = sorted[(sorted.length * 0.90).floor().clamp(0, sorted.length - 1)];
    final thr = math.max(floor + 0.30 * (loud - floor), -60.0);
    var active = [for (final d in db) d > thr];
    // Bridge tiny dips (<80 ms) inside speech so word gaps are not pauses.
    final bridge = 80 ~/ frameMs;
    var i = 0;
    while (i < n) {
      if (active[i]) {
        i++;
        continue;
      }
      var j = i;
      while (j < n && !active[j]) {
        j++;
      }
      if (i > 0 && j < n && j - i <= bridge) {
        for (var k = i; k < j; k++) {
          active[k] = true;
        }
      }
      i = j;
    }
    return EnergyProfile._(startMs, frameMs, db, active, peak);
  }

  /// Quiet runs of at least [minMs].
  List<Pause> pauses({int minMs = 250}) {
    final out = <Pause>[];
    var i = 0;
    while (i < frames) {
      if (active[i]) {
        i++;
        continue;
      }
      var j = i;
      while (j < frames && !active[j]) {
        j++;
      }
      if ((j - i) * frameMs >= minMs) {
        out.add(Pause(startMs + i * frameMs, startMs + j * frameMs));
      }
      i = j;
    }
    return out;
  }

  int? get firstActiveMs {
    final i = active.indexOf(true);
    return i < 0 ? null : startMs + i * frameMs;
  }

  int? get lastActiveMs {
    final i = active.lastIndexOf(true);
    return i < 0 ? null : startMs + (i + 1) * frameMs;
  }

  /// Absolute time at which [speechMs] of cumulative speech has elapsed.
  int timeAtSpeech(int speechMs) {
    var acc = 0;
    for (var f = 0; f < frames; f++) {
      if (!active[f]) continue;
      if (acc + frameMs >= speechMs) return startMs + f * frameMs + (speechMs - acc);
      acc += frameMs;
    }
    return lastActiveMs ?? endMs;
  }

  /// Cumulative speech milliseconds before absolute time [ms].
  int speechBefore(int ms) {
    final end = ((ms - startMs) ~/ frameMs).clamp(0, frames);
    var n = 0;
    for (var f = 0; f < end; f++) {
      if (active[f]) n++;
    }
    return n * frameMs;
  }

  int get speechMs => active.where((a) => a).length * frameMs;
}

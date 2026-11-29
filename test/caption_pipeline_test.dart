import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vlog_english/models/models.dart';
import 'package:vlog_english/services/asr/asr.dart';
import 'package:vlog_english/services/user_facing_error.dart';
import 'package:vlog_english/services/youtube_service.dart';

void main() {
  group('CaptionImportDecision', () {
    const cue = TimedCue(index: 1, startMs: 0, endMs: 1000, text: 'Hello.');

    test('uses official captions when they are present', () {
      final d = CaptionImportDecision.decide(
        officialCues: const [cue],
        hasAsr: false,
      );
      expect(d.plan, CaptionImportPlan.official);
      expect(d.cues, hasLength(1));
      expect(d.cues.first.text, 'Hello.');
    });

    test('chooses the ASR path when official cues are empty and ASR is ready', () {
      final d = CaptionImportDecision.decide(
        officialCues: const [],
        hasAsr: true,
      );
      expect(d.plan, CaptionImportPlan.asr);
      expect(d.cues, isEmpty);
    });

    test('asks the user to configure ASR when there are no cues and no key', () {
      final d = CaptionImportDecision.decide(
        officialCues: const [],
        hasAsr: false,
      );
      expect(d.plan, CaptionImportPlan.configureAsr);
    });
  });

  test('offsetCues shifts time and index without changing text', () {
    final shifted = offsetCues(
      const [
        TimedCue(index: 1, startMs: 0, endMs: 800, text: 'One.'),
        TimedCue(index: 2, startMs: 900, endMs: 1500, text: 'Two.'),
      ],
      offsetMs: 150000,
      startIndex: 4,
    );
    expect(shifted.map((c) => c.index).toList(), [4, 5]);
    expect(shifted.first.startMs, 150000);
    expect(shifted.last.endMs, 151500);
    expect(shifted.last.text, 'Two.');
  });

  group('userFacingError', () {
    test('never includes Bad state: for StateError or toString()', () {
      final messages = [
        userFacingError(StateError('在线 YouTube 视频无法在手机上直接抽音。请下载后按本地视频导入，或改用 SRT。')),
        userFacingError(Exception('无法从视频中分离音轨。')),
        userFacingError(CaptionPipelineException('没有公开字幕。请到「我的 → 模型与识别」配置语音识别。')),
        userFacingError(YoutubeImportException('这不像是有效的 YouTube 链接或视频编号。')),
        userFacingError(AsrException('还没有配置语音识别。')),
        userFacingError(PlatformException(code: 'extract', message: '这段视频没有音轨，无法用于语音识别。')),
        userFacingError('Bad state: 在线 YouTube 视频无法在手机上直接抽音。'),
      ];
      for (final m in messages) {
        expect(m.contains('Bad state:'), isFalse, reason: m);
        expect(m.toLowerCase().contains('bad state'), isFalse, reason: m);
        expect(m.trim(), isNotEmpty);
      }
      expect(messages[0], contains('无法在手机上直接抽音'));
      expect(messages[2], startsWith('没有公开字幕'));
    });
  });
}

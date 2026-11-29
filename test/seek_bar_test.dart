import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vlog_english/theme/app_theme.dart';
import 'package:vlog_english/ui/player/seek_bar.dart';

void main() {
  test('formatPlaybackTime uses m:ss and h:mm:ss', () {
    expect(formatPlaybackTime(Duration.zero), '0:00');
    expect(formatPlaybackTime(const Duration(seconds: 5)), '0:05');
    expect(formatPlaybackTime(const Duration(minutes: 3, seconds: 7)), '3:07');
    expect(
      formatPlaybackTime(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '1:02:03',
    );
  });

  testWidgets('slider is present and onChangeEnd seeks', (tester) async {
    Duration? sought;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: VideoSeekBar(
                position: const Duration(seconds: 10),
                duration: const Duration(seconds: 100),
                onSeek: (d) => sought = d,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('video-seek-slider')), findsOneWidget);
    expect(find.text('0:10'), findsOneWidget);
    expect(find.text('1:40'), findsOneWidget);

    final slider = find.byType(Slider);
    expect(slider, findsOneWidget);
    await tester.tap(slider);
    await tester.pumpAndSettle();
    expect(sought, isNotNull);
    expect(sought!.inMilliseconds, greaterThan(0));
    expect(sought!.inMilliseconds, lessThanOrEqualTo(100 * 1000));
  });

  testWidgets('dragging is disabled when duration is zero', (tester) async {
    Duration? sought;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: VideoSeekBar(
            position: Duration.zero,
            duration: Duration.zero,
            onSeek: (d) => sought = d,
          ),
        ),
      ),
    );
    expect(find.text('0:00'), findsNWidgets(2));
    await tester.tap(find.byType(Slider));
    await tester.pumpAndSettle();
    expect(sought, isNull);
  });
}

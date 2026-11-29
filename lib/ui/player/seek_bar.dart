import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';

/// Formats a playback clock as `m:ss` or `h:mm:ss`.
String formatPlaybackTime(Duration d) {
  final total = d.inSeconds;
  final negative = total < 0;
  final abs = total.abs();
  final h = abs ~/ 3600;
  final m = (abs % 3600) ~/ 60;
  final s = abs % 60;
  final body = h > 0
      ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
      : '$m:${s.toString().padLeft(2, '0')}';
  return negative ? '-$body' : body;
}

/// Interactive, pill-styled scrubber for Watch and Shadowing.
///
/// While the thumb is dragged, [position] updates from the player clock are
/// ignored so a 200ms ticker cannot fight the gesture. Seek is applied in
/// [onSeek] when the pointer is released (and also as the drag starts, via
/// [onDragStart] / [onDragUpdate] for live sentence preview).
class VideoSeekBar extends StatefulWidget {
  const VideoSeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.onDragStart,
    this.onDragUpdate,
    this.overlayOnVideo = true,
  });

  final Duration position;
  final Duration duration;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onDragStart;
  final ValueChanged<Duration>? onDragUpdate;
  final bool overlayOnVideo;

  @override
  State<VideoSeekBar> createState() => _VideoSeekBarState();
}

class _VideoSeekBarState extends State<VideoSeekBar> {
  bool _dragging = false;
  double _dragValue = 0;

  bool get _ready => widget.duration > Duration.zero;

  double get _max => _ready ? widget.duration.inMilliseconds.toDouble() : 1.0;

  double get _value {
    if (!_ready) return 0;
    final raw = _dragging ? _dragValue : widget.position.inMilliseconds.toDouble();
    return raw.clamp(0, _max);
  }

  Duration _toDuration(double ms) {
    final upper = _ready ? widget.duration.inMilliseconds : 0;
    return Duration(milliseconds: ms.round().clamp(0, upper));
  }

  void _start(double v) {
    setState(() {
      _dragging = true;
      _dragValue = v;
    });
    widget.onDragStart?.call();
    widget.onDragUpdate?.call(_toDuration(v));
  }

  void _update(double v) {
    setState(() => _dragValue = v);
    widget.onDragUpdate?.call(_toDuration(v));
  }

  void _end(double v) {
    final d = _toDuration(v);
    setState(() {
      _dragging = false;
      _dragValue = v;
    });
    widget.onSeek(d);
  }

  @override
  Widget build(BuildContext context) {
    final overlay = widget.overlayOnVideo;
    final scheme = Theme.of(context).colorScheme;
    final textColor = overlay ? Colors.white : scheme.onSurface;
    final subColor = overlay ? Colors.white.withValues(alpha: 0.78) : scheme.onSurfaceVariant;
    final active = overlay ? AppColors.sageSoft : scheme.primary;
    final inactive = overlay ? Colors.white.withValues(alpha: 0.28) : scheme.outlineVariant;
    final thumb = overlay ? Colors.white : scheme.primary;

    final style = TextStyle(
      color: subColor,
      fontSize: 12,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 8,
        activeTrackColor: active,
        inactiveTrackColor: inactive,
        thumbColor: thumb,
        overlayColor: active.withValues(alpha: 0.18),
        disabledActiveTrackColor: inactive,
        disabledInactiveTrackColor: inactive,
        disabledThumbColor: thumb.withValues(alpha: 0.45),
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 9,
          disabledThumbRadius: 8,
          elevation: 1,
          pressedElevation: 2,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 22),
        trackShape: const RoundedRectSliderTrackShape(),
        allowedInteraction: SliderInteraction.tapAndSlide,
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            SizedBox(
              width: 58,
              child: Text(
                formatPlaybackTime(_toDuration(_value)),
                style: style.copyWith(color: textColor),
                textAlign: TextAlign.right,
              ),
            ),
            Expanded(
              child: Slider(
                key: const Key('video-seek-slider'),
                min: 0,
                max: _max,
                value: _value,
                onChanged: _ready ? _update : null,
                onChangeStart: _ready ? _start : null,
                onChangeEnd: _ready ? _end : null,
              ),
            ),
            SizedBox(
              width: 58,
              child: Text(
                formatPlaybackTime(_ready ? widget.duration : Duration.zero),
                style: style,
                textAlign: TextAlign.left,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

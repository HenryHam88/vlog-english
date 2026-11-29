import 'package:material_ui/material_ui.dart';

import '../../models/models.dart';
import '../../services/subtitle_parser.dart';
import '../../theme/app_theme.dart';

class SentenceRoller extends StatelessWidget {
  const SentenceRoller({
    super.key,
    required this.sentences,
    required this.currentIndex,
    required this.controller,
    required this.onTapSentence,
    required this.onTapWord,
    this.onLongPressSentence,
  });

  final List<Sentence> sentences;
  final int currentIndex;
  final ScrollController controller;
  final ValueChanged<int> onTapSentence;
  final void Function(Sentence sentence, String word) onTapWord;
  final ValueChanged<Sentence>? onLongPressSentence;

  @override
  Widget build(BuildContext context) {
    if (sentences.isEmpty) {
      return const SizedBox.shrink();
    }
    return ListView.builder(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      itemCount: sentences.length,
      itemBuilder: (context, i) {
        final s = sentences[i];
        final active = i == currentIndex;
        return _SentenceCard(
          sentence: s,
          active: active,
          onTap: () => onTapSentence(i),
          onTapWord: (w) => onTapWord(s, w),
          onLongPress: onLongPressSentence == null ? null : () => onLongPressSentence!(s),
        );
      },
    );
  }
}

class _SentenceCard extends StatelessWidget {
  const _SentenceCard({
    required this.sentence,
    required this.active,
    required this.onTap,
    required this.onTapWord,
    this.onLongPress,
  });

  final Sentence sentence;
  final bool active;
  final VoidCallback onTap;
  final ValueChanged<String> onTapWord;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = Theme.of(context).cardTheme.color ??
        (isDark ? AppColors.darkCard : AppColors.lightCard);
    final bg = active
        ? Color.alphaBlend(scheme.primary.withValues(alpha: isDark ? 0.16 : 0.10), base)
        : base.withValues(alpha: 0.92);
    final ts = _fmt(sentence.start);
    final spans = WordTokenizer.tokenize(sentence.enText);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(
          color: active ? scheme.primary.withValues(alpha: 0.55) : Colors.transparent,
          width: 1.4,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(AppRadii.card),
          child: Padding(
            padding: EdgeInsets.fromLTRB(18, active ? 18 : 14, 18, active ? 16 : 12),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 280),
              opacity: active ? 1 : 0.55,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 0,
                    runSpacing: 4,
                    children: [
                      for (final span in spans)
                        if (span.isWord)
                          GestureDetector(
                            onTap: () => onTapWord(span.text),
                            child: Text(
                              span.text,
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontSize: active ? 18.5 : 16,
                                    height: 1.45,
                                    decoration: TextDecoration.underline,
                                    decorationColor: scheme.primary.withValues(alpha: 0.35),
                                    decorationThickness: 1.2,
                                  ),
                            ),
                          )
                        else
                          Text(
                            span.text,
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontSize: active ? 18.5 : 16,
                                  height: 1.45,
                                ),
                          ),
                    ],
                  ),
                  if (sentence.zhText.trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      sentence.zhText,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontSize: active ? 14.5 : 13.5,
                          ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    ts,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                        ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

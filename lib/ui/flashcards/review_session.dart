import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/controllers.dart';
import '../../theme/app_theme.dart';
import '../widgets/app_buttons.dart';

class ReviewSession extends StatefulWidget {
  const ReviewSession({super.key, required this.cards});
  final List<VocabCard> cards;

  @override
  State<ReviewSession> createState() => _ReviewSessionState();
}

class _ReviewSessionState extends State<ReviewSession> {
  late final List<VocabCard> _queue = List.of(widget.cards);
  int _i = 0;
  bool _flipped = false;

  VocabCard get _card => _queue[_i];

  Future<void> _grade(bool remembered) async {
    await context.read<StudyController>().review(_card, remembered: remembered);
    if (!mounted) return;
    if (_i >= _queue.length - 1) {
      Navigator.of(context).maybePop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('本组复习完成。')),
      );
      return;
    }
    setState(() {
      _i += 1;
      _flipped = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('${_i + 1} / ${_queue.length}'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 18),
          child: Column(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _flipped = !_flipped),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(AppRadii.cardLarge),
                    ),
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          _card.front,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        if (_card.phonetic != null) ...[
                          const SizedBox(height: 8),
                          Text(_card.phonetic!, style: Theme.of(context).textTheme.bodySmall),
                        ],
                        const SizedBox(height: 18),
                        if (_flipped) ...[
                          Text(
                            _card.backZh,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          if (_card.exampleEn != null) ...[
                            const SizedBox(height: 16),
                            Text(
                              _card.exampleEn!,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            if (_card.exampleZh != null)
                              Text(
                                _card.exampleZh!,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        ] else
                          Text('点击翻面', style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: PillButton(
                      label: '没记住',
                      icon: Icons.close_rounded,
                      tone: PillTone.danger,
                      onPressed: _flipped ? () => _grade(false) : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PillButton(
                      label: '记住了',
                      icon: Icons.check_rounded,
                      tone: PillTone.success,
                      onPressed: _flipped ? () => _grade(true) : null,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

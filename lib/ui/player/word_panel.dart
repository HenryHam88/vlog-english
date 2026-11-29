import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/controllers.dart';
import '../../theme/app_theme.dart';
import '../widgets/app_buttons.dart';

class WordPanel extends StatefulWidget {
  const WordPanel({
    super.key,
    required this.video,
    required this.sentence,
    required this.initialText,
    required this.onClose,
    required this.onAskAi,
  });

  final VideoItem video;
  final Sentence sentence;
  final String initialText;
  final VoidCallback onClose;
  final ValueChanged<String> onAskAi;

  @override
  State<WordPanel> createState() => _WordPanelState();
}

class _WordPanelState extends State<WordPanel> {
  late final TextEditingController _front = TextEditingController(text: widget.initialText);
  late final TextEditingController _back = TextEditingController();
  String? _msg;
  bool _busy = false;

  @override
  void dispose() {
    _front.dispose();
    _back.dispose();
    super.dispose();
  }

  Future<void> _addCard() async {
    setState(() => _busy = true);
    try {
      await context.read<StudyController>().addCard(
            front: _front.text,
            backZh: _back.text.isEmpty ? '（待补充释义）' : _back.text,
            source: CardSource.tap,
            exampleEn: widget.sentence.enText,
            exampleZh: widget.sentence.zhText,
            videoId: widget.video.id,
            sentenceId: widget.sentence.id,
          );
      setState(() => _msg = '已加入闪卡。相同的词不会重复建卡。');
    } catch (e) {
      setState(() => _msg = '$e');
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _fav() async {
    await context.read<StudyController>().toggleFavorite(
          kind: FavoriteKind.word,
          textEn: _front.text.trim(),
          textZh: _back.text.trim().isEmpty ? null : _back.text.trim(),
          videoId: widget.video.id,
          sentenceId: widget.sentence.id,
        );
    setState(() => _msg = '已切换收藏。');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadii.sheet)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('选中的词或短语', style: Theme.of(context).textTheme.titleMedium),
                  const Spacer(),
                  CircleIconBtn(icon: Icons.close_rounded, size: 36, onPressed: widget.onClose),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _front,
                decoration: const InputDecoration(labelText: '英文'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _back,
                decoration: const InputDecoration(
                  labelText: '中文释义（可留空，稍后补充）',
                ),
              ),
              if (_msg != null) ...[
                const SizedBox(height: 8),
                Text(_msg!, style: Theme.of(context).textTheme.bodySmall),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: PillButton(
                      label: '加入闪卡',
                      icon: Icons.add_rounded,
                      busy: _busy,
                      onPressed: _addCard,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: PillButton(
                      label: '收藏',
                      icon: Icons.favorite_border_rounded,
                      tone: PillTone.tinted,
                      onPressed: _fav,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              PillOutlineButton(
                label: '问 AI 伴学',
                icon: Icons.auto_awesome_rounded,
                expand: true,
                onPressed: () => widget.onAskAi(_front.text.trim()),
              ),
              const SizedBox(height: 4),
              Text(
                '不会根据字幕词频自动出卡，只有你点过、收藏过或确认过的才会进入卡组。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}


import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../services/llm_client.dart';
import '../../services/models_config/model_config.dart';
import '../../services/user_facing_error.dart';
import '../../state/controllers.dart';
import '../../theme/app_theme.dart';
import '../widgets/app_buttons.dart';

class TutorPanel extends StatefulWidget {
  const TutorPanel({
    super.key,
    required this.contextBlob,
    required this.videoId,
    this.sentence,
    this.seed,
    required this.onClose,
  });

  final String contextBlob;
  final String videoId;
  final Sentence? sentence;
  final String? seed;
  final VoidCallback onClose;

  @override
  State<TutorPanel> createState() => _TutorPanelState();
}

class _TutorPanelState extends State<TutorPanel> {
  final _input = TextEditingController();
  final _history = <ChatTurn>[];
  final _scroll = ScrollController();
  List<SuggestedCard> _suggestions = [];
  bool _busy = false;
  String? _error;
  bool _deeper = false;

  @override
  void initState() {
    super.initState();
    if (widget.seed != null && widget.seed!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _send(widget.seed!));
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final settings = context.read<SettingsController>().settings;
    if (!settings.hasTutor) {
      setState(() => _error = '还没有设置伴学模型。请到「我的 → 模型与识别 → 模型分配」选择服务商和模型。配置前，只看、跟读和本地字幕都可以正常使用。');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _history.add(ChatTurn(role: 'user', content: trimmed));
      _input.clear();
    });
    try {
      final reply = await LlmClient(settings).tutor(
        userMessage: trimmed,
        history: _history.take(_history.length - 1).toList(),
        context: widget.contextBlob,
        deeper: _deeper,
      );
      final cards = SuggestedCard.extract(reply);
      if (!mounted) return;
      setState(() {
        _history.add(ChatTurn(role: 'assistant', content: reply));
        _suggestions = cards;
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = userFacingError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm(SuggestedCard card) async {
    await context.read<StudyController>().addCard(
          front: card.front,
          backZh: card.backZh,
          source: CardSource.ai,
          exampleEn: card.exampleEn ?? widget.sentence?.enText,
          exampleZh: card.exampleZh ?? widget.sentence?.zhText,
          videoId: widget.videoId,
          sentenceId: widget.sentence?.id,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已把「${card.front}」加入闪卡')),
    );
  }

  String _modelLabel(BuildContext context) {
    final settings = context.watch<SettingsController>().settings;
    final r = settings.resolve(_deeper ? ModelRole.tutorDeep : ModelRole.tutor);
    final name = r?.model ?? '未设置模型';
    return _deeper ? '深入 · $name' : name;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = widget.sentence;
    return Material(
      color: scheme.surfaceContainerLow,
      elevation: 8,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadii.sheet)),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.46,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Column(
              children: [
                Row(
                  children: [
                    Text('AI 伴学', style: Theme.of(context).textTheme.titleMedium),
                    const Spacer(),
                    SoftChip(
                      label: _modelLabel(context),
                      selected: _deeper,
                      onTap: () => setState(() => _deeper = !_deeper),
                    ),
                    const SizedBox(width: 6),
                    CircleIconBtn(icon: Icons.close_rounded, size: 36, onPressed: widget.onClose),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      SoftChip(
                        label: '讲这句',
                        onTap: s == null
                            ? null
                            : () => _send('请讲解当前这句：${s.enText}${s.zhText.isEmpty ? '' : '\n参考译文：${s.zhText}'}'),
                      ),
                      const SizedBox(width: 8),
                      SoftChip(
                        label: '值得学的表达',
                        onTap: () => _send('请根据当前句子和上下文，建议 2–3 个值得做成闪卡的词或短语，列出 JSON suggest_cards。'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: _history.isEmpty && _error == null
                      ? Center(
                          child: Text(
                            '伴学会带着这部片子的字幕、当前句子和你已保存的词来回答。建议不会自动变成闪卡。',
                            style: Theme.of(context).textTheme.bodySmall,
                            textAlign: TextAlign.center,
                          ),
                        )
                      : ListView(
                          controller: _scroll,
                          children: [
                            if (_error != null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Text(_error!, style: TextStyle(color: scheme.error)),
                              ),
                            for (final t in _history)
                              Align(
                                alignment: t.role == 'user' ? Alignment.centerRight : Alignment.centerLeft,
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  constraints: const BoxConstraints(maxWidth: 520),
                                  decoration: BoxDecoration(
                                    color: t.role == 'user'
                                        ? scheme.primaryContainer
                                        : scheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  child: Text(t.role == 'user' ? t.content : SuggestedCard.displayText(t.content)),
                                ),
                              ),
                            if (_busy) const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                            ),
                            for (final c in _suggestions)
                              AppCard(
                                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(c.front, style: Theme.of(context).textTheme.titleMedium),
                                          Text(c.backZh, style: Theme.of(context).textTheme.bodySmall),
                                        ],
                                      ),
                                    ),
                                    PillButton(
                                      label: '加入闪卡',
                                      onPressed: () => _confirm(c),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        minLines: 1,
                        maxLines: 3,
                        decoration: const InputDecoration(hintText: '问一句…'),
                        onSubmitted: _send,
                      ),
                    ),
                    const SizedBox(width: 8),
                    CircleIconBtn(
                      icon: Icons.send_rounded,
                      onPressed: _busy ? null : () => _send(_input.text),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

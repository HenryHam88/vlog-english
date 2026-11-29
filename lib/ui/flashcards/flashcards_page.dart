import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../services/cet_service.dart';
import '../../state/controllers.dart';
import '../widgets/app_buttons.dart';
import 'cet_page.dart';
import 'review_session.dart';

class FlashcardsPage extends StatefulWidget {
  const FlashcardsPage({super.key, this.videoId, this.videoTitle});

  final String? videoId;
  final String? videoTitle;

  @override
  State<FlashcardsPage> createState() => _FlashcardsPageState();
}

class _FlashcardsPageState extends State<FlashcardsPage> {
  bool _thisVideoOnly = false;
  List<VocabCard> _videoCards = [];

  @override
  void initState() {
    super.initState();
    if (widget.videoId != null) {
      _thisVideoOnly = true;
      _loadVideoCards();
    }
  }

  Future<void> _loadVideoCards() async {
    if (widget.videoId == null) return;
    final list = await context.read<StudyController>().cardsForVideo(widget.videoId!);
    if (mounted) setState(() => _videoCards = list);
  }

  @override
  Widget build(BuildContext context) {
    final study = context.watch<StudyController>();
    final all = study.cards;
    final shown = _thisVideoOnly && widget.videoId != null ? _videoCards : all;
    final known = shown.where((c) => c.isKnown).length;
    final embedded = widget.videoId != null && Navigator.of(context).canPop();

    return Scaffold(
      appBar: embedded
          ? AppBar(
              title: Text(widget.videoTitle == null ? '本片闪卡' : '${widget.videoTitle} · 闪卡'),
            )
          : null,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!embedded) ...[
                Text('闪卡', style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 6),
                Text(
                  '只收录你点过、收藏过，或确认过的 AI 建议。不会按字幕词频自动出卡。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
              ],
              Row(
                children: [
                  SoftChip(
                    label: '总卡库 ${all.length}',
                    selected: !_thisVideoOnly,
                    onTap: () => setState(() => _thisVideoOnly = false),
                  ),
                  const SizedBox(width: 8),
                  SoftChip(
                    label: widget.videoTitle == null ? '本片卡' : '本片卡 ${_videoCards.length}',
                    selected: _thisVideoOnly,
                    onTap: widget.videoId == null
                        ? () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('从一部影片的播放页进入，才能查看本片卡组。')),
                            );
                          }
                        : () {
                            setState(() => _thisVideoOnly = true);
                            _loadVideoCards();
                          },
                  ),
                ],
              ),
              const SizedBox(height: 14),
              AppCard(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${shown.length} 张 · 已掌握 $known', style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 4),
                          Text('跨影片的相同词会合并到总卡库。', style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ),
                    ),
                    PillButton(
                      label: '开始复习',
                      icon: Icons.style_rounded,
                      onPressed: shown.isEmpty
                          ? null
                          : () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ReviewSession(cards: shown),
                                ),
                              );
                              if (widget.videoId != null) _loadVideoCards();
                            },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              PillOutlineButton(
                label: '对照四级 / 六级词表',
                icon: Icons.menu_book_outlined,
                expand: true,
                onPressed: () async {
                  Set<String>? lemmas;
                  String? title;
                  if (_thisVideoOnly && widget.videoId != null) {
                    final sentences =
                        await context.read<LibraryController>().sentencesFor(widget.videoId!);
                    lemmas = CetService.lemmasInSentences(sentences);
                    title = widget.videoTitle;
                  }
                  if (!context.mounted) return;
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => CetPage(
                        videoTitle: title,
                        videoLemmas: lemmas,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),
              Expanded(
                child: shown.isEmpty
                    ? Center(
                        child: Text(
                          '还没有闪卡。在只看或跟读时点一下单词，确认后才会出现在这里。',
                          style: Theme.of(context).textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      )
                    : ListView.separated(
                        itemCount: shown.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, i) {
                          final c = shown[i];
                          final tag = switch (c.status) {
                            CardStatus.fresh => '新',
                            CardStatus.learning => '学',
                            CardStatus.known => '已掌握',
                          };
                          return AppCard(
                            padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(c.front, style: Theme.of(context).textTheme.titleMedium),
                                      const SizedBox(height: 4),
                                      Text(
                                        c.backZh,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context).textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                SoftChip(label: tag, selected: c.isKnown),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline_rounded),
                                  onPressed: () => study.deleteCard(c.id),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

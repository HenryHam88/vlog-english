import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/controllers.dart';
import '../widgets/app_buttons.dart';

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key});

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  FavoriteKind _kind = FavoriteKind.sentence;

  @override
  Widget build(BuildContext context) {
    final study = context.watch<StudyController>();
    final items = study.favorites.where((f) => f.kind == _kind).toList();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('收藏', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 6),
            Text(
              '只有你手动收藏的句子和单词会出现在这里，应用不会自动收藏。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                SoftChip(
                  label: '句子',
                  selected: _kind == FavoriteKind.sentence,
                  onTap: () => setState(() => _kind = FavoriteKind.sentence),
                ),
                const SizedBox(width: 8),
                SoftChip(
                  label: '单词',
                  selected: _kind == FavoriteKind.word,
                  onTap: () => setState(() => _kind = FavoriteKind.word),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        _kind == FavoriteKind.sentence
                            ? '还没有收藏句子。在播放页点爱心即可留下当前句。'
                            : '还没有收藏单词。点句子里的词，再选择收藏。',
                        style: Theme.of(context).textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.separated(
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final f = items[i];
                        return AppCard(
                          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(f.textEn, style: Theme.of(context).textTheme.titleMedium),
                                    if (f.textZh != null && f.textZh!.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(f.textZh!, style: Theme.of(context).textTheme.bodySmall),
                                      ),
                                    if (f.videoTitle != null)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(
                                          f.videoTitle!,
                                          style: Theme.of(context).textTheme.bodySmall,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline_rounded),
                                onPressed: () => study.removeFavorite(f.id),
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
    );
  }
}

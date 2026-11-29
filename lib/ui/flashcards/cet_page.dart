import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/controllers.dart';
import '../widgets/app_buttons.dart';

class CetPage extends StatefulWidget {
  const CetPage({super.key, this.videoLemmas, this.videoTitle});

  final Set<String>? videoLemmas;
  final String? videoTitle;

  @override
  State<CetPage> createState() => _CetPageState();
}

class _CetPageState extends State<CetPage> {
  bool _cet6 = false;
  bool _onlyVideo = false;
  bool _onlyMissing = true;

  @override
  void initState() {
    super.initState();
    _onlyVideo = widget.videoLemmas != null;
  }

  @override
  Widget build(BuildContext context) {
    final study = context.watch<StudyController>();
    final lemmas = _onlyVideo ? widget.videoLemmas : null;
    final entries = study.cetGaps(cet6: _cet6, videoLemmas: lemmas, onlyUnlearned: false);
    final visible = _onlyMissing ? entries.where((e) => !e.inCards).toList() : entries;
    final learned = entries.where((e) => e.known).length;
    final inCards = entries.where((e) => e.inCards).length;
    final total = entries.length;

    return Scaffold(
      appBar: AppBar(title: Text(_cet6 ? '六级词表对照' : '四级词表对照')),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '词表来自 ECDICT（MIT），按字母顺序排列，接近教学大纲词表的通常排法。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SoftChip(label: '四级', selected: !_cet6, onTap: () => setState(() => _cet6 = false)),
                SoftChip(label: '六级（含四级）', selected: _cet6, onTap: () => setState(() => _cet6 = true)),
                SoftChip(
                  label: widget.videoTitle == null ? '全部词表' : '本片出现的',
                  selected: _onlyVideo,
                  onTap: widget.videoLemmas == null
                      ? null
                      : () => setState(() => _onlyVideo = !_onlyVideo),
                ),
                SoftChip(
                  label: '只看未加入',
                  selected: _onlyMissing,
                  onTap: () => setState(() => _onlyMissing = !_onlyMissing),
                ),
              ],
            ),
            const SizedBox(height: 14),
            AppCard(
              child: Text(
                _onlyVideo
                    ? '本片里出现、且落在词表中的词：$total 个；已加入闪卡 $inCards，已掌握 $learned。'
                    : '词表共 $total 个；已加入闪卡 $inCards，已掌握 $learned。未加入的按官方字母顺序排列。',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: visible.isEmpty
                  ? const Center(child: Text('没有符合筛选的词。'))
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, i) {
                        final e = visible[i];
                        final status = e.known
                            ? '已掌握'
                            : e.inCards
                                ? '学习中'
                                : '未加入';
                        return ListTile(
                          dense: true,
                          title: Text(e.word),
                          trailing: SoftChip(label: status, selected: e.known || e.inCards),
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

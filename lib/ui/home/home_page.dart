import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../services/user_facing_error.dart';
import '../../state/controllers.dart';
import '../../theme/app_theme.dart';
import '../player/player_page.dart';
import '../widgets/app_buttons.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Image.asset(
                          'assets/brand/logo.png',
                          width: 40,
                          height: 40,
                          errorBuilder: (_, _, _) => Icon(
                            Icons.play_circle_fill_rounded,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '看片跟读',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              letterSpacing: 0.4,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Text('今日学习', style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 6),
                  Text(
                    '看懂英文视频，再跟读，把有用的词和句子留下来。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 20),
                  AppCard(
                    radius: AppRadii.cardLarge,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '今日进度',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            _Stat(label: '只看', value: '${library.today.watchedSentences}', unit: '句'),
                            _Stat(label: '跟读', value: '${library.today.shadowedSentences}', unit: '句'),
                            _Stat(label: '新卡', value: '${library.today.newCards}', unit: '张', highlight: true),
                          ],
                        ),
                        const SizedBox(height: 18),
                        PillButton(
                          label: '打开演示短片',
                          icon: Icons.play_arrow_rounded,
                          expand: true,
                          onPressed: () => _openDemo(context, library, PlayerMode.watch),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: AppCard(
                          onTap: () => _importLocal(context, library),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CircleIconBtn(
                                icon: Icons.folder_open_rounded,
                                onPressed: () => _importLocal(context, library),
                              ),
                              const SizedBox(height: 12),
                              Text('导入本地视频', style: Theme.of(context).textTheme.titleMedium),
                              const SizedBox(height: 4),
                              Text('可同时选择 SRT / VTT', style: Theme.of(context).textTheme.bodySmall),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AppCard(
                          onTap: () => _importYoutube(context, library),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CircleIconBtn(
                                icon: Icons.link_rounded,
                                onPressed: () => _importYoutube(context, library),
                              ),
                              const SizedBox(height: 12),
                              Text('YouTube 链接', style: Theme.of(context).textTheme.titleMedium),
                              const SizedBox(height: 4),
                              Text('没有公开字幕时自动转写', style: Theme.of(context).textTheme.bodySmall),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      Text('我的影片', style: Theme.of(context).textTheme.titleLarge),
                      const Spacer(),
                      Text(
                        '共 ${library.videos.length} 部',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
          if (library.videos.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('还没有影片。可以从演示短片开始，或导入本地视频。', textAlign: TextAlign.center),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 32),
              sliver: SliverList.separated(
                itemCount: library.videos.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, i) => _VideoTile(video: library.videos[i]),
              ),
            ),
        ],
      ),
    );
  }

  static VideoItem? _demo(LibraryController library) {
    for (final v in library.videos) {
      if (v.id == 'demo-harbor-cafe') return v;
    }
    return library.videos.isEmpty ? null : library.videos.first;
  }

  static Future<void> _openDemo(
    BuildContext context,
    LibraryController library,
    PlayerMode mode,
  ) async {
    final v = _demo(library);
    if (v == null) return;
    await _open(context, v, mode);
  }

  static Future<void> _open(BuildContext context, VideoItem video, PlayerMode mode) async {
    await context.read<LibraryController>().touch(video);
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PlayerPage(video: video, mode: mode)),
    );
  }

  static Future<void> _importLocal(BuildContext context, LibraryController library) async {
    final video = await FilePicker.pickFiles(type: FileType.video);
    if (video.isEmpty || video.first.path == null) return;
    final path = video.first.path!;
    final title = video.first.name.replaceAll(RegExp(r'\.[^.]+$'), '');
    if (!context.mounted) return;
    final attach = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('要一起导入字幕吗？'),
        content: const Text('选择一份 SRT 或 VTT，句子会按时间轴同步滚动。没有字幕也可以稍后导入，或在设置中配置语音识别。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('稍后再说')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('选择字幕')),
        ],
      ),
    );
    String? subPath;
    if (attach == true) {
      final sub = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['srt', 'vtt', 'txt'],
      );
      subPath = sub.isEmpty ? null : sub.first.path;
    }
    if (!context.mounted) return;
    try {
      final item = await library.importLocal(
        videoPath: path,
        title: title.isEmpty ? '未命名视频' : title,
        subtitlePath: subPath,
      );
      if (!context.mounted) return;
      await _open(context, item, PlayerMode.watch);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('导入失败：${userFacingError(e)}')));
    }
  }

  static Future<void> _importYoutube(BuildContext context, LibraryController library) async {
    final controller = TextEditingController();
    final url = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(22, 8, 22, 22 + MediaQuery.viewInsetsOf(ctx).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('粘贴 YouTube 链接', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                '会先尝试公开字幕；没有的话会在后台拉取音轨并转写，不必先把整部影片存到相册。请先在「我的 → 模型与识别」配置语音识别。若拉取音轨失败，再改用本地视频和 SRT。',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'https://www.youtube.com/watch?v=…',
                ),
              ),
              const SizedBox(height: 16),
              PillButton(
                label: '开始导入',
                icon: Icons.download_rounded,
                expand: true,
                onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (url == null || url.isEmpty || !context.mounted) return;
    final progress = ValueNotifier<String>('正在获取视频信息…');
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: ValueListenableBuilder<String>(
          valueListenable: progress,
          builder: (_, message, _) => Row(
            children: [
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 2.6),
              ),
              const SizedBox(width: 16),
              Expanded(child: Text(message)),
            ],
          ),
        ),
      ),
    );
    try {
      final item = await library.importYoutube(
        url,
        onProgress: (message, _) => progress.value = message,
      );
      if (!context.mounted) return;
      Navigator.of(context).pop(); // progress
      progress.dispose();
      await _open(context, item, PlayerMode.watch);
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(userFacingError(e, fallback: '导入没有完成，请稍后重试。'))),
        );
      }
      progress.dispose();
    }
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.unit, this.highlight = false});
  final String label;
  final String value;
  final String unit;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                value,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      color: highlight ? AppColors.roseDeep : scheme.onSurface,
                    ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 4),
                child: Text(unit, style: Theme.of(context).textTheme.bodySmall),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _VideoTile extends StatelessWidget {
  const _VideoTile({required this.video});
  final VideoItem video;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final pipe = library.pipelineOf(video.id);
    final cap = pipe != null && (pipe.running || (!video.hasCaptions && pipe.error))
        ? (pipe.running ? '正在生成字幕' : '字幕未完成')
        : switch (video.captionSource) {
            CaptionSource.official => '公开字幕',
            CaptionSource.srt => 'SRT 字幕',
            CaptionSource.vtt => 'VTT 字幕',
            CaptionSource.asr => '语音识别',
            CaptionSource.demo => '演示字幕',
            CaptionSource.none => '暂无字幕',
          };
    Widget poster() {
      if (video.posterPath != null && video.posterPath!.startsWith('assets/')) {
        return Image.asset(video.posterPath!, fit: BoxFit.cover);
      }
      if (video.posterPath != null && File(video.posterPath!).existsSync()) {
        return Image.file(File(video.posterPath!), fit: BoxFit.cover);
      }
      return ColoredBox(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: const Icon(Icons.play_circle_outline_rounded, size: 28),
      );
    }

    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(width: 72, height: 52, child: poster()),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      video.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${video.sentenceCount} 句 · $cap',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (video.id != 'demo-harbor-cafe')
                CircleIconBtn(
                  icon: Icons.delete_outline_rounded,
                  size: 36,
                  tooltip: '删除',
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('删除这部影片？'),
                        content: const Text('字幕会一起删除。已加入总卡库的闪卡会保留。'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
                          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('删除')),
                        ],
                      ),
                    );
                    if (ok == true) await library.deleteVideo(video.id);
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: PillButton(
                  label: '只看',
                  icon: Icons.visibility_outlined,
                  tone: PillTone.tinted,
                  onPressed: () => HomePage._open(context, video, PlayerMode.watch),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PillButton(
                  label: '影子跟读',
                  icon: Icons.graphic_eq_rounded,
                  onPressed: () => HomePage._open(context, video, PlayerMode.shadowing),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

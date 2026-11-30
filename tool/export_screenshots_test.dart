
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vlog_english/models/models.dart';
import 'package:vlog_english/theme/app_theme.dart';
import 'package:vlog_english/ui/player/sentence_roller.dart';
import 'package:vlog_english/ui/widgets/app_buttons.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    Future<ByteData> of(String path) async {
      final bytes = await File(path).readAsBytes();
      return ByteData.sublistView(Uint8List.fromList(bytes));
    }

    await (FontLoader('NotoSansSC')
          ..addFont(of('/tmp/NotoSansSC-Regular.otf')))
        .load();
    await (FontLoader('MaterialIcons')
          ..addFont(of(
            '/workspace/toolchains/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
          )))
        .load();
  });

  Future<void> capture(
    WidgetTester tester, {
    required String name,
    required bool dark,
    required Widget page,
  }) async {
    final theme = dark ? AppTheme.dark() : AppTheme.light();
    TextStyle? withFont(TextStyle? s) => s?.copyWith(fontFamily: 'NotoSansSC');
    final themed = theme.copyWith(
      textTheme: theme.textTheme.apply(fontFamily: 'NotoSansSC'),
      primaryTextTheme: theme.primaryTextTheme.apply(fontFamily: 'NotoSansSC'),
      appBarTheme: theme.appBarTheme.copyWith(
        titleTextStyle: withFont(theme.appBarTheme.titleTextStyle) ??
            const TextStyle(fontFamily: 'NotoSansSC', fontSize: 16, fontWeight: FontWeight.w600),
      ),
    );
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(1080, 2340);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: themed,
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(360, 780),
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            textScaler: const TextScaler.linear(1),
            platformBrightness: dark ? Brightness.dark : Brightness.light,
          ),
          child: SizedBox(
            width: 360,
            height: 780,
            child: RepaintBoundary(
              key: ValueKey('shot-$name'),
              child: ColoredBox(color: themed.scaffoldBackgroundColor, child: page),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await expectLater(
      find.byKey(ValueKey('shot-$name')),
      matchesGoldenFile('../docs/screenshots/$name.png'),
    );
  }

  testWidgets('export screenshots', (tester) async {
    await capture(tester, name: '6_home_dark', dark: true, page: const _HomeShot());
    await capture(tester, name: '1_home_light', dark: false, page: const _HomeShot());
    await capture(tester, name: '2_watch_light', dark: false, page: const _WatchShot(shadow: false));
    await capture(tester, name: '7_watch_dark', dark: true, page: const _WatchShot(shadow: false));
    await capture(tester, name: '3_shadow_light', dark: false, page: const _WatchShot(shadow: true));
    await capture(tester, name: '4_flashcards_light', dark: false, page: const _CardsShot());
    await capture(tester, name: '5_settings_light', dark: false, page: const _SettingsShot());
    await capture(tester, name: '8_settings_dark', dark: true, page: const _SettingsShot());
  });
}

const _sentences = [
  Sentence(
    id: '1',
    videoId: 'demo',
    sortIndex: 1,
    startMs: 800,
    endMs: 7110,
    enText: 'Good morning. I arrived at this little harbor cafe just after sunrise.',
    zhText: '早上好。太阳刚升起，我便到了这家小小的港口咖啡馆。',
  ),
  Sentence(
    id: '2',
    videoId: 'demo',
    sortIndex: 2,
    startMs: 7660,
    endMs: 13040,
    enText: 'The windows face the water, and the light is soft and warm.',
    zhText: '窗户正对水面，光线柔和而温暖。',
  ),
  Sentence(
    id: '3',
    videoId: 'demo',
    sortIndex: 3,
    startMs: 13590,
    endMs: 18180,
    enText: 'I ordered a pot of tea and a slice of fresh bread.',
    zhText: '我点了一壶茶，还有一片刚出炉的面包。',
  ),
];

class _HomeShot extends StatelessWidget {
  const _HomeShot();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.asset('assets/brand/logo.png', width: 40, height: 40,
                    errorBuilder: (_, _, _) => Icon(Icons.play_circle_fill_rounded, color: scheme.primary)),
                ),
                const Spacer(),
                Text('看片跟读', style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 22),
            Text('今日学习', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 6),
            Text('看懂英文视频，再跟读，把有用的词和句子留下来。', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 20),
            AppCard(
              radius: AppRadii.cardLarge,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('今日进度', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 16),
                  const Row(children: [
                    _Stat('只看', '0', '句'),
                    _Stat('跟读', '0', '句'),
                    _Stat('新卡', '0', '张', highlight: true),
                  ]),
                  const SizedBox(height: 18),
                  const PillButton(label: '打开演示短片', icon: Icons.play_arrow_rounded, expand: true),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Row(
              children: [
                Expanded(child: _Action(Icons.folder_open_rounded, '导入本地视频', '可同时选择 SRT / VTT')),
                SizedBox(width: 12),
                Expanded(child: _Action(Icons.link_rounded, 'YouTube 链接', '有公开字幕再同步')),
              ],
            ),
            const SizedBox(height: 24),
            Row(children: [
              Text('我的影片', style: Theme.of(context).textTheme.titleLarge),
              const Spacer(),
              Text('共 1 部', style: Theme.of(context).textTheme.bodySmall),
            ]),
            const SizedBox(height: 12),
            AppCard(
              padding: const EdgeInsets.all(14),
              child: Column(children: [
                Row(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.asset('assets/demo/harbor_cafe_poster.jpg', width: 72, height: 52, fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox(width: 72, height: 52)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('港口咖啡馆的早晨', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text('12 句 · 演示字幕', style: Theme.of(context).textTheme.bodySmall),
                  ])),
                ]),
                const SizedBox(height: 12),
                const Row(children: [
                  Expanded(child: PillButton(label: '只看', icon: Icons.visibility_outlined, tone: PillTone.tinted)),
                  SizedBox(width: 10),
                  Expanded(child: PillButton(label: '影子跟读', icon: Icons.graphic_eq_rounded)),
                ]),
              ]),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 0,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: '首页'),
          NavigationDestination(icon: Icon(Icons.style_outlined), selectedIcon: Icon(Icons.style_rounded), label: '闪卡'),
          NavigationDestination(icon: Icon(Icons.favorite_border_rounded), selectedIcon: Icon(Icons.favorite_rounded), label: '收藏'),
          NavigationDestination(icon: Icon(Icons.person_outline_rounded), selectedIcon: Icon(Icons.person_rounded), label: '我的'),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.unit, {this.highlight = false});
  final String label, value, unit;
  final bool highlight;
  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(value, style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            color: highlight ? AppColors.roseDeep : Theme.of(context).colorScheme.onSurface,
          )),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 4),
            child: Text(unit, style: Theme.of(context).textTheme.bodySmall),
          ),
        ]),
      ]),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action(this.icon, this.title, this.sub);
  final IconData icon;
  final String title, sub;
  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CircleIconBtn(icon: icon),
        const SizedBox(height: 12),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(sub, style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}

class _WatchShot extends StatelessWidget {
  const _WatchShot({required this.shadow});
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const CircleIconBtn(icon: Icons.arrow_back_rounded, background: Colors.transparent),
        title: Column(children: [
          Text(shadow ? '影子跟读' : '只看'),
          Text('港口咖啡馆的早晨', style: Theme.of(context).textTheme.bodySmall),
        ]),
        actions: const [
          CircleIconBtn(icon: Icons.favorite_border_rounded, background: Colors.transparent),
          CircleIconBtn(icon: Icons.auto_awesome_rounded, background: Colors.transparent),
          SizedBox(width: 6),
        ],
      ),
      body: Column(children: [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(fit: StackFit.expand, children: [
            Image.asset('assets/demo/harbor_cafe_poster.jpg', fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black)),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0x66000000)],
                ),
              ),
            ),
          ]),
        ),
        Expanded(
          child: SentenceRoller(
            sentences: _sentences,
            currentIndex: 1,
            controller: ScrollController(),
            onTapSentence: (_) {},
            onTapWord: (_, _) {},
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Column(children: [
            if (shadow)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('现在轮到你了，点录音开始跟读。不会自动跳到下一句。',
                  style: Theme.of(context).textTheme.bodySmall, textAlign: TextAlign.center),
              ),
            Row(children: [
              const Expanded(child: PillButton(label: '上一句', icon: Icons.skip_previous_rounded, tone: PillTone.neutral)),
              const SizedBox(width: 8),
              Expanded(child: PillButton(label: shadow ? '跟读' : '暂停', icon: shadow ? Icons.play_arrow_rounded : Icons.pause_rounded)),
              const SizedBox(width: 8),
              const Expanded(child: PillButton(label: '下一句', icon: Icons.skip_next_rounded, tone: PillTone.neutral)),
            ]),
            const SizedBox(height: 8),
            if (shadow)
              const Row(children: [
                Expanded(child: PillButton(label: '录音', icon: Icons.mic_rounded, tone: PillTone.tinted)),
                SizedBox(width: 8),
                Expanded(child: PillButton(label: '回放', icon: Icons.headset_rounded, tone: PillTone.neutral)),
                SizedBox(width: 8),
                Expanded(child: PillButton(label: '原句', icon: Icons.volume_up_rounded, tone: PillTone.neutral)),
              ])
            else
              const Row(children: [
                SoftChip(label: '整理译文', icon: Icons.translate_rounded),
                SizedBox(width: 8),
                SoftChip(label: '本片闪卡', icon: Icons.style_outlined),
                SizedBox(width: 8),
                SoftChip(label: '导入字幕', icon: Icons.subtitles_outlined),
              ]),
          ]),
        ),
      ]),
    );
  }
}

class _CardsShot extends StatelessWidget {
  const _CardsShot();
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('闪卡', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 6),
            Text('只收录你点过、收藏过，或确认过的 AI 建议。不会按字幕词频自动出卡。',
              style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 16),
            const Row(children: [
              SoftChip(label: '总卡库 2', selected: true),
              SizedBox(width: 8),
              SoftChip(label: '本片卡'),
            ]),
            const SizedBox(height: 14),
            const AppCard(
              child: Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('2 张 · 已掌握 0', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                  SizedBox(height: 4),
                  Text('跨影片的相同词会合并到总卡库。'),
                ])),
                PillButton(label: '开始复习', icon: Icons.style_rounded),
              ]),
            ),
            const SizedBox(height: 10),
            const PillOutlineButton(label: '对照四级 / 六级词表', icon: Icons.menu_book_outlined, expand: true),
            const SizedBox(height: 16),
            const AppCard(padding: EdgeInsets.fromLTRB(16, 14, 16, 14), child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('harbor', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                SizedBox(height: 4),
                Text('港湾，船只躲避风浪的地方'),
              ])),
              SoftChip(label: '新'),
            ])),
            const SizedBox(height: 8),
            const AppCard(padding: EdgeInsets.fromLTRB(16, 14, 16, 14), child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('dock', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                SizedBox(height: 4),
                Text('码头，系船的平台'),
              ])),
              SoftChip(label: '新'),
            ])),
          ]),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 1,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: '首页'),
          NavigationDestination(icon: Icon(Icons.style_outlined), selectedIcon: Icon(Icons.style_rounded), label: '闪卡'),
          NavigationDestination(icon: Icon(Icons.favorite_border_rounded), selectedIcon: Icon(Icons.favorite_rounded), label: '收藏'),
          NavigationDestination(icon: Icon(Icons.person_outline_rounded), selectedIcon: Icon(Icons.person_rounded), label: '我的'),
        ],
      ),
    );
  }
}

class _SettingsShot extends StatelessWidget {
  const _SettingsShot();
  @override
  Widget build(BuildContext context) {
    Widget section(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(title, style: Theme.of(context).textTheme.bodySmall),
        ),
        AppCard(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: children)),
      ]),
    );
    Widget tile(IconData icon, String title, String sub) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(sub),
      trailing: const Icon(Icons.chevron_right_rounded),
    );
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(22, 16, 22, 28), children: [
          Text('我的', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 6),
          Text('数据和密钥都只留在这台设备上。', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 22),
          section('外观', [
            tile(Icons.palette_outlined, '主题', '跟随系统'),
            tile(Icons.text_fields_rounded, '字号', '100%'),
          ]),
          section('学习', [
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              title: const Text('跟读时自动开始录音'),
              subtitle: const Text('默认关闭。录音结束不会自动跳到下一句。'),
              value: false,
              onChanged: (_) {},
            ),
          ]),
          section('模型与识别', [
            tile(Icons.hub_outlined, '服务商', '还没有填密钥。不影响只看、跟读和本地字幕'),
            tile(Icons.tune_rounded, '模型分配', '整理 deepseek-flash · 识别 qwen-audio-3.1-asr-flash'),
          ]),
        ]),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 3,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: '首页'),
          NavigationDestination(icon: Icon(Icons.style_outlined), selectedIcon: Icon(Icons.style_rounded), label: '闪卡'),
          NavigationDestination(icon: Icon(Icons.favorite_border_rounded), selectedIcon: Icon(Icons.favorite_rounded), label: '收藏'),
          NavigationDestination(icon: Icon(Icons.person_outline_rounded), selectedIcon: Icon(Icons.person_rounded), label: '我的'),
        ],
      ),
    );
  }
}

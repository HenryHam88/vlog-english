import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/models.dart';
import '../../state/controllers.dart';
import '../widgets/app_buttons.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _version = '';

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((p) {
      if (mounted) setState(() => _version = '${p.version} (${p.buildNumber})');
    }).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final s = settings.settings;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
        children: [
          Text('我的', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 6),
          Text('数据和密钥都只留在这台设备上。', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 22),
          _Section(title: '外观', children: [
            _NavTile(
              icon: Icons.palette_outlined,
              title: '主题',
              subtitle: switch (s.theme) {
                ThemePref.system => '跟随系统',
                ThemePref.light => '浅色',
                ThemePref.dark => '深色',
              },
              onTap: () async {
                final next = await showModalBottomSheet<ThemePref>(
                  context: context,
                  showDragHandle: true,
                  builder: (ctx) => Padding(
                    padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final p in ThemePref.values)
                          ListTile(
                            title: Text(switch (p) {
                              ThemePref.system => '跟随系统',
                              ThemePref.light => '浅色',
                              ThemePref.dark => '深色',
                            }),
                            trailing: s.theme == p ? const Icon(Icons.check_rounded) : null,
                            onTap: () => Navigator.pop(ctx, p),
                          ),
                      ],
                    ),
                  ),
                );
                if (next != null) await settings.update((v) => v.theme = next);
              },
            ),
            _NavTile(
              icon: Icons.text_fields_rounded,
              title: '字号',
              subtitle: '${(s.fontScale * 100).round()}%',
              onTap: () async {
                var value = s.fontScale;
                await showModalBottomSheet<void>(
                  context: context,
                  showDragHandle: true,
                  builder: (ctx) {
                    return StatefulBuilder(
                      builder: (ctx, setLocal) => Padding(
                        padding: const EdgeInsets.fromLTRB(22, 0, 22, 28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('字号 ${(value * 100).round()}%'),
                            Slider(
                              min: 0.85,
                              max: 1.35,
                              divisions: 10,
                              value: value,
                              onChanged: (v) => setLocal(() => value = v),
                            ),
                            PillButton(
                              label: '保存',
                              expand: true,
                              onPressed: () {
                                settings.update((x) => x.fontScale = value);
                                Navigator.pop(ctx);
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ]),
          _Section(title: '学习', children: [
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              title: const Text('跟读时自动开始录音'),
              subtitle: const Text('原句播完进入「你的回合」后自动录音；默认关闭。录音结束不会自动跳到下一句。'),
              value: s.autoRecordOnPause,
              onChanged: (v) => settings.update((x) => x.autoRecordOnPause = v),
            ),
          ]),
          _Section(title: '模型与识别', children: [
            _NavTile(
              icon: Icons.key_outlined,
              title: 'DeepSeek',
              subtitle: s.hasDeepseek
                  ? '${s.organizeModel} · 已填写密钥'
                  : '未配置。不影响只看、跟读和本地字幕',
              onTap: () => _editDeepseek(context, settings),
            ),
            _NavTile(
              icon: Icons.mic_none_rounded,
              title: '语音识别',
              subtitle: s.hasAsr
                  ? '${s.asrProvider.label} · 已填写密钥'
                  : '未配置。可改用本地 SRT / VTT',
              onTap: () => _editAsr(context, settings),
            ),
          ]),
          _Section(title: '关于', children: [
            _NavTile(
              icon: Icons.info_outline_rounded,
              title: '看片跟读',
              subtitle: _version.isEmpty ? 'v0.1.0' : 'v$_version',
            ),
            _NavTile(
              icon: Icons.code_rounded,
              title: '源代码与反馈',
              subtitle: 'GitHub Issues',
              onTap: () => launchUrl(
                Uri.parse('https://github.com/HenryHam88/vlog-english/issues'),
                mode: LaunchMode.externalApplication,
              ),
            ),
            _NavTile(
              icon: Icons.menu_book_outlined,
              title: '词表与演示素材授权',
              subtitle: 'ECDICT MIT · 演示短片 CC0',
              onTap: () => showDialog<void>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('授权说明'),
                  content: const Text(
                    '四级 / 六级词表提取自 ECDICT（MIT License，Copyright © 2025 Linwei / skywind3000）。\n\n'
                    '演示短片《港口咖啡馆的早晨》的文稿、画面与字幕由本项目原创，以 CC0 1.0 贡献到公共领域。'
                    '英文语音使用 eSpeak NG 合成，合成器本身遵循 GPL-3.0。',
                  ),
                  actions: [
                    FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('好')),
                  ],
                ),
              ),
            ),
          ]),
        ],
      ),
    );
  }

  Future<void> _editDeepseek(BuildContext context, SettingsController settings) async {
    final s = settings.settings;
    final key = TextEditingController(text: s.deepseekKey);
    final base = TextEditingController(text: s.deepseekBaseUrl);
    final org = TextEditingController(text: s.organizeModel);
    final tutor = TextEditingController(text: s.tutorModel);
    var usePro = s.tutorUsePro;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(22, 0, 22, 22 + MediaQuery.viewInsetsOf(ctx).bottom),
          child: StatefulBuilder(
            builder: (ctx, setLocal) => SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('DeepSeek', style: Theme.of(ctx).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(
                    '整理字幕使用温度约 0.2 的组织模型，默认 deepseek-flash，并关闭思考过程。'
                    '伴学使用约 0.7 的温度；需要更细的「讲这句」时可改用 deepseek-v4-pro。'
                    '密钥保存在系统安全存储中，不会写入日志或代码仓库。',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: key,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'API Key'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: base,
                    decoration: const InputDecoration(labelText: '接口地址', hintText: 'https://api.deepseek.com'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: org,
                    decoration: const InputDecoration(labelText: '整理模型', hintText: 'deepseek-flash'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: tutor,
                    decoration: const InputDecoration(labelText: '伴学模型', hintText: 'deepseek-flash'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('「讲这句」使用 deepseek-v4-pro'),
                    value: usePro,
                    onChanged: (v) => setLocal(() => usePro = v),
                  ),
                  PillButton(
                    label: '保存',
                    expand: true,
                    onPressed: () async {
                      await settings.update((x) {
                        x.deepseekKey = key.text.trim();
                        x.deepseekBaseUrl = base.text.trim().isEmpty
                            ? 'https://api.deepseek.com'
                            : base.text.trim();
                        x.organizeModel = org.text.trim().isEmpty ? 'deepseek-flash' : org.text.trim();
                        x.tutorModel = tutor.text.trim().isEmpty ? 'deepseek-flash' : tutor.text.trim();
                        x.tutorUsePro = usePro;
                      });
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _editAsr(BuildContext context, SettingsController settings) async {
    final s = settings.settings;
    var provider = s.asrProvider;
    final key = TextEditingController(text: s.asrKey);
    final base = TextEditingController(
      text: s.asrBaseUrl.isEmpty ? s.asrProvider.defaultBaseUrl : s.asrBaseUrl,
    );
    final model = TextEditingController(
      text: s.asrModel.isEmpty ? s.asrProvider.defaultModel : s.asrModel,
    );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(22, 0, 22, 22 + MediaQuery.viewInsetsOf(ctx).bottom),
          child: StatefulBuilder(
            builder: (ctx, setLocal) => SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('语音识别', style: Theme.of(ctx).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(provider.hint, style: Theme.of(ctx).textTheme.bodySmall),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<AsrProvider>(
                    // ignore: deprecated_member_use
                    value: provider,
                    decoration: const InputDecoration(labelText: '服务商'),
                    items: [
                      for (final p in AsrProvider.values)
                        DropdownMenuItem(value: p, child: Text(p.label)),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setLocal(() {
                        provider = v;
                        if (base.text.isEmpty || base.text == s.asrProvider.defaultBaseUrl) {
                          base.text = v.defaultBaseUrl;
                        }
                        if (model.text.isEmpty || model.text == s.asrProvider.defaultModel) {
                          model.text = v.defaultModel;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: key,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'API Key'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: base,
                    decoration: const InputDecoration(labelText: '接口地址'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: model,
                    decoration: const InputDecoration(labelText: '模型'),
                  ),
                  const SizedBox(height: 12),
                  PillButton(
                    label: '保存',
                    expand: true,
                    onPressed: () async {
                      await settings.update((x) {
                        x.asrProvider = provider;
                        x.asrKey = key.text.trim();
                        x.asrBaseUrl = base.text.trim();
                        x.asrModel = model.text.trim();
                      });
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(title, style: Theme.of(context).textTheme.bodySmall),
          ),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: children),
          ),
        ],
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: onTap == null ? null : const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }
}

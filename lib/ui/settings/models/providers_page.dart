import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../services/models_config/model_config.dart';
import '../../../state/controllers.dart';
import '../../widgets/app_buttons.dart';
import 'model_widgets.dart';
import 'provider_detail_page.dart';

/// Layer 1 of the model config: every provider, built-in and custom.
class ProvidersPage extends StatelessWidget {
  const ProvidersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>().settings;
    final list = settings.providers;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            const PageHeader(
              title: '服务商',
              subtitle: '每个服务商填一次地址和密钥，拉取模型、测试连接；再到「模型分配」决定谁做什么。',
            ),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final p in list) _ProviderRow(provider: p),
                ],
              ),
            ),
            const SizedBox(height: 16),
            PillButton(
              key: const Key('btn-add-custom'),
              label: '添加自定义服务商',
              icon: Icons.add_rounded,
              tone: PillTone.tinted,
              expand: true,
              onPressed: () {
                final id = 'custom-${Random().nextInt(1 << 32).toRadixString(16)}';
                final draft = ModelProvider(
                  id: id,
                  name: '自定义服务商',
                  format: ApiFormat.openai,
                  baseUrl: '',
                );
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ProviderDetailPage(provider: draft, isNew: true),
                ));
              },
            ),
            const SizedBox(height: 10),
            Text(
              '自定义服务商使用 OpenAI 兼容格式：/models、/chat/completions、/audio/transcriptions。'
              'new-api / one-api 中转、OpenRouter、硅基流动、自建 FunASR / WhisperX 网关都属于这一类。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _ProviderRow extends StatelessWidget {
  const _ProviderRow({required this.provider});
  final ModelProvider provider;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final p = provider;
    final status = p.isConfigured ? '已填密钥' : '未配置';
    return ListTile(
      key: Key('provider-${p.id}'),
      leading: CircleAvatar(
        radius: 18,
        backgroundColor: p.isConfigured ? scheme.primaryContainer : scheme.surfaceContainerHighest,
        child: Text(
          p.name.characters.first.toUpperCase(),
          style: TextStyle(color: p.isConfigured ? scheme.onPrimaryContainer : scheme.onSurfaceVariant),
        ),
      ),
      title: Text(p.name),
      subtitle: Text('${p.format.label} · $status · ${p.models.length} 个模型${p.builtin ? '' : ' · 自定义'}'),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ProviderDetailPage(provider: p.copy()),
      )),
    );
  }
}

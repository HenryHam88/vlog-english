import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../services/models_config/model_api.dart';
import '../../../services/models_config/model_config.dart';
import '../../../services/settings_store.dart';
import '../../../state/controllers.dart';
import '../../widgets/app_buttons.dart';
import 'model_widgets.dart';

/// Layer 2 of the model config: which provider + model does each job.
class RolesPage extends StatefulWidget {
  const RolesPage({super.key, this.api});
  final ModelApi? api;

  @override
  State<RolesPage> createState() => _RolesPageState();
}

class _RolesPageState extends State<RolesPage> {
  late final ModelApi _api = widget.api ?? ModelApi();
  final _results = <ModelRole, ConnectionTestResult>{};
  final _testing = <ModelRole>{};

  Future<void> _test(ModelRole role) async {
    final s = context.read<SettingsController>().settings;
    var b = s.roles[role] ?? RoleBinding.none;
    // 「讲这句（深入）」 left empty follows 伴学对话 — test what will actually run.
    if (b.isEmpty && role == ModelRole.tutorDeep) b = s.roles[ModelRole.tutor] ?? RoleBinding.none;
    final p = s.providerById(b.providerId);
    if (b.isEmpty || p == null) {
      setState(() => _results[role] = const ConnectionTestResult(ok: false, title: '还不能测试', detail: '先选择服务商和模型。'));
      return;
    }
    setState(() {
      _testing.add(role);
      _results.remove(role);
    });
    final r = await runConnectionTest(_api, p, b.model, asr: role.isAsr);
    if (!mounted) return;
    setState(() {
      _testing.remove(role);
      _results[role] = r;
    });
  }

  Future<void> _change(ModelRole role) async {
    final controller = context.read<SettingsController>();
    final picked = await showModalBottomSheet<RoleBinding>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _RolePickerSheet(role: role, settings: controller.settings),
    );
    if (picked == null) return;
    await controller.update((s) => s.roles[role] = picked);
    setState(() => _results.remove(role));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsController>().settings;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            const PageHeader(
              title: '模型分配',
              subtitle: '每项工作选一个「服务商 · 模型」。服务商要先在「服务商」里填好密钥。',
            ),
            for (final role in ModelRole.values) ...[
              AppCard(
                key: Key('role-${role.name}'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(role.isAsr ? Icons.mic_none_rounded : Icons.chat_bubble_outline_rounded, size: 20),
                        const SizedBox(width: 8),
                        Text(role.label, style: t.titleMedium),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(role.hint, style: t.bodySmall),
                    const SizedBox(height: 10),
                    Text(
                      s.roleSummary(role),
                      key: Key('role-summary-${role.name}'),
                      style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: PillButton(
                            key: Key('btn-change-${role.name}'),
                            label: '更换',
                            tone: PillTone.tinted,
                            onPressed: () => _change(role),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: PillButton(
                            key: Key('btn-test-${role.name}'),
                            label: '测试连接',
                            icon: Icons.bolt_rounded,
                            tone: PillTone.neutral,
                            busy: _testing.contains(role),
                            onPressed: _testing.contains(role) ? null : () => _test(role),
                          ),
                        ),
                      ],
                    ),
                    if (_results[role] != null) TestResultCard(result: _results[role]!),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
          ],
        ),
      ),
    );
  }
}

class _RolePickerSheet extends StatefulWidget {
  const _RolePickerSheet({required this.role, required this.settings});
  final ModelRole role;
  final AppSettings settings;

  @override
  State<_RolePickerSheet> createState() => _RolePickerSheetState();
}

class _RolePickerSheetState extends State<_RolePickerSheet> {
  ModelProvider? _provider;
  final _manual = TextEditingController();

  @override
  void dispose() {
    _manual.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.role;
    final List<ModelProvider> all = widget.settings.providers
        .where((p) => role.isAsr || p.format.supportsChat)
        .toList();
    final t = Theme.of(context).textTheme;
    final p = _provider;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(p == null ? '${role.label}：选服务商' : '${role.label}：选模型', style: t.titleLarge),
            const SizedBox(height: 4),
            Text(p == null ? '没有填密钥的服务商也能选，但要先去「服务商」里补上密钥才能用。' : p.name, style: t.bodySmall),
            const SizedBox(height: 10),
            Expanded(
              child: p == null
                  ? ListView(
                      children: [
                        if (role == ModelRole.tutorDeep)
                          ListTile(
                            key: const Key('pick-follow-tutor'),
                            leading: const Icon(Icons.subdirectory_arrow_right_rounded),
                            title: const Text('沿用伴学对话'),
                            onTap: () => Navigator.pop(context, RoleBinding.none),
                          ),
                        for (final x in all)
                          ListTile(
                            key: Key('pick-provider-${x.id}'),
                            title: Text(x.name),
                            subtitle: Text('${x.format.label} · ${x.isConfigured ? '已填密钥' : '未配置'} · ${x.models.length} 个模型'),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => setState(() => _provider = x),
                          ),
                      ],
                    )
                  : ListView(
                      children: [
                        for (final m in _sorted(p.models, role))
                          ListTile(
                            key: Key('pick-model-$m'),
                            title: Text(m),
                            trailing: KindTag(asr: looksLikeAsrModel(m) || !p.format.supportsChat),
                            onTap: () => Navigator.pop(context, RoleBinding(providerId: p.id, model: m)),
                          ),
                        if (p.models.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text('这个服务商还没有模型。可在下面直接输入，或先去服务商页「拉取模型」。', style: t.bodySmall),
                          ),
                        const SizedBox(height: 8),
                        TextField(
                          key: const Key('field-role-manual'),
                          controller: _manual,
                          decoration: const InputDecoration(labelText: '或输入模型名'),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: PillButton(
                                label: '返回',
                                tone: PillTone.neutral,
                                onPressed: () => setState(() => _provider = null),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: PillButton(
                                key: const Key('btn-role-manual-ok'),
                                label: '使用',
                                onPressed: () {
                                  final m = _manual.text.trim();
                                  if (m.isEmpty) return;
                                  if (!p.models.contains(m)) p.models.add(m);
                                  Navigator.pop(context, RoleBinding(providerId: p.id, model: m));
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  static List<String> _sorted(List<String> models, ModelRole role) {
    final out = List.of(models);
    out.sort((a, b) {
      final fa = looksLikeAsrModel(a) == role.isAsr ? 0 : 1;
      final fb = looksLikeAsrModel(b) == role.isAsr ? 0 : 1;
      return fa != fb ? fa - fb : a.compareTo(b);
    });
    return out;
  }
}

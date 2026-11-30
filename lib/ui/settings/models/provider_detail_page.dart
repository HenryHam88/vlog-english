import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../services/models_config/model_api.dart';
import '../../../services/models_config/model_config.dart';
import '../../../services/user_facing_error.dart';
import '../../../state/controllers.dart';
import '../../widgets/app_buttons.dart';
import 'model_widgets.dart';

/// Provider detail. Fixed order: 名称 → 接口地址 → API Key → 模型（拉取 / 手动）
/// → 测试连接 → 保存. Same layout for built-in and custom providers.
class ProviderDetailPage extends StatefulWidget {
  const ProviderDetailPage({super.key, required this.provider, this.isNew = false, this.api});
  final ModelProvider provider; // a copy; saved only on 保存
  final bool isNew;
  final ModelApi? api;

  @override
  State<ProviderDetailPage> createState() => _ProviderDetailPageState();
}

class _ProviderDetailPageState extends State<ProviderDetailPage> {
  late final ModelProvider _p = widget.provider;
  late final _name = TextEditingController(text: _p.name);
  late final _base = TextEditingController(text: _p.baseUrl);
  late final _key = TextEditingController(text: _p.apiKey);
  late final ModelApi _api = widget.api ?? ModelApi();
  bool _showKey = false;
  bool _fetching = false;
  bool _testing = false;
  String? _testModel;
  ConnectionTestResult? _result;
  String? _fetchError;

  @override
  void initState() {
    super.initState();
    _testModel = _p.models.isEmpty ? null : _p.models.first;
  }

  @override
  void dispose() {
    _name.dispose();
    _base.dispose();
    _key.dispose();
    super.dispose();
  }

  void _syncDraft() {
    if (!_p.builtin) _p.name = _name.text.trim().isEmpty ? '自定义服务商' : _name.text.trim();
    _p.baseUrl = _base.text.trim();
    _p.apiKey = _key.text.trim();
  }

  Future<void> _fetch() async {
    _syncDraft();
    setState(() {
      _fetching = true;
      _fetchError = null;
    });
    try {
      final ids = await _api.fetchModels(_p);
      if (!mounted) return;
      setState(() => _fetching = false);
      final picked = await showModelPickerSheet(context, fetched: ids, already: _p.models);
      if (picked == null || !mounted) return;
      setState(() {
        final keepManual = _p.models.where((m) => !ids.contains(m));
        _p.models = [...keepManual, ...picked];
        if (_testModel == null || !_p.models.contains(_testModel)) {
          _testModel = _p.models.isEmpty ? null : _p.models.first;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fetching = false;
        _fetchError = userFacingError(e);
      });
    }
  }

  Future<void> _addManual() async {
    final m = await showManualModelDialog(context);
    if (m == null || m.isEmpty || !mounted) return;
    setState(() {
      if (!_p.models.contains(m)) _p.models.add(m);
      _testModel = m;
    });
  }

  Future<void> _test() async {
    _syncDraft();
    final model = _testModel;
    if (model == null) {
      setState(() => _result = const ConnectionTestResult(ok: false, title: '还不能测试', detail: '先拉取或手动添加一个模型，再点它选中。'));
      return;
    }
    setState(() {
      _testing = true;
      _result = null;
    });
    final asr = looksLikeAsrModel(model) || !_p.format.supportsChat;
    final r = await _api.test(_p, model, asr: asr, asrSamplePath: asr ? await asrSamplePath() : null);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _result = r;
    });
  }

  Future<void> _save() async {
    _syncDraft();
    final settings = context.read<SettingsController>();
    await settings.update((s) {
      final i = s.providers.indexWhere((x) => x.id == _p.id);
      if (i >= 0) {
        s.providers[i] = _p.copy();
      } else {
        s.providers.add(_p.copy());
      }
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已保存「${_p.name}」')));
    Navigator.of(context).maybePop();
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除「${_p.name}」？'),
        content: const Text('密钥和模型列表会一起删除。用到它的模型分配会变成「未设置」。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(key: const Key('btn-confirm-delete'), onPressed: () => Navigator.pop(ctx, true), child: const Text('删除')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await context.read<SettingsController>().deleteProvider(_p.id);
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            PageHeader(
              title: widget.isNew ? '添加自定义服务商' : _p.name,
              subtitle: '${_p.format.label}${_p.note.isEmpty ? '' : ' · ${_p.note}'}',
            ),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!_p.builtin) ...[
                    TextField(
                      key: const Key('field-name'),
                      controller: _name,
                      decoration: const InputDecoration(labelText: '名称', hintText: '例如 我的中转'),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    key: const Key('field-base-url'),
                    controller: _base,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: '接口地址',
                      hintText: _p.format == ApiFormat.openai ? 'https://example.com/v1' : _p.baseUrl,
                      helperText: _p.format == ApiFormat.openai ? '填到 /v1 为止；末尾加 # 表示原样使用' : null,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('field-api-key'),
                    controller: _key,
                    obscureText: !_showKey,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: 'API Key',
                      helperText: '只保存在本机的系统安全存储里',
                      suffixIcon: IconButton(
                        key: const Key('btn-toggle-key'),
                        icon: Icon(_showKey ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                        onPressed: () => setState(() => _showKey = !_showKey),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Text('模型', style: t.titleMedium),
                const SizedBox(width: 8),
                Text('点一下选中，用于测试连接', style: t.bodySmall),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: PillButton(
                    key: const Key('btn-fetch-models'),
                    label: '拉取模型',
                    icon: Icons.cloud_download_outlined,
                    tone: PillTone.tinted,
                    busy: _fetching,
                    onPressed: _fetching ? null : _fetch,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PillButton(
                    key: const Key('btn-add-model'),
                    label: '手动添加',
                    icon: Icons.add_rounded,
                    tone: PillTone.neutral,
                    onPressed: _addManual,
                  ),
                ),
              ],
            ),
            if (_fetchError != null)
              TestResultCard(result: ConnectionTestResult(ok: false, title: '拉取失败', detail: _fetchError!)),
            const SizedBox(height: 10),
            if (_p.models.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('还没有模型。点「拉取模型」从接口获取，或手动添加。', style: t.bodySmall),
              )
            else
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    for (final m in _p.models)
                      ListTile(
                        key: Key('model-$m'),
                        dense: true,
                        leading: Icon(
                          _testModel == m ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                          size: 20,
                        ),
                        title: Text(m),
                        subtitle: null,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            KindTag(asr: looksLikeAsrModel(m) || !_p.format.supportsChat),
                            IconButton(
                              key: Key('remove-$m'),
                              tooltip: '移除',
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () => setState(() {
                                _p.models.remove(m);
                                if (_testModel == m) _testModel = _p.models.isEmpty ? null : _p.models.first;
                              }),
                            ),
                          ],
                        ),
                        onTap: () => setState(() => _testModel = m),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            PillButton(
              key: const Key('btn-test-connection'),
              label: _testModel == null ? '测试连接' : '测试连接 · $_testModel',
              icon: Icons.bolt_rounded,
              tone: PillTone.neutral,
              expand: true,
              busy: _testing,
              onPressed: _testing ? null : _test,
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Text(
                '对话模型发一句很短的消息；识别模型上传一段 4 秒的英文测试音频。',
                style: t.bodySmall,
              ),
            ),
            if (_result != null) TestResultCard(result: _result!),
            const SizedBox(height: 20),
            PillButton(
              key: const Key('btn-save-provider'),
              label: '保存',
              expand: true,
              onPressed: _save,
            ),
            if (!_p.builtin && !widget.isNew) ...[
              const SizedBox(height: 10),
              PillButton(
                key: const Key('btn-delete-provider'),
                label: '删除这个服务商',
                tone: PillTone.danger,
                expand: true,
                onPressed: _delete,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

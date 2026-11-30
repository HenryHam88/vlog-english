import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../../services/models_config/model_api.dart';
import '../../../services/models_config/model_config.dart';
import '../../widgets/app_buttons.dart';

/// Copies the bundled 4-second English clip to a temp file for ASR tests.
Future<String> asrSamplePath() async {
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/connection_test.m4a');
  if (!await f.exists() || await f.length() == 0) {
    final data = await rootBundle.load('assets/asr/connection_test.m4a');
    await f.writeAsBytes(data.buffer.asUint8List(), flush: true);
  }
  return f.path;
}

/// One entry point for every 测试连接 button: never throws, never hangs the
/// button in its busy state.
Future<ConnectionTestResult> runConnectionTest(ModelApi api, ModelProvider p, String model, {required bool asr}) async {
  try {
    final sample = asr ? await asrSamplePath() : null;
    return await api.test(p, model, asr: asr, asrSamplePath: sample);
  } catch (e) {
    return ConnectionTestResult(ok: false, title: '测试没能完成', detail: '$e');
  }
}

/// The card under every 测试连接 button.
class TestResultCard extends StatelessWidget {
  const TestResultCard({super.key, required this.result});
  final ConnectionTestResult result;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = result.ok ? scheme.primary : scheme.error;
    return Container(
      key: const Key('test-result'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: result.ok ? scheme.primaryContainer.withValues(alpha: 0.55) : scheme.errorContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(result.ok ? Icons.check_circle_rounded : Icons.error_outline_rounded, size: 18, color: fg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  result.title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(color: fg, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SelectableText(result.detail, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

class KindTag extends StatelessWidget {
  const KindTag({super.key, required this.asr});
  final bool asr;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: asr ? scheme.tertiaryContainer : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        asr ? '识别' : '对话',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: asr ? scheme.onTertiaryContainer : scheme.onSurfaceVariant,
            ),
      ),
    );
  }
}

/// Bottom sheet listing fetched model ids with search + multi-select.
Future<List<String>?> showModelPickerSheet(
  BuildContext context, {
  required List<String> fetched,
  required List<String> already,
}) {
  final selected = {...already.where(fetched.contains)};
  var query = '';
  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final shown = fetched.where((m) => m.toLowerCase().contains(query.toLowerCase())).toList();
        return SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.8,
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('拉取到 ${fetched.length} 个模型', style: Theme.of(ctx).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text('勾选你要用的模型，加入这个服务商的模型列表。', style: Theme.of(ctx).textTheme.bodySmall),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('model-search'),
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: '搜索模型'),
                  onChanged: (v) => setLocal(() => query = v),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final m = shown[i];
                      return CheckboxListTile(
                        key: Key('pick-$m'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: selected.contains(m),
                        title: Text(m),
                        secondary: KindTag(asr: looksLikeAsrModel(m)),
                        onChanged: (v) => setLocal(() => v == true ? selected.add(m) : selected.remove(m)),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                PillButton(
                  key: const Key('btn-add-picked'),
                  label: '加入所选（${selected.length}）',
                  expand: true,
                  onPressed: () => Navigator.pop(ctx, selected.toList()),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<String?> showManualModelDialog(BuildContext context) async {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('手动添加模型'),
      content: TextField(
        key: const Key('field-manual-model'),
        controller: c,
        autofocus: true,
        decoration: const InputDecoration(hintText: '例如 qwen3.8-flash'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        FilledButton(
          key: const Key('btn-manual-ok'),
          onPressed: () => Navigator.pop(ctx, c.text.trim()),
          child: const Text('添加'),
        ),
      ],
    ),
  );
}

class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle});
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleIconBtn(
            key: const Key('btn-back'),
            icon: Icons.arrow_back_rounded,
            size: 40,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.headlineSmall),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

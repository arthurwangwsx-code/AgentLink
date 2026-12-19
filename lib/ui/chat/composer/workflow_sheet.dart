import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../files/catalog.dart' show tr;

class PromptRecipe {
  final String source;
  PromptRecipe(this.source);
  static final _variable = RegExp(r'\{\{([^{}\r\n]{1,40})\}\}');
  List<String> get fields =>
      _variable.allMatches(source).map((m) => m[1]!).toSet().toList();
  List<String> render(Map<String, String> values) {
    final parts = source.split(RegExp(r'^---[ \t]*\r?$', multiLine: true));
    if (parts.length > 8 ||
        parts.any((e) => e.trim().isEmpty) ||
        fields.any((k) => values[k]?.trim().isNotEmpty != true)) {
      throw const FormatException();
    }
    return parts
        .map((e) => e.trim().replaceAllMapped(_variable, (m) => values[m[1]!]!))
        .toList();
  }
}

typedef StepChoice = ({List<String> prompts, bool run});
Future<StepChoice?> chooseRecipe(
  BuildContext context,
  SharedPreferences prefs,
  bool runnable,
) async {
  const key = 'agentlink.recipes.v2';
  final old = prefs.getString('agentlink.workflow.v1');
  final saved =
      prefs.getStringList(key) ?? [if (old != null && old.isNotEmpty) old];
  Future<bool> save(List<String> next) async {
    if (!await prefs.setStringList(key, next)) return false;
    if (old != null) await prefs.remove('agentlink.workflow.v1');
    return true;
  }

  var source = saved.firstOrNull ?? '';
  var index = saved.isEmpty ? -1 : 0;
  String? error;
  final selected = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(tr(ctx, '本机工作流', 'Local workflows')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButton<int>(
                isExpanded: true,
                value: index,
                items: [
                  DropdownMenuItem(
                    value: -1,
                    child: Text(tr(ctx, '新建', 'New')),
                  ),
                  for (var i = 0; i < saved.length; i++)
                    DropdownMenuItem(
                      value: i,
                      child: Text(
                        saved[i].split('\n').first,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => set(() {
                  index = v!;
                  source = index < 0 ? '' : saved[index];
                  error = null;
                }),
              ),
              TextFormField(
                key: ValueKey(index),
                initialValue: source,
                maxLines: 6,
                maxLength: 4000,
                onChanged: (v) => source = v,
                decoration: InputDecoration(
                  errorText: error,
                  helperMaxLines: 6,
                  helperText: tr(
                    ctx,
                    '主机间共用，请勿保存密钥。独立一行 --- 分隔最多 8 步。用 {{参数}} 留空，运行时填写。',
                    'Shared across hosts. No secrets. Separate up to 8 steps with --- on its own line. Use {{input}} for parameters.',
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (index >= 0)
            TextButton(
              onPressed: () async {
                final next = [...saved]..removeAt(index);
                if (await save(next) && ctx.mounted) {
                  Navigator.pop(ctx);
                }
              },
              child: Text(tr(ctx, '删除', 'Delete')),
            ),
          FilledButton(
            onPressed: () async {
              final recipe = PromptRecipe(source.trim());
              try {
                recipe.render({for (final k in recipe.fields) k: 'x'});
              } on FormatException {
                set(
                  () => error = tr(
                    ctx,
                    '请填写 1 至 8 个非空步骤',
                    'Enter 1–8 nonempty steps',
                  ),
                );
                return;
              }
              final next = [...saved];
              if (index < 0) {
                next.add(recipe.source);
              } else {
                next[index] = recipe.source;
              }
              if (await save(next) && ctx.mounted) {
                Navigator.pop(ctx, recipe.source);
              }
            },
            child: Text(tr(ctx, '保存并预览', 'Save & preview')),
          ),
        ],
      ),
    ),
  );
  if (selected == null || !context.mounted) return null;
  final recipe = PromptRecipe(selected);
  final values = <String, String>{};
  return showDialog<StepChoice>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final ready = recipe.fields.every(
          (k) => values[k]?.trim().isNotEmpty == true,
        );
        final steps = ready ? recipe.render(values) : <String>[];
        return AlertDialog(
          title: Text(tr(ctx, '确认步骤', 'Review steps')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final key in recipe.fields)
                  TextField(
                    decoration: InputDecoration(labelText: key),
                    maxLength: 500,
                    onChanged: (v) => set(() => values[key] = v),
                  ),
                for (final (i, p) in steps.indexed) Text('${i + 1}. $p\n'),
                if (runnable)
                  Text(
                    tr(
                      ctx,
                      '连续发送会消耗额度。离开对话、断线或输入新内容会停止后续步骤。',
                      'Each turn uses quota. Leaving, disconnecting or typing stops subsequent steps.',
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: ready
                  ? () => Navigator.pop(ctx, (prompts: steps, run: false))
                  : null,
              child: Text(tr(ctx, '插入草稿', 'Insert draft')),
            ),
            if (runnable)
              FilledButton(
                onPressed: ready
                    ? () => Navigator.pop(ctx, (prompts: steps, run: true))
                    : null,
                child: Text(tr(ctx, '按顺序发送', 'Send in order')),
              ),
          ],
        );
      },
    ),
  );
}

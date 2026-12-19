import 'package:flutter/material.dart';

import '../../../runtime/local_catalog.dart';
import '../../../transport/http_ws/gateway_transport.dart';
import 'local_controls.dart';

const providers = {
  'OpenAI': 'https://api.openai.com/v1',
  'Anthropic': 'https://api.anthropic.com/v1',
  'Gemini': 'https://generativelanguage.googleapis.com/v1beta/openai',
  'DeepSeek': 'https://api.deepseek.com/v1',
  'OpenRouter': 'https://openrouter.ai/api/v1',
  'Ollama': '',
  'LM Studio': '',
  'Custom': '',
};

class ChannelEditor extends StatefulWidget {
  final LocalCatalog catalog;
  final ModelChannelProfile? old;
  final List<ModelChannelProfile> channels;
  const ChannelEditor(this.catalog, this.channels, this.old, {super.key});
  @override
  State<ChannelEditor> createState() => _Editor();
}

class _Editor extends State<ChannelEditor> {
  final gateway = DirectGatewayClient();
  final name = TextEditingController(),
      url = TextEditingController(),
      key = TextEditingController(),
      model = TextEditingController(),
      window = TextEditingController();
  final selected = <String>{};
  List<String> results = [];
  String? service, error;
  String query = '';
  bool explicitCache = false, busy = false, vision = true, bearer = false;
  var protocol = GatewayProtocol.openAiChat;
  String t(String zh, String en) => localText(context, zh, en);
  @override
  void initState() {
    super.initState();
    final old = widget.old;
    window.text = (old?.contextWindow ?? 128000).toString();
    if (old == null) return;
    service = old.name;
    name.text = old.name;
    url.text = old.baseUrl;
    selected.addAll(old.modelIds);
    vision = old.supportsVision;
    explicitCache = old.explicitCache;
    protocol = old.protocol;
    bearer = old.bearer;
  }

  @override
  void dispose() {
    for (final c in [name, url, key, model, window]) {
      c.dispose();
    }
    gateway.dispose();
    super.dispose();
  }

  bool taken(String s) => widget.channels.any(
    (c) => c.id != widget.old?.id && c.name.toLowerCase() == s.toLowerCase(),
  );
  void preset(String p) => setState(() {
    service = p == 'Custom' ? t('自定义渠道', 'Custom channel') : p;
    name.text = service!;
    for (int i = 2; taken(name.text); i++) {
      name.text = '$service $i';
    }
    protocol = p == 'Anthropic'
        ? GatewayProtocol.anthropicMessages
        : p == 'OpenAI'
        ? GatewayProtocol.responses
        : GatewayProtocol.openAiChat;
    url.text = providers[p]!;
  });
  Future<void> submit(bool fetch) async {
    final old = widget.old;
    final ids = {
      ...selected,
      if (model.text.trim().isNotEmpty) model.text.trim(),
    };
    final size = int.tryParse(window.text);
    if (!fetch &&
        (name.text.trim().isEmpty ||
            taken(name.text.trim()) ||
            ids.isEmpty ||
            ids.any((m) => m.contains(RegExp(r'[,\s]'))) ||
            size == null ||
            size < 1024)) {
      setState(
        () => error = t(
          '请填写唯一名称、有效模型 ID 和上下文长度（至少 1024）',
          'Use a unique name, valid model IDs and context ≥ 1024',
        ),
      );
      return;
    }
    final draft = ModelChannelProfile(
      id: old?.id ?? 'ch${DateTime.now().microsecondsSinceEpoch}',
      name: name.text.trim(),
      baseUrl: url.text.trim(),
      protocol: protocol,
      modelIds: ids.toList(),
      contextWindow: size ?? 128000,
      supportsVision: vision,
      explicitCache: explicitCache && protocol != GatewayProtocol.openAiChat,
      bearer: protocol == GatewayProtocol.anthropicMessages && bearer,
      supportsReasoning: old?.supportsReasoning ?? false,
    );
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final secret = key.text.trim().isEmpty && old != null
          ? await widget.catalog.key(old.id)
          : key.text.trim();
      draft.endpoint('models', secret);
      if (fetch) {
        results = (await gateway.fetchModels(
          channel: draft,
          apiKey: secret,
        )).toSet().toList();
        if (results.isEmpty && mounted) {
          error = t('未返回模型，请手动添加', 'No models returned. Add manually.');
        }
      } else {
        await widget.catalog.save(
          draft,
          secret,
          keepSecret: old != null && key.text.trim().isEmpty,
        );
        final pref = await widget.catalog.preferred();
        if (pref.length != 3 || pref.first.isEmpty) {
          await widget.catalog.prefer(
            draft.id,
            ids.first,
            pref.length == 3 ? pref.last : 'general',
          );
        }
        if (mounted) Navigator.pop(context, true);
      }
    } catch (_) {
      if (mounted) {
        error = fetch
            ? t('请检查地址和密钥，或手动添加模型', 'Check URL and key or add models manually')
            : t('无法保存，请检查地址、密钥和安全存储', 'Check URL, key and secure storage');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final old = widget.old;
    final editable =
        old == null && url.text.isEmpty ||
        old == null &&
            [
              'Ollama',
              'LM Studio',
              t('自定义渠道', 'Custom channel'),
            ].contains(service);
    Widget field(
      String id,
      String label,
      TextEditingController c, {
      bool secure = false,
      String? hint,
      Widget? suffix,
    }) => TextField(
      key: Key('local-$id'),
      controller: c,
      autocorrect: false,
      enableSuggestions: false,
      obscureText: secure,
      onChanged: id == 'baseUrl'
          ? (_) {
              key.clear();
              setState(() {
                results = [];
                selected.clear();
              });
            }
          : null,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        suffixIcon: suffix,
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(service ?? t('选择模型服务', 'Choose provider'))),
      body: SafeArea(
        child: service == null
            ? ListView(
                children: [
                  for (final e in providers.entries)
                    ListTile(
                      key: Key('provider-${e.key}'),
                      title: Text(
                        e.key == 'Custom'
                            ? t('自定义 / 兼容服务', 'Custom / compatible API')
                            : e.key,
                      ),
                      subtitle: Text(
                        e.value.isEmpty
                            ? t('填写服务地址', 'Enter server URL')
                            : Uri.parse(e.value).host,
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => preset(e.key),
                    ),
                ],
              )
            : AbsorbPointer(
                absorbing: busy,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 18,
                    children: [
                      field('name', t('渠道名称', 'Channel name'), name),
                      if (editable)
                        field(
                          'baseUrl',
                          t('服务地址', 'Base URL'),
                          url,
                          hint: 'http://192.168.1.2:11434/v1',
                        )
                      else
                        Text(url.text),
                      field(
                        'apiKey',
                        old == null
                            ? 'API Key / Token'
                            : t('密钥 · 留空保留原值', 'Key · leave blank to keep'),
                        key,
                        secure: true,
                      ),
                      Text(
                        t(
                          '仅使用 HTTPS，局域网 HTTP 仅支持无密钥连接。修改服务地址请新建渠道。',
                          'Use HTTPS or keyless LAN HTTP. Create a new channel for a different URL.',
                        ),
                      ),
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: Text(t('高级设置', 'Advanced')),
                        subtitle: Text(protocol.wireName),
                        initiallyExpanded: editable,
                        children: [
                          DropdownButtonFormField<GatewayProtocol>(
                            initialValue: protocol,
                            decoration: InputDecoration(
                              labelText: t('接口协议', 'API protocol'),
                            ),
                            isExpanded: true,
                            items: [
                              for (final p in GatewayProtocol.values)
                                if (p != GatewayProtocol.openClawWs)
                                  DropdownMenuItem(
                                    value: p,
                                    child: Text(switch (p) {
                                      GatewayProtocol.openAiChat =>
                                        'OpenAI Chat Completions',
                                      GatewayProtocol.responses =>
                                        'OpenAI Responses',
                                      _ => 'Anthropic Messages',
                                    }),
                                  ),
                            ],
                            onChanged: old != null
                                ? null
                                : (p) => setState(() {
                                    protocol = p!;
                                    explicitCache = false;
                                    results = [];
                                  }),
                          ),
                          const SizedBox(height: 18),
                          field('window', t('上下文长度', 'Context tokens'), window),
                          if (protocol == GatewayProtocol.anthropicMessages ||
                              protocol == GatewayProtocol.responses)
                            SwitchListTile(
                              title: Text(
                                protocol == GatewayProtocol.anthropicMessages
                                    ? t('短期提示缓存', 'Short prompt cache')
                                    : t(
                                        '延长提示缓存到 24 小时',
                                        '24-hour prompt caching',
                                      ),
                              ),
                              subtitle: Text(
                                t(
                                  '仅在服务支持时开启，可能增加写入费用或数据留存。',
                                  'Requires provider support. May increase cost or retention.',
                                ),
                              ),
                              value: explicitCache,
                              onChanged: (v) =>
                                  setState(() => explicitCache = v),
                            ),
                          if (protocol == GatewayProtocol.anthropicMessages)
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Bearer Token'),
                              value: bearer,
                              onChanged: (v) => setState(() => bearer = v),
                            ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(t('允许图片输入', 'Allow images')),
                            value: vision,
                            onChanged: (v) => setState(() => vision = v),
                          ),
                        ],
                      ),
                      Text(
                        t(
                          '模型 · 首次保存将使用第一个模型',
                          'Models · first model becomes initial default',
                        ),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      OutlinedButton.icon(
                        onPressed: () => submit(true),
                        icon: const Icon(Icons.cloud_download_outlined),
                        label: Text(t('连接并获取模型', 'Connect and list models')),
                      ),
                      if (results.isNotEmpty) ...[
                        TextField(
                          decoration: InputDecoration(
                            labelText: t('搜索模型', 'Search models'),
                          ),
                          onChanged: (v) =>
                              setState(() => query = v.toLowerCase()),
                        ),
                        SizedBox(
                          height: 210,
                          child: ListView(
                            children: [
                              for (final m in results)
                                if (m.toLowerCase().contains(query))
                                  CheckboxListTile(
                                    title: Text(m),
                                    value: selected.contains(m),
                                    onChanged: (v) => setState(() {
                                      if (!selected.remove(m)) selected.add(m);
                                    }),
                                  ),
                            ],
                          ),
                        ),
                      ],
                      if (selected.isNotEmpty)
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final m in selected)
                              InputChip(
                                label: Text(m),
                                onDeleted: () =>
                                    setState(() => selected.remove(m)),
                              ),
                          ],
                        ),
                      field(
                        'models',
                        t('手动添加模型 ID', 'Add model ID'),
                        model,
                        suffix: IconButton(
                          icon: const Icon(Icons.add),
                          onPressed: () => setState(() {
                            if (model.text.trim().isNotEmpty) {
                              selected.add(model.text.trim());
                            }
                            model.clear();
                          }),
                        ),
                      ),
                      if (error != null)
                        Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      if (busy) const LinearProgressIndicator(),
                      FilledButton(
                        key: const Key('local-save'),
                        onPressed: () => submit(false),
                        child: Text(t('保存渠道', 'Save channel')),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

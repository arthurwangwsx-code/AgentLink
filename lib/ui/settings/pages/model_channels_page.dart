import 'package:adaptive_ui/surfaces.dart';
import 'legacy_keys.dart';
import 'channel_editor.dart';
import 'remote_environment_page.dart';

import 'package:http/http.dart' as http;

import '../../../runtime/model_provider.dart';

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/chat_controller.dart';
import '../../../state/connection_controller.dart';
import '../../../runtime/local_catalog.dart';
import '../../../transport/http_ws/gateway_transport.dart';
import 'local_controls.dart';

/// Manages direct LLM Provider / Gateway Channels (OpenAI, Anthropic, OpenClaw)
/// with live `/models` discovery.
class ModelChannelsPage extends StatefulWidget {
  final ConnectionController connection;

  final String? assistantId;
  final ChatController chat;
  final TextEditingController? input;
  final VoidCallback? clearInput;
  const ModelChannelsPage({
    super.key,
    required this.connection,
    required this.chat,
    this.assistantId,
    this.input,
    this.clearInput,
  });

  @override
  State<ModelChannelsPage> createState() => _ModelChannelsPageState();
}

class _ModelChannelsPageState extends State<ModelChannelsPage> {
  LocalCatalog get catalog => widget.chat.catalog;
  String tr(String zh, String en) =>
      Localizations.localeOf(context).languageCode == 'zh' ? zh : en;
  String? warning;
  Set<String> disabled = {};
  String? favorite;
  Future<void> testModel(ModelChannelProfile channel) async {
    if (!await confirmLocal(
      context,
      tr(
        '向 ${channel.baseUrl} 的 ${channel.modelIds.first} 发送一条测试消息？可能产生费用。',
        'Send a test to ${channel.modelIds.first} at ${channel.baseUrl}? Usage charges may apply.',
      ),
    )) {
      return;
    }
    final client = http.Client();
    try {
      final provider = ModelProvider(
        channel,
        await catalog.key(channel.id),
        client,
      );
      await provider.complete(
        [
          {'role': 'user', 'content': 'Reply OK'},
        ],
        'Reply briefly',
        channel.modelIds.first,
        [],
        (_) {},
        (_) {},
      );
      tested.add(channel.id);
      if (mounted) setState(() => warning = tr('模型测试成功', 'Model test passed'));
    } catch (e) {
      if (mounted) {
        setState(
          () => warning = e is ModelFailure
              ? e.message
              : tr('测试失败，请检查网络和协议', 'Check endpoint and protocol'),
        );
      }
    } finally {
      client.close();
    }
  }

  List<Assistant> assistants = LocalCatalog.defaults;
  late String selected =
      widget.assistantId ??
      widget.chat.activeConversation?.assistantId ??
      'general';
  String? defaultModel;
  final tested = <String>{};
  final List<ModelChannelProfile> _channels = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await catalog.channels();
      assistants = await catalog.assistants();
      disabled = await catalog.disabled();
      final pref = await catalog.preferred();
      if (pref.length == 3) {
        favorite = pref[0];
        defaultModel = pref[1];
        if (_loading && !widget.chat.local && widget.assistantId == null) {
          selected = pref[2];
        }
        list.sort(
          (a, b) => a.id == b.id
              ? 0
              : a.id == favorite
              ? -1
              : b.id == favorite
              ? 1
              : 0,
        );
      }
      if (!assistants.any((a) => a.id == selected)) selected = 'general';
      _channels
        ..clear()
        ..addAll(list);
    } catch (_) {
      warning = tr('无法读取渠道', 'Unable to load channels');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _addChannelDialog([ModelChannelProfile? old]) async {
    if (await Navigator.push<bool>(
              context,
              MaterialPageRoute(
                builder: (_) => ChannelEditor(catalog, _channels, old),
              ),
            ) ==
            true &&
        mounted) {
      tested.remove(old?.id);
      warning = null;
      await _load();
    }
  }

  Future<void> pickDefault() async {
    final choices = await catalog.choices();
    if (!mounted) return;
    final choice = await adaptiveSheet<(ModelChannelProfile, String)>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            if (choices.isEmpty)
              ListTile(title: Text(tr('请先启用渠道', 'Enable a channel first'))),
            for (final v in choices)
              ListTile(
                title: Text(v.$2),
                subtitle: Text(v.$1.name),
                selected: v.$1.id == favorite && v.$2 == defaultModel,
                onTap: () => Navigator.pop(c, v),
              ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    final pref = await catalog.preferred();
    await catalog.prefer(
      choice.$1.id,
      choice.$2,
      pref.length == 3 ? pref.last : 'general',
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.modelChannelsTitle),
        actions: [
          if (_channels.isNotEmpty)
            IconButton(
              key: const Key('local-new'),
              tooltip: l10n.addModelChannelAction,
              icon: const Icon(Icons.add_rounded),
              onPressed: _addChannelDialog,
            ),
        ],
      ),
      body: Column(
        children: [
          if (warning != null) Text(warning!),
          if (legacyKeys(widget.connection).isNotEmpty)
            ListTile(
              leading: const Icon(Icons.key),
              title: Text(tr('迁移旧环境变量中的模型密钥', 'Move legacy model keys')),
              onTap: () async {
                final item = await adaptiveSheet<LegacyKey>(
                  context: context,
                  showDragHandle: true,
                  builder: (c) => SafeArea(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final v in legacyKeys(widget.connection))
                          ListTile(
                            title: Text(v.source),
                            subtitle: Text(v.variable),
                            onTap: () => Navigator.pop(c, v),
                          ),
                      ],
                    ),
                  ),
                );
                if (item == null || !context.mounted) return;
                try {
                  await migrateKey(context, catalog, item, _channels);
                  await _load();
                } catch (_) {
                  if (mounted) {
                    setState(
                      () => warning = tr(
                        '迁移未完成，请检查已有密钥和存储',
                        'Migration incomplete. Check existing key and storage.',
                      ),
                    );
                  }
                }
              },
            ),
          if (_channels.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.star_border),
              title: Text(tr('全局默认模型', 'Global default model')),
              subtitle: Text(
                _channels.any(
                      (c) =>
                          c.id == favorite &&
                          !disabled.contains(c.id) &&
                          c.modelIds.contains(defaultModel),
                    )
                    ? defaultModel!
                    : tr('请选择可用模型', 'Select available model'),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: pickDefault,
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _channels.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            l10n.noModelChannelsYet,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            key: const Key("local-new"),
                            onPressed: _addChannelDialog,
                            icon: const Icon(Icons.add_rounded),
                            label: Text(l10n.addModelChannelAction),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(14),
                    itemCount: _channels.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, index) {
                      final ch = _channels[index];
                      return Card(
                        margin: EdgeInsets.zero,
                        elevation: 0,
                        color: colors.surfaceContainerLow,
                        child: ListTile(
                          leading: Icon(
                            disabled.contains(ch.id)
                                ? Icons.pause_circle_outline
                                : favorite == ch.id
                                ? Icons.star_rounded
                                : Icons.cloud_outlined,
                            color: colors.primary,
                          ),
                          title: Text(
                            ch.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${disabled.contains(ch.id)
                                ? tr("停用", "Disabled")
                                : tested.contains(ch.id)
                                ? tr("已验证", "Verified")
                                : tr("未验证", "Untested")} · ${ch.modelIds.length} ${tr("个模型", "models")} · ${assistants.where((a) => a.binding?.$1 == ch.id).length} Agent · ${ch.baseUrl}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap:
                              disabled.contains(ch.id) ||
                                  ch.protocol == GatewayProtocol.openClawWs
                              ? null
                              : () async {
                                  if (ch.modelIds.isEmpty) {
                                    await _addChannelDialog(ch);
                                    return;
                                  }
                                  final assistant = assistants.firstWhere(
                                    (a) => a.id == selected,
                                  );
                                  await chooseLocalModel(
                                    context,
                                    widget.chat,
                                    ch,
                                    assistant.localized(
                                      Localizations.localeOf(context)
                                              .languageCode ==
                                          "zh",
                                    ),
                                    widget.input,
                                    widget.clearInput,
                                  );
                                },
                          trailing: PopupMenuButton<String>(
                            onSelected: (v) async {
                              if (v == 'remote') {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => RemoteEnvironmentPage(
                                      widget.connection,
                                      catalog,
                                      channelId: ch.id,
                                    ),
                                  ),
                                );
                                return;
                              }
                              if (v == 'test') {
                                await testModel(ch);
                                return;
                              }
                              if (v == 'toggle' ||
                                  v == 'delete' ||
                                  v == 'edit') {
                                if (widget.chat.conversations.values.any(
                                  (c) =>
                                      c.channelId == ch.id &&
                                      widget.chat.isConversationRunning(c.id),
                                )) {
                                  setState(
                                    () => warning = tr(
                                      '请先停止该渠道的任务',
                                      'Stop active turns first',
                                    ),
                                  );
                                  return;
                                }
                              }
                              if (v == 'toggle') {
                                await catalog.toggle(ch.id);
                                await _load();
                                return;
                              }
                              if (v == 'edit') {
                                await _addChannelDialog(ch);
                              } else if (v == 'delete') {
                                if (await confirmLocal(
                                  context,
                                  tr(
                                    '删除渠道和 Key？引用它的助手需要重选模型。历史和远程副本会保留。',
                                    'Delete channel and key? Rebind affected agents. History and remote copies remain.',
                                  ),
                                )) {
                                  await catalog.delete(ch.id);
                                  await _load();
                                }
                              }
                            },
                            itemBuilder: (_) => [
                              if (!disabled.contains(ch.id) &&
                                  ch.modelIds.isNotEmpty)
                                PopupMenuItem(
                                  value: 'remote',
                                  child: Text(
                                    tr('应用到远程 Agent', 'Apply to remote Agent'),
                                  ),
                                ),
                              if (ch.protocol != GatewayProtocol.openClawWs &&
                                  ch.modelIds.isNotEmpty &&
                                  !disabled.contains(ch.id))
                                PopupMenuItem(
                                  value: 'test',
                                  child: Text(tr('测试首个模型', 'Test first model')),
                                ),
                              PopupMenuItem(
                                value: 'toggle',
                                child: Text(
                                  disabled.contains(ch.id)
                                      ? tr('启用', 'Enable')
                                      : tr('停用', 'Disable'),
                                ),
                              ),
                              if (ch.protocol != GatewayProtocol.openClawWs)
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text(tr('编辑', 'Edit')),
                                ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(tr('删除', 'Delete')),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

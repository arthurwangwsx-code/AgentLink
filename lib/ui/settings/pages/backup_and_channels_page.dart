import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../domain/chat_models.dart';
import '../../../domain/host_profile.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/chat_controller.dart';
import '../../../state/connection_controller.dart';
import '../../../storage/encrypted_backup.dart';
import '../../../transport/http_ws/gateway_transport.dart';

/// Export & restore passphrase-encrypted `.acfbak` cross-device backups.
class EncryptedBackupPage extends StatefulWidget {
  final ConnectionController connection;
  final ChatController chat;

  const EncryptedBackupPage({
    super.key,
    required this.connection,
    required this.chat,
  });

  @override
  State<EncryptedBackupPage> createState() => _EncryptedBackupPageState();
}

class _EncryptedBackupPageState extends State<EncryptedBackupPage> {
  final _passphrase = TextEditingController();
  bool _busy = false;
  String? _statusMessage;

  @override
  void dispose() {
    _passphrase.dispose();
    super.dispose();
  }

  Future<void> _exportBackup() async {
    final l10n = AppLocalizations.of(context);
    final pass = _passphrase.text;
    if (pass.length < 6) {
      setState(() => _statusMessage = l10n.backupPassphraseMinHint);
      return;
    }
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final payload = <String, dynamic>{
        'hosts': widget.connection.savedHosts.values
            .map((h) => h.toJson())
            .toList(),
        'chats': widget.chat.conversations.map(
          (k, v) => MapEntry(k, v.toJson()),
        ),
        'exportedAt': DateTime.now().millisecondsSinceEpoch,
      };
      final encrypted = await EncryptedBackupCodec.encrypt(
        payload: payload,
        passphrase: pass,
      );
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/agent-chat-backup-${DateTime.now().millisecondsSinceEpoch}.acfbak',
      );
      await file.writeAsString(encrypted);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/octet-stream')],
          title: 'AgentLink Encrypted Backup',
        ),
      );
      if (mounted) {
        setState(() => _statusMessage = l10n.backupExportSuccess);
      }
    } catch (e) {
      if (mounted) setState(() => _statusMessage = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importBackup() async {
    final l10n = AppLocalizations.of(context);
    final pass = _passphrase.text;
    if (pass.isEmpty) {
      setState(() => _statusMessage = l10n.backupPassphraseMinHint);
      return;
    }
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final picked = await FilePicker.pickFiles();
      if (picked.isEmpty) {
        setState(() => _busy = false);
        return;
      }
      final bytes = await picked.first.xFile.readAsBytes();
      final decoded = await EncryptedBackupCodec.decrypt(
        rawArchive: utf8.decode(bytes),
        passphrase: pass,
      );
      final hosts = (decoded['hosts'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(HostProfile.fromJson);
      for (final h in hosts) {
        widget.connection.savedHosts.putIfAbsent(h.hostKey, () => h);
      }
      await widget.connection.prefs.saveHosts(
        widget.connection.savedHosts.values,
      );
      final chats = decoded['chats'] as Map<String, dynamic>? ?? const {};
      var importedCount = 0;
      for (final entry in chats.entries) {
        if (!widget.chat.conversations.containsKey(entry.key) &&
            entry.value is Map<String, dynamic>) {
          widget.chat.conversations[entry.key] = ConversationRecord.fromJson(
            entry.key,
            entry.value as Map<String, dynamic>,
          );
          importedCount++;
        }
      }
      widget.chat.persistNow();
      widget.chat.notifyListeners();
      widget.connection.notifyListeners();
      if (mounted) {
        setState(
          () => _statusMessage = l10n.backupImportSuccess(importedCount),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _statusMessage = l10n.backupImportFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.encryptedBackupTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            l10n.encryptedBackupDesc,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: colors.onSurfaceVariant, height: 1.45),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('backupPassphraseInput'),
            controller: _passphrase,
            obscureText: true,
            decoration: InputDecoration(labelText: l10n.backupPassphraseLabel),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _exportBackup,
                  icon: const Icon(Icons.lock_outline_rounded, size: 18),
                  label: Text(l10n.exportEncryptedAction),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _busy ? null : _importBackup,
                  icon: const Icon(Icons.lock_open_rounded, size: 18),
                  label: Text(l10n.importEncryptedAction),
                ),
              ),
            ],
          ),
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
          if (_statusMessage != null) ...[
            const SizedBox(height: 12),
            Text(_statusMessage!, style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}

/// Manages direct LLM Provider / Gateway Channels (OpenAI, Anthropic, OpenClaw)
/// with live `/models` discovery.
class ModelChannelsPage extends StatefulWidget {
  final ConnectionController connection;

  const ModelChannelsPage({super.key, required this.connection});

  @override
  State<ModelChannelsPage> createState() => _ModelChannelsPageState();
}

class _ModelChannelsPageState extends State<ModelChannelsPage> {
  static const _channelsKey = 'directModelChannelsV1';
  final _gateway = DirectGatewayClient();
  final List<ModelChannelProfile> _channels = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_channelsKey) ?? const [];
      _channels
        ..clear()
        ..addAll(
          list.map((s) {
            try {
              return ModelChannelProfile.fromJson(
                jsonDecode(s) as Map<String, dynamic>,
              );
            } catch (_) {
              return null;
            }
          }).whereType<ModelChannelProfile>(),
        );
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _channelsKey,
      _channels.map((c) => jsonEncode(c.toJson())).toList(),
    );
  }

  Future<void> _addChannelDialog() async {
    final l10n = AppLocalizations.of(context);
    final name = TextEditingController();
    final baseUrl = TextEditingController(text: 'https://api.openai.com/v1');
    final apiKey = TextEditingController();
    final models = TextEditingController();
    var protocol = GatewayProtocol.openAiChat;
    var fetching = false;

    final result = await showModalBottomSheet<(ModelChannelProfile, String)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            MediaQuery.viewInsetsOf(ctx).bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.addModelChannelAction,
                  style: Theme.of(ctx).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                SegmentedButton<GatewayProtocol>(
                  segments: const [
                    ButtonSegment(
                      value: GatewayProtocol.openAiChat,
                      label: Text('OpenAI'),
                    ),
                    ButtonSegment(
                      value: GatewayProtocol.anthropicMessages,
                      label: Text('Anthropic'),
                    ),
                    ButtonSegment(
                      value: GatewayProtocol.openClawWs,
                      label: Text('OpenClaw'),
                    ),
                  ],
                  selected: {protocol},
                  onSelectionChanged: (s) => setLocal(() {
                    protocol = s.first;
                    if (protocol == GatewayProtocol.anthropicMessages) {
                      baseUrl.text = 'https://api.anthropic.com/v1';
                    }
                  }),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: name,
                  decoration: InputDecoration(labelText: l10n.channelNameLabel),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: baseUrl,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: 'Base URL'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: apiKey,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'API Key / Token',
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: fetching || apiKey.text.trim().isEmpty
                      ? null
                      : () async {
                          setLocal(() => fetching = true);
                          try {
                            final draft = ModelChannelProfile(
                              id: 'tmp',
                              name: name.text.trim(),
                              protocol: protocol,
                              baseUrl: baseUrl.text.trim(),
                            );
                            final fetched = await _gateway.fetchModels(
                              channel: draft,
                              apiKey: apiKey.text.trim(),
                            );
                            if (fetched.isNotEmpty) {
                              models.text = fetched.take(12).join(', ');
                            }
                          } catch (_) {}
                          setLocal(() => fetching = false);
                        },
                  icon: fetching
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_download_outlined, size: 18),
                  label: Text(l10n.fetchModelsAction),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: models,
                  decoration: InputDecoration(
                    labelText: l10n.channelModelsCsvLabel,
                    hintText: 'gpt-5, claude-sonnet-4-5',
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () {
                    final url = baseUrl.text.trim();
                    if (!ModelChannelProfile.isValidBaseUrl(url)) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l10n.channelHttpsRequired)),
                      );
                      return;
                    }
                    final parsedModels = models.text
                        .split(',')
                        .map((m) => m.trim())
                        .where((m) => m.isNotEmpty)
                        .toList();
                    final profile = ModelChannelProfile(
                      id: 'ch_${DateTime.now().microsecondsSinceEpoch}',
                      name: name.text.trim().isEmpty ? url : name.text.trim(),
                      protocol: protocol,
                      baseUrl: url,
                      modelIds: parsedModels,
                    );
                    Navigator.pop(ctx, (profile, apiKey.text.trim()));
                  },
                  child: Text(l10n.saveAction),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    name.dispose();
    baseUrl.dispose();
    apiKey.dispose();
    models.dispose();
    if (result != null) {
      final (profile, key) = result;
      if (key.isNotEmpty) {
        final saved = await widget.connection.secureCredentials.save(
          'channel:${profile.id}',
          AuthCredential.password(key),
        );
        if (!saved) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10n.channelSecureStorageError)),
            );
          }
          return;
        }
      }
      _channels.add(profile);
      await _persist();
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    _gateway.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.modelChannelsTitle),
        actions: [
          IconButton(
            tooltip: l10n.addModelChannelAction,
            icon: const Icon(Icons.add_rounded),
            onPressed: _addChannelDialog,
          ),
        ],
      ),
      body: _loading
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
                    leading: Icon(Icons.cloud_outlined, color: colors.primary),
                    title: Text(
                      ch.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${ch.protocol.wireName} · ${ch.modelIds.length} models · ${ch.baseUrl}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        color: colors.error,
                        size: 20,
                      ),
                      onPressed: () async {
                        _channels.removeAt(index);
                        await _persist();
                        await widget.connection.secureCredentials.delete(
                          'channel:${ch.id}',
                        );
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                );
              },
            ),
    );
  }
}

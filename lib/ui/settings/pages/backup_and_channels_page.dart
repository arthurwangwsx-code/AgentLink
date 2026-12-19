import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../domain/chat_models.dart';
import '../../../domain/host_profile.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/chat_controller.dart';
import '../../../state/connection_controller.dart';
import '../../../storage/encrypted_backup.dart';

export 'model_channels_page.dart';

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

  bool includeChats = false;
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
      final deck = <String, String>{};
      for (final host in widget.connection.savedHosts.keys) {
        final id = 'deck1_${base64Url.encode(utf8.encode(host))}';
        for (final key in [id, 'layout_$id']) {
          final raw = await const FlutterSecureStorage().read(key: key);
          if (raw != null) deck[key] = raw;
        }
      }
      final payload = <String, dynamic>{
        'workstationVersion': 1,
        'terminalDeck': deck,
        'hosts': widget.connection.savedHosts.values
            .map((h) => h.toJson())
            .toList(),
        if (includeChats)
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
      final deck = Map<String, String>.from(
        decoded['terminalDeck'] as Map? ?? {},
      );
      final allowed = <String>{};
      for (final h in hosts) {
        final id = 'deck1_${base64Url.encode(utf8.encode(h.hostKey))}';
        allowed.addAll([id, 'layout_$id']);
      }
      for (final entry in deck.entries) {
        if (!allowed.contains(entry.key) ||
            !(jsonDecode(entry.value) as List).every((e) => e is String)) {
          throw const FormatException('Invalid terminal settings');
        }
      }
      if (!mounted) return;
      final pending = <String, ConversationRecord>{};
      for (final entry
          in (decoded['chats'] as Map<String, dynamic>? ?? {}).entries) {
        if (!widget.chat.conversations.containsKey(entry.key)) {
          pending[entry.key] = ConversationRecord.fromJson(
            entry.key,
            entry.value as Map<String, dynamic>,
          );
        }
      }
      final conn = widget.connection;
      final chat = widget.chat;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('导入加密备份'),
          content: Text(
            '主机 ${hosts.length} · 对话 ${(decoded["chats"] as Map?)?.length ?? 0} · 片段与键盘配置 ${deck.length}\\n跳过已有数据，凭据需重新配置。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('导入'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final insertedHosts = <String, HostProfile>{};
      final insertedChats = <String, ConversationRecord>{};
      final insertedKeys = <String, String>{};
      const store = FlutterSecureStorage();
      try {
        for (final h in hosts) {
          final existing = conn.savedHosts[h.hostKey];
          if (existing != null && existing.fingerprint != h.fingerprint) {
            throw StateError('Host identity mismatch');
          }
        }
        for (final item in deck.entries) {
          if (await store.read(key: item.key) == null) {
            await store.write(key: item.key, value: item.value);
            insertedKeys[item.key] = item.value;
          }
        }
        for (final h in hosts) {
          if (!conn.savedHosts.containsKey(h.hostKey)) {
            conn.savedHosts[h.hostKey] = h;
            insertedHosts[h.hostKey] = h;
          }
        }
        await conn.prefs.saveHosts(conn.savedHosts.values);
        for (final entry in pending.entries) {
          if (!chat.conversations.containsKey(entry.key)) {
            chat.conversations[entry.key] = entry.value;
            insertedChats[entry.key] = entry.value;
          }
        }
        if (insertedChats.isNotEmpty) {
          chat.persistNow();
          await chat.archiveFlushed;
          if (chat.archiveIssue) throw StateError('Archive write failed');
        }
      } catch (_) {
        for (final entry in insertedChats.entries) {
          if (identical(chat.conversations[entry.key], entry.value)) {
            chat.conversations.remove(entry.key);
          }
        }
        if (insertedChats.isNotEmpty) chat.persistNow();
        for (final entry in insertedHosts.entries) {
          if (identical(conn.savedHosts[entry.key], entry.value)) {
            conn.savedHosts.remove(entry.key);
          }
        }
        for (final entry in insertedKeys.entries) {
          if (await store.read(key: entry.key) == entry.value) {
            await store.delete(key: entry.key);
          }
        }
        if (insertedHosts.isNotEmpty) {
          await conn.prefs.saveHosts(conn.savedHosts.values);
        }
        rethrow;
      }
      final importedCount = insertedChats.length;
      if (!mounted) return;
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
          SwitchListTile(
            title: const Text('导出时包含 Agent 对话'),
            subtitle: const Text('默认仅迁移主机、片段与键盘配置。片段和主机环境变量可能含敏感内容。'),
            value: includeChats,
            onChanged: _busy
                ? null
                : (value) => setState(() => includeChats = value),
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

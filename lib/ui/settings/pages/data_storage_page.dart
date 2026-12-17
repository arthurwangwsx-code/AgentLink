import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/chat_controller.dart';
import '../../../state/connection_controller.dart';
import '../../../state/locale_controller.dart';
import '../../../state/theme_controller.dart';
import '../settings_widgets.dart';

class DataStoragePage extends StatefulWidget {
  final ChatController chat;
  final ConnectionController connection;
  final LocaleController localeController;
  final ThemeController themeController;
  final VoidCallback? onClearedHistory;

  const DataStoragePage({
    super.key,
    required this.chat,
    required this.connection,
    required this.localeController,
    required this.themeController,
    this.onClearedHistory,
  });

  @override
  State<DataStoragePage> createState() => _DataStoragePageState();
}

class _DataStoragePageState extends State<DataStoragePage> {
  ArchiveStats? _stats;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final stats = await widget.chat.readStorageStats();
    if (mounted) setState(() => _stats = stats);
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    return '${(kb / 1024).toStringAsFixed(2)} MB';
  }

  Future<void> _confirmClearChats() async {
    final l10n = AppLocalizations.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.storageClearChatsConfirmTitle),
        content: Text(l10n.storageClearChatsConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(l10n.cancelAction),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l10n.confirmAction),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final ok = await widget.chat.clearAllConversations();
    if (ok) widget.onClearedHistory?.call();
    await _refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? l10n.storageClearChatsDone : l10n.storageReadOnlyHint,
        ),
      ),
    );
  }

  Future<void> _confirmResetPrefs() async {
    final l10n = AppLocalizations.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.storageResetPrefsConfirmTitle),
        content: Text(l10n.storageResetPrefsConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(l10n.cancelAction),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l10n.confirmAction),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await widget.themeController.reset();
    await widget.localeController.setLocaleCode('system');
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.storageResetPrefsDone)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final stats = _stats;
    final readOnly = stats?.readOnlyProtected ?? false;
    final sizeLabel = stats == null
        ? '…'
        : '${_formatBytes(stats.archiveBytes)} / ${_formatBytes(stats.maxBytes)}';

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsEntryDataStorage)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            SettingsSectionGroup(
              title: l10n.storageSummaryTitle,
              children: [
                SettingsInfoRow(
                  icon: Icons.chat_bubble_outline_rounded,
                  label: l10n.storageConversationsLabel,
                  value: '${stats?.conversationCount ?? widget.chat.conversations.length}',
                ),
                SettingsInfoRow(
                  icon: Icons.forum_outlined,
                  label: l10n.storageMessagesLabel,
                  value: '${stats?.messageCount ?? 0}',
                ),
                SettingsInfoRow(
                  icon: Icons.storage_rounded,
                  label: l10n.storageSizeLabel,
                  value: sizeLabel,
                ),
                SettingsInfoRow(
                  icon: Icons.dns_outlined,
                  label: l10n.storageSavedHostsLabel,
                  value: '${widget.connection.savedHosts.length}',
                ),
                SettingsInfoRow(
                  icon: readOnly
                      ? Icons.lock_outline_rounded
                      : Icons.verified_outlined,
                  label: l10n.storageStatusLabel,
                  value: readOnly
                      ? l10n.storageStatusReadOnly
                      : l10n.storageStatusHealthy,
                ),
              ],
            ),
            if (readOnly) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  l10n.storageReadOnlyHint,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: colors.error),
                ),
              ),
            ],
            const SizedBox(height: 18),
            SettingsSectionGroup(
              title: l10n.storageActionsSection,
              children: [
                SettingsNavRow(
                  key: const Key('clearLocalHistory'),
                  icon: Icons.delete_sweep_outlined,
                  iconColor: colors.error,
                  title: l10n.storageClearChatsAction,
                  subtitle: l10n.storageClearChatsSubtitle,
                  onTap: readOnly || widget.chat.running
                      ? null
                      : _confirmClearChats,
                ),
                SettingsNavRow(
                  key: const Key('resetPrefs'),
                  icon: Icons.restart_alt_rounded,
                  title: l10n.storageResetPrefsAction,
                  subtitle: l10n.storageResetPrefsSubtitle,
                  onTap: _confirmResetPrefs,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

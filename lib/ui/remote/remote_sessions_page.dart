import 'dart:async';

import 'package:flutter/material.dart';

import '../../backends/remote_session_scanner.dart';
import '../../domain/agent_profile.dart';
import '../../l10n/app_localizations.dart';
import '../../state/chat_controller.dart';
import '../../state/connection_controller.dart';

/// Lists desktop sessions discovered on the active SSH host (Codex / Claude Code)
/// so users can take them over seamlessly on mobile.
class RemoteSessionsPage extends StatefulWidget {
  final ConnectionController connection;
  final String? hostKey;
  final ChatController chat;
  final VoidCallback? onTakenOver;

  const RemoteSessionsPage({
    super.key,
    required this.connection,
    this.hostKey,
    required this.chat,
    this.onTakenOver,
  });

  @override
  State<RemoteSessionsPage> createState() => _RemoteSessionsPageState();
}

class _RemoteSessionsPageState extends State<RemoteSessionsPage> {
  late final String _hostKey;
  final _scanner = const RemoteSessionScanner();
  List<RemoteDesktopSession> _sessions = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _hostKey =
        widget.hostKey ??
        widget.connection.verifiedHost?.hostKey ??
        '__unbound__';
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final host = widget.connection.resolveHost(_hostKey);
    if (host == null) {
      setState(() {
        _sessions = const [];
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final transport = widget.connection.transports.resolve(host.transport);
      final found = await _scanner.scan(
        transport,
        host,
        await widget.connection.credentialForHost(host),
      );
      if (!mounted) return;
      setState(() {
        _sessions = found;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  void _takeOver(RemoteDesktopSession remote) {
    final host = widget.connection.resolveHost(_hostKey);
    if (host == null) return;
    // Match a discovered executable for the same protocol, or fall back to standard name.
    final matched = widget.connection
        .candidatesForHost(_hostKey)
        .where((c) => c.protocol == remote.protocol);
    final exe = matched.isNotEmpty
        ? matched.first.executable
        : (remote.protocol == BackendProtocol.codexJsonl ? 'codex' : 'claude');
    final agent = AgentProfile(
      remote.sourceLabel,
      exe,
      remote.cwd,
      remote.protocol.defaultArgs,
      remote.protocol,
    );
    widget.chat.newConversation(host, agent);
    final conv = widget.chat.activeConversation;
    if (conv != null) {
      conv.title = remote.title;
      conv.remoteSessionId = remote.sessionId;
      widget.chat.persistNow();
    }
    widget.onTakenOver?.call();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.remoteSessionsTitle),
        actions: [
          IconButton(
            tooltip: l10n.refreshAction,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _refresh,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, style: TextStyle(color: colors.error)),
              ),
            )
          : _sessions.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  l10n.noRemoteSessionsFound,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: colors.onSurfaceVariant),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: _sessions.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final s = _sessions[index];
                return Card(
                  margin: EdgeInsets.zero,
                  elevation: 0,
                  color: colors.surfaceContainerLow,
                  child: ListTile(
                    leading: Icon(
                      s.protocol == BackendProtocol.codexJsonl
                          ? Icons.terminal_rounded
                          : Icons.psychology_outlined,
                      color: colors.primary,
                    ),
                    title: Text(
                      s.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${s.sourceLabel} · ${s.cwd}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                      ),
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: () => _takeOver(s),
                      child: Text(l10n.takeOverSessionAction),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

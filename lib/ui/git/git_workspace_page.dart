import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/stream_events.dart';
import '../../l10n/app_localizations.dart';
import '../../remote/remote_git_service.dart';
import '../../state/connection_controller.dart';
import '../chat/blocks/diff_viewer_page.dart';

/// Workspace Git status, branch switcher, per-file diff review, and one-tap
/// "Ask Agent to review & commit" helper.
class GitWorkspacePage extends StatefulWidget {
  final ConnectionController connection;
  final String cwd;
  final ValueChanged<String>? onSendPromptToChat;

  const GitWorkspacePage({
    super.key,
    required this.connection,
    required this.cwd,
    this.onSendPromptToChat,
  });

  @override
  State<GitWorkspacePage> createState() => _GitWorkspacePageState();
}

class _GitWorkspacePageState extends State<GitWorkspacePage> {
  final _git = const RemoteGitService();
  GitWorkspaceStatus? _status;
  List<String> _branches = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final host = widget.connection.verifiedHost;
    if (host == null) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final transport = widget.connection.transports.resolve(host.transport);
      final cred = widget.connection.currentCredential;
      final st = await _git.readStatus(transport, host, cred, widget.cwd);
      final br = st.isGitRepo
          ? await _git.listBranches(transport, host, cred, widget.cwd)
          : const <String>[];
      if (!mounted) return;
      setState(() {
        _status = st;
        _branches = br;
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

  Future<void> _openDiff(GitFileStatus file) async {
    final host = widget.connection.verifiedHost;
    if (host == null) return;
    final transport = widget.connection.transports.resolve(host.transport);
    final diff = await _git.readFileDiff(
      transport,
      host,
      widget.connection.currentCredential,
      widget.cwd,
      file.path,
    );
    if (!mounted) return;
    final added = diff.split('\n').where((l) => l.startsWith('+') && !l.startsWith('+++')).length;
    final removed = diff.split('\n').where((l) => l.startsWith('-') && !l.startsWith('---')).length;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DiffViewerPage(
          diffs: [
            FileDiffSummary(
              path: file.path,
              addedLines: added,
              removedLines: removed,
              unifiedDiff: diff.isEmpty ? '(No tracked diff / untracked file)' : diff,
              isNew: file.isUntracked,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickBranch() async {
    if (_branches.isEmpty) return;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final b in _branches)
              ListTile(
                leading: Icon(
                  b == _status?.branch
                      ? Icons.check_circle_rounded
                      : Icons.call_split_rounded,
                ),
                title: Text(b),
                onTap: () => Navigator.pop(ctx, b),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || chosen == _status?.branch) return;
    final host = widget.connection.verifiedHost;
    if (host == null) return;
    final transport = widget.connection.transports.resolve(host.transport);
    await _git.checkoutBranch(
      transport,
      host,
      widget.connection.currentCredential,
      widget.cwd,
      chosen,
    );
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final st = _status;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.gitWorkspaceTitle),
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
          ? Center(child: Text(_error!, style: TextStyle(color: colors.error)))
          : st == null || !st.isGitRepo
          ? Center(
              child: Text(
                l10n.notAGitRepository,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                  child: Row(
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.call_split_rounded, size: 16),
                        label: Text(st.branch.isEmpty ? 'HEAD' : st.branch),
                        onPressed: _pickBranch,
                      ),
                      const Spacer(),
                      if (widget.onSendPromptToChat != null &&
                          st.files.isNotEmpty)
                        FilledButton.tonalIcon(
                          onPressed: () {
                            widget.onSendPromptToChat!(
                              'Review git status & git diff in ${widget.cwd}, check for issues, and propose a clean commit message.',
                            );
                            Navigator.of(context).pop();
                          },
                          icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                          label: Text(l10n.askAgentReviewCommit),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: st.files.isEmpty
                      ? Center(
                          child: Text(
                            l10n.workingTreeClean,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        )
                      : ListView.separated(
                          itemCount: st.files.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, index) {
                            final f = st.files[index];
                            return ListTile(
                              dense: true,
                              leading: Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  f.statusCode,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              title: Text(
                                f.path,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 13,
                                ),
                              ),
                              trailing: const Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                              ),
                              onTap: () => _openDiff(f),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/connection_controller.dart';

/// Zero-SFTP reader/editor for remote workspace instruction files
/// (`AGENTS.md`, `CLAUDE.md`, `.cursorrules`).
class AgentInstructionFilePage extends StatefulWidget {
  final ConnectionController connection;
  final String workspaceCwd;
  final String? hostKey;

  const AgentInstructionFilePage({
    super.key,
    required this.connection,
    required this.workspaceCwd,
    this.hostKey,
  });

  @override
  State<AgentInstructionFilePage> createState() =>
      _AgentInstructionFilePageState();
}

class _AgentInstructionFilePageState extends State<AgentInstructionFilePage> {
  static const _candidates = ['AGENTS.md', 'CLAUDE.md', '.cursorrules'];
  final _editor = TextEditingController();
  late final String _hostKey;
  String _selectedFile = 'AGENTS.md';
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;

  String get _fullPath {
    final base = widget.workspaceCwd.replaceAll(RegExp(r'/+$'), '');
    return base.isEmpty ? '/$_selectedFile' : '$base/$_selectedFile';
  }

  @override
  void initState() {
    super.initState();
    _hostKey =
        widget.hostKey ??
        widget.connection.verifiedHost?.hostKey ??
        '__unbound__';
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _dirty = false;
    });
    try {
      final text = await widget.connection.readRemoteTextFile(
        _fullPath,
        hostKey: _hostKey,
      );
      if (!mounted) return;
      _editor.text = text ?? '';
      setState(() => _loading = false);
    } catch (_) {
      if (!mounted) return;
      _editor.text = '';
      setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _saving = true);
    try {
      final ok = await widget.connection.writeRemoteTextFile(
        _fullPath,
        _editor.text,
        hostKey: _hostKey,
      );
      if (!mounted) return;
      setState(() {
        _saving = false;
        if (ok) _dirty = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok ? l10n.instructionFileSaved : l10n.instructionFileSaveFailed,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.instructionFileSaveFailed)));
    }
  }

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.instructionFilesTitle),
        actions: [
          TextButton.icon(
            onPressed: _saving || !_dirty ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined, size: 18),
            label: Text(l10n.saveAction),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: Row(
              children: [
                for (final name in _candidates)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      selected: _selectedFile == name,
                      label: Text(name),
                      onSelected: (_) {
                        if (_selectedFile == name) return;
                        setState(() => _selectedFile = name);
                        unawaited(_load());
                      },
                    ),
                  ),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            color: colors.surfaceContainerLow,
            child: Text(
              _fullPath,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontFamily: 'monospace',
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : Padding(
                    padding: const EdgeInsets.all(14),
                    child: TextField(
                      key: const Key('instructionFileEditor'),
                      controller: _editor,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      onChanged: (_) {
                        if (!_dirty) setState(() => _dirty = true);
                      },
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        height: 1.5,
                      ),
                      decoration: InputDecoration(
                        hintText: l10n.instructionFileEmptyHint,
                        border: InputBorder.none,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

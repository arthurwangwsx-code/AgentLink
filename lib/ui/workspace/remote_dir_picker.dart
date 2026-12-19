import 'package:adaptive_ui/surfaces.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/host_workspace_models.dart';
import '../../l10n/app_localizations.dart';
import '../../remote/remote_fs_service.dart';
import '../../state/workspace_controller.dart';

/// Interactive SSH remote directory browser (zero SFTP) returning the chosen
/// absolute remote directory path.
Future<String?> showRemoteDirPicker(
  BuildContext context, {
  required WorkspaceController workspaces,
  String? initialPath,
  String? hostKey,
}) {
  return adaptiveSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _RemoteDirPickerSheet(
      workspaces: workspaces,
      initialPath: initialPath,
      hostKey:
          hostKey ??
          workspaces.connection.verifiedHost?.hostKey ??
          '__unbound__',
    ),
  );
}

class _RemoteDirPickerSheet extends StatefulWidget {
  final WorkspaceController workspaces;
  final String? initialPath;
  final String hostKey;

  const _RemoteDirPickerSheet({
    required this.workspaces,
    this.initialPath,
    required this.hostKey,
  });

  @override
  State<_RemoteDirPickerSheet> createState() => _RemoteDirPickerSheetState();
}

class _RemoteDirPickerSheetState extends State<_RemoteDirPickerSheet> {
  final _manualPath = TextEditingController();
  String _currentPath = '/';
  List<RemoteFileEntry> _dirs = const [];
  bool _loading = true;
  bool _showHidden = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_initPath());
  }

  Future<void> _initPath() async {
    var start = widget.initialPath?.trim() ?? '';
    if (start.isEmpty) {
      try {
        start = await widget.workspaces.resolveHomeDir(hostKey: widget.hostKey);
      } catch (_) {
        start = '/';
      }
    }
    if (!mounted) return;
    await _loadDir(start);
  }

  Future<void> _loadDir(String path) async {
    setState(() {
      _currentPath = path;
      _manualPath.text = path;
      _loading = true;
      _error = null;
    });
    try {
      final entries = await widget.workspaces.listDirectory(
        path,
        showHidden: _showHidden,
        hostKey: widget.hostKey,
      );
      if (!mounted) return;
      setState(() {
        _dirs = entries.where((e) => e.isDirectory).toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _dirs = const [];
        _loading = false;
        _error = e.toString();
      });
    }
  }

  @override
  void dispose() {
    _manualPath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final height = MediaQuery.sizeOf(context).height * 0.78;
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.selectRemoteDirectory,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: l10n.toggleHiddenFiles,
                  onPressed: () {
                    setState(() => _showHidden = !_showHidden);
                    unawaited(_loadDir(_currentPath));
                  },
                  icon: Icon(
                    _showHidden
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_outlined,
                    size: 20,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton.filledTonal(
                  tooltip: l10n.parentDirectory,
                  onPressed: _currentPath == '/'
                      ? null
                      : () => _loadDir(
                          RemoteFsService.parentDirectoryOf(_currentPath),
                        ),
                  icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const Key('remoteDirPathInput'),
                    controller: _manualPath,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (value) {
                      final trimmed = value.trim();
                      if (trimmed.isNotEmpty) unawaited(_loadDir(trimmed));
                    },
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '/path/to/workspace',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: () {
                    final trimmed = _manualPath.text.trim();
                    if (trimmed.isNotEmpty) unawaited(_loadDir(trimmed));
                  },
                  icon: const Icon(Icons.subdirectory_arrow_right_rounded),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: Text(
                        _error!,
                        style: TextStyle(color: colors.error),
                      ),
                    )
                  : _dirs.isEmpty
                  ? Center(
                      child: Text(
                        l10n.emptySubdirectories,
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    )
                  : ListView.separated(
                      itemCount: _dirs.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final dir = _dirs[index];
                        return ListTile(
                          dense: true,
                          leading: Icon(
                            Icons.folder_outlined,
                            color: colors.primary,
                          ),
                          title: Text(
                            dir.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                          ),
                          onTap: () => _loadDir(dir.path),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('selectRemoteDirConfirm'),
              onPressed: () {
                final picked = _manualPath.text.trim().isNotEmpty
                    ? _manualPath.text.trim()
                    : _currentPath;
                Navigator.of(context).pop(picked);
              },
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text(l10n.useThisDirectory),
            ),
          ],
        ),
      ),
    );
  }
}

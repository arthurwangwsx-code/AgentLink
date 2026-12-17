import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/host_workspace_models.dart';
import '../../l10n/app_localizations.dart';
import '../../remote/remote_fs_service.dart';
import '../../state/workspace_controller.dart';
import '../chat/reply_text.dart';
import '../chat/widgets/image_gallery.dart';

/// Zero-SFTP remote workspace file browser with filename search and in-app
/// text/Markdown/code/image preview.
class WorkspaceBrowserPage extends StatefulWidget {
  final WorkspaceController workspaces;
  final String rootPath;
  final String? title;
  final ValueChanged<String>? onMentionFile;

  const WorkspaceBrowserPage({
    super.key,
    required this.workspaces,
    required this.rootPath,
    this.title,
    this.onMentionFile,
  });

  @override
  State<WorkspaceBrowserPage> createState() => _WorkspaceBrowserPageState();
}

class _WorkspaceBrowserPageState extends State<WorkspaceBrowserPage> {
  final _searchController = TextEditingController();
  late String _currentPath;
  List<RemoteFileEntry> _entries = const [];
  bool _loading = true;
  bool _showHidden = false;
  bool _searching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _currentPath = widget.rootPath;
    unawaited(_loadDir(_currentPath));
  }

  Future<void> _loadDir(String path) async {
    setState(() {
      _currentPath = path;
      _loading = true;
      _searching = false;
      _error = null;
    });
    try {
      final list = await widget.workspaces.listDirectory(
        path,
        showHidden: _showHidden,
      );
      if (!mounted) return;
      setState(() {
        _entries = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _entries = const [];
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _runSearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      await _loadDir(_currentPath);
      return;
    }
    setState(() {
      _loading = true;
      _searching = true;
      _error = null;
    });
    try {
      final results = await widget.workspaces.searchFiles(
        widget.rootPath,
        trimmed,
      );
      if (!mounted) return;
      setState(() {
        _entries = results;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _entries = const [];
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _openEntry(RemoteFileEntry entry) async {
    if (entry.isDirectory) {
      await _loadDir(entry.path);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _RemoteFilePreviewPage(
          workspaces: widget.workspaces,
          rootPath: widget.rootPath,
          entry: entry,
          onMentionFile: widget.onMentionFile,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final canGoUp =
        !_searching &&
        _currentPath != widget.rootPath &&
        _currentPath != '/';

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? l10n.workspaceFilesTitle),
        actions: [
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
          IconButton(
            tooltip: l10n.refreshAction,
            onPressed: () => _searching
                ? _runSearch(_searchController.text)
                : _loadDir(_currentPath),
            icon: const Icon(Icons.refresh_rounded, size: 20),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: TextField(
              key: const Key('workspaceFileSearch'),
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onSubmitted: _runSearch,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                hintText: l10n.searchWorkspaceFilesHint,
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          unawaited(_loadDir(_currentPath));
                        },
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: colors.surfaceContainerLow,
            child: Row(
              children: [
                if (canGoUp)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                    tooltip: l10n.parentDirectory,
                    onPressed: () => _loadDir(
                      RemoteFsService.parentDirectoryOf(_currentPath),
                    ),
                  ),
                Expanded(
                  child: Text(
                    _searching
                        ? '${l10n.searchResultsLabel}: ${_searchController.text.trim()}'
                        : _currentPath,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        _error!,
                        style: TextStyle(color: colors.error),
                      ),
                    ),
                  )
                : _entries.isEmpty
                ? Center(
                    child: Text(
                      l10n.emptyDirectory,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: _entries.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final entry = _entries[index];
                      final rel = RemoteFsService.relativePath(
                        widget.rootPath,
                        entry.path,
                      );
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          entry.isDirectory
                              ? Icons.folder_outlined
                              : entry.isImage
                              ? Icons.image_outlined
                              : Icons.description_outlined,
                          color: entry.isDirectory
                              ? colors.primary
                              : colors.onSurfaceVariant,
                        ),
                        title: Text(
                          _searching ? rel : entry.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: entry.isDirectory
                            ? null
                            : Text(
                                entry.formattedSize,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(color: colors.onSurfaceVariant),
                              ),
                        trailing: !entry.isDirectory &&
                                widget.onMentionFile != null
                            ? IconButton(
                                tooltip: l10n.mentionInChatAction,
                                icon: const Icon(
                                  Icons.alternate_email_rounded,
                                  size: 18,
                                ),
                                onPressed: () {
                                  widget.onMentionFile!(rel);
                                  Navigator.of(context).pop();
                                },
                              )
                            : entry.isDirectory
                            ? const Icon(Icons.chevron_right_rounded, size: 18)
                            : null,
                        onTap: () => _openEntry(entry),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _RemoteFilePreviewPage extends StatefulWidget {
  final WorkspaceController workspaces;
  final String rootPath;
  final RemoteFileEntry entry;
  final ValueChanged<String>? onMentionFile;

  const _RemoteFilePreviewPage({
    required this.workspaces,
    required this.rootPath,
    required this.entry,
    this.onMentionFile,
  });

  @override
  State<_RemoteFilePreviewPage> createState() => _RemoteFilePreviewPageState();
}

class _RemoteFilePreviewPageState extends State<_RemoteFilePreviewPage> {
  RemoteFilePreview? _preview;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final result = await widget.workspaces.loadPreview(widget.entry);
      if (!mounted) return;
      setState(() {
        _preview = result;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _preview = RemoteFilePreview(
          entry: widget.entry,
          errorMessage: e.toString(),
        );
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final rel = RemoteFsService.relativePath(
      widget.rootPath,
      widget.entry.path,
    );
    final preview = _preview;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.entry.name),
        actions: [
          if (widget.onMentionFile != null)
            IconButton(
              tooltip: l10n.mentionInChatAction,
              icon: const Icon(Icons.alternate_email_rounded, size: 20),
              onPressed: () {
                widget.onMentionFile!(rel);
                Navigator.of(context).pop();
                Navigator.of(context).pop();
              },
            ),
          if (preview?.textContent != null)
            IconButton(
              tooltip: l10n.copyCode,
              icon: const Icon(Icons.copy_rounded, size: 20),
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: preview!.textContent!),
                );
                if (!context.mounted) return;
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(l10n.copied)));
              },
            ),
          if (preview?.textContent != null)
            IconButton(
              tooltip: l10n.shareAction,
              icon: const Icon(Icons.share_outlined, size: 20),
              onPressed: () {
                SharePlus.instance.share(
                  ShareParams(
                    text: preview!.textContent!,
                    title: widget.entry.name,
                  ),
                );
              },
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : preview == null || preview.hasError
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  preview?.errorMessage ?? 'Unable to load preview',
                  style: TextStyle(color: colors.error),
                ),
              ),
            )
          : preview.isImage
          ? Center(
              child: GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ImageGalleryPage(
                      title: widget.entry.name,
                      bytes: preview.imageBytes,
                    ),
                  ),
                ),
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 6.0,
                  child: Image.memory(preview.imageBytes!),
                ),
              ),
            )
          : Column(
              children: [
                if (preview.truncated)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    color: colors.tertiaryContainer.withValues(alpha: 0.6),
                    child: Text(
                      l10n.filePreviewTruncatedNotice,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onTertiaryContainer,
                      ),
                    ),
                  ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(14),
                    child: widget.entry.isMarkdown
                        ? ReplyText(preview.textContent ?? '')
                        : ReplyText(
                            '```${widget.entry.extension}\n${preview.textContent ?? ''}\n```',
                          ),
                  ),
                ),
              ],
            ),
    );
  }
}

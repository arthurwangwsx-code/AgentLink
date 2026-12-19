part of '../workspace/workspace_browser_page.dart';

extension _Actions on _DirectoryState {
  Future<void> run(List<Entry> entries, String action) async {
    final req = FileRequest(owner.widget.workspaces, owner.host, owner.pool);
    request = req;
    await exportFiles(context, req, entries, action);
  }

  void mention(Entry e) {
    final root = owner.widget.rootPath;
    owner.widget.onMentionFile!(
      root == '/' || e.path.startsWith('$root/')
          ? RemoteFsService.relativePath(root, e.path)
          : e.path,
    );
    owner.close();
  }

  Future<PreviewFile> image(Entry e, PreviewCancellation token) =>
      ContentPreviewSource(
        connection: owner.widget.workspaces.connection,
        hostKey: owner.host,
        root: e.path,
        isCurrent: () => mounted && owner.active,
      ).read(FileReference(e.path, e.path), token);
  bool galleryImage(Entry e) =>
      Kind.of(e) == Kind.image &&
      !['heic', 'heif'].contains(e.extension.toLowerCase());
  Future<void> open(Entry e) async {
    if (selected.isNotEmpty) {
      select(e);
      return;
    }
    if (!owner.active) return;
    catalog.visit(e);
    if (e.isDirectory) {
      go(e.path);
      return;
    }
    final k = Kind.of(e);
    if (galleryImage(e)) {
      final images = items().where(galleryImage).toList();
      final index = images.indexWhere((f) => f.path == e.path);
      if (index >= 0) {
        await Navigator.of(context, rootNavigator: true).push(
          CupertinoPageRoute<void>(
            builder: (_) => ImageGallery(
              images: images,
              start: index,
              read: image,
              catalog: catalog,
              action: (e, id) => run([e], id),
            ),
          ),
        );
        return;
      }
    }
    if (k == Kind.archive) {
      await run([e], 'archive');
      return;
    }
    if (Platform.isIOS &&
        (k == Kind.media || ['heic', 'heif'].contains(e.extension))) {
      await run([e], 'open');
      return;
    }
    final parent = RemoteFsService.parentDirectoryOf(e.path);
    await openContentReference(
      context,
      reference: FileReference(e.path, e.path),
      label: e.name,
      source: ContentPreviewSource(
        connection: owner.widget.workspaces.connection,
        hostKey: owner.host,
        reader: const PreviewFileReader(sourceOnly: true),
        root: parent == '/' ? e.path : parent,
        directory: parent,
        isCurrent: () => mounted && owner.active,
      ),
      fileActions: ListenableBuilder(
        listenable: catalog,
        builder: (c, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: tr(c, '收藏', 'Favorite'),
              onPressed: () => catalog.toggle(e),
              icon: Icon(
                catalog.favorites.containsKey(e.path)
                    ? Icons.star
                    : Icons.star_border,
              ),
            ),
            IconButton(
              tooltip: tr(c, '下载', 'Download'),
              onPressed: () => run([e], 'save'),
              icon: const Icon(Icons.download),
            ),
            IconButton(
              tooltip: tr(c, '信息', 'Info'),
              onPressed: () => run([e], 'info'),
              icon: const Icon(Icons.info_outline),
            ),
          ],
        ),
      ),
      onOpenDirectory: (p) async => go(p),
      onMention: owner.widget.onContext != null
          ? () {
              owner.widget.onContext!([e]);
              owner.close();
            }
          : owner.widget.onMentionFile == null
          ? null
          : () => mention(e),
    );
  }

  Future<void> copyValue(String value) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = tr(context, '已拷贝', 'Copied');
    final failure = tr(context, '拷贝失败，请重试', 'Copy failed. Try again.');
    var message = ok;
    try {
      await Clipboard.setData(ClipboardData(text: value));
    } on PlatformException {
      message = failure;
    }
    if (!mounted || !messenger.mounted) return;
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(milliseconds: 1200),
        ),
      );
  }

  Future<void> more(Entry e) async {
    final relative = RemoteFsService.relativePath(
      owner.widget.rootPath,
      e.path,
    );
    final starred = catalog.favorites.containsKey(e.path);
    final action = await showFilePanel(
      context,
      e,
      starred: starred,
      relative: relative != e.path,
      canChat:
          owner.widget.onContext != null ||
          !e.isDirectory && owner.widget.onMentionFile != null,
      canStart: owner.widget.onWorkspace != null,
      canSelect: !owner.picking,
      canPick:
          owner.picking &&
          (e.isDirectory
              ? owner.widget.mode != PickMode.files
              : owner.widget.mode != PickMode.directories &&
                    owner.widget.mode != PickMode.workspace),
      picked: owner.picked.containsKey(e.path),
      recent: widget.index == 0,
    );
    if (!mounted || !owner.active || action == null) return;
    switch (action) {
      case 'pick':
        owner.pick(e);
      case 'stem':
        await copyValue(
          e.name.lastIndexOf('.') > 0
              ? e.name.substring(0, e.name.lastIndexOf('.'))
              : e.name,
        );
      case 'link':
        await copyValue('[${e.name}](${Uri.file(e.path)})');
      case 'summary':
        await copyValue(
          '${e.name} · ${e.path} · ${e.isDirectory ? Kind.folder.en : size(e.sizeBytes)}',
        );
      case 'search':
        Navigator.of(context).push(
          CupertinoPageRoute<void>(
            builder: (_) =>
                _Directory(owner, e.path, widget.index, searchInside: true),
          ),
        );
      case 'register':
        await owner.widget.workspaces.addOrSelectWorkspace(
          hostKey: owner.host,
          remotePath: e.path,
          activate: false,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr(context, '已添加工作区', 'Workspace added'))),
          );
        }
      case 'context':
        if (owner.widget.onContext == null) {
          mention(e);
          return;
        }
        owner.widget.onContext!([e]);
        owner.close();
      case 'workspace':
        owner.widget.onWorkspace!(e);
        owner.close();
      case 'open':
        await open(e);
      case 'star':
        catalog.toggle(e);
      case 'parent':
        go(RemoteFsService.parentDirectoryOf(e.path));
      case 'copy':
        await copyValue(e.path);
      case 'name':
        await copyValue(e.name);
      case 'relative':
        await copyValue(relative);
      case 'shell':
        await copyValue(posixShellQuote(e.path));
      case 'parentPath':
        await copyValue(RemoteFsService.parentDirectoryOf(e.path));
      case 'mention':
        mention(e);
      case 'select':
        select(e);
      case 'remove':
        catalog.recent.remove(e.path);
        catalog.save(false);
      default:
        await run([e], action);
    }
  }
}

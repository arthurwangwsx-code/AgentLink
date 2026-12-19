part of '../workspace/workspace_browser_page.dart';

class _Directory extends StatefulWidget {
  const _Directory(
    this.owner,
    this.path,
    this.index, {
    this.searchInside = false,
  });
  final bool searchInside;
  final _WorkspaceBrowserPageState owner;
  final String? path;
  final int index;
  @override
  State<_Directory> createState() => _DirectoryState();
}

class _DirectoryState extends State<_Directory> {
  _WorkspaceBrowserPageState get owner => widget.owner;
  Catalog get catalog => owner.catalog;
  String? get path => widget.path;
  final thumbnails = ThumbnailQueue();
  final search = TextEditingController();
  final selected = <String, Entry>{};
  List<Entry> entries = [];
  bool get grid => filePrefs.get('view') == 1;
  bool hidden = false, busy = false, recursive = false;
  bool? recursiveOverride;
  bool get desc => filePrefs.flag('desc');
  int get sort => filePrefs.get('sort');
  int generation = 0;
  FileFilter filter = FileFilter();
  void prefsChanged() {
    if (!mounted) return;
    final next = filePrefs.flag('hidden');
    final recurse = recursiveOverride ?? filePrefs.flag('recursive');
    final reload = hidden != next || recursive != recurse;
    setState(() {
      hidden = next;
      recursive = recurse;
    });
    if (reload && path != null) load();
  }

  String? error;
  FileRequest? request;
  @override
  void initState() {
    super.initState();
    unawaited(filePrefs.ready);
    filePrefs.addListener(prefsChanged);
    hidden = filePrefs.flag('hidden');
    if (widget.searchInside) recursiveOverride = true;
    recursive = recursiveOverride ?? filePrefs.flag('recursive');
    if (path != null) load();
  }

  @override
  void dispose() {
    filePrefs.removeListener(prefsChanged);
    request?.cancel();
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (path == null) return;
    final id = ++generation;
    setState(() {
      busy = true;
      error = null;
      selected.clear();
    });
    try {
      if (!owner.active) throw StateError('Host unavailable');
      final ws = owner.widget.workspaces;
      final pages = ws.directoryPages(
        owner.host,
        owner.pool,
        path!,
        showHidden: hidden,
        query: recursive ? search.text.trim() : '',
      );
      final seen = <String>{};
      entries = [];
      await for (final page in pages) {
        if (!mounted || id != generation || !owner.active) return;
        setState(() => entries.addAll(page.where((e) => seen.add(e.path))));
      }
    } catch (e) {
      if (mounted && id == generation) {
        error = e.toString();
        entries = [];
      }
    } finally {
      if (mounted && id == generation) setState(() => busy = false);
    }
  }

  void go(String p) {
    Navigator.of(context).push(owner.route(p, widget.index));
  }

  void select(Entry e) {
    setState(() {
      if (selected.remove(e.path) == null) selected[e.path] = e;
    });
  }

  Future<void> menu(String key) async {
    switch (key) {
      case 'root':
        go('/');
      case 'copyHere':
        await copyValue(path!);
      case 'workspace':
        go(owner.widget.rootPath);
      case 'home':
        try {
          final home = await owner.widget.workspaces.resolveHomeDir(
            hostKey: owner.host,
          );
          if (mounted && owner.active) go(home);
        } catch (e) {
          if (mounted) setState(() => error = e.toString());
        }
      case 'settings':
        await openFileSettings(context);
      case 'filter':
        final next = await filters(context, filter, (f) => items(f).length);
        if (mounted && next != null) setState(() => filter = next);
      case 'hidden':
        await filePrefs.set('hidden', hidden ? 0 : 1);
      case 'select':
        if (items().isNotEmpty) select(items().first);
      case 'clear':
        catalog.recent.clear();
        catalog.save(false);
      case 'recursive':
        setState(() {
          recursive = !recursive;
          recursiveOverride = recursive;
        });
        await load();
      default:
        final n = int.parse(key);
        await filePrefs.set('desc', n == sort && !desc ? 1 : 0);
        await filePrefs.set('sort', n);
    }
  }

  List<Entry> items([FileFilter? override]) {
    final now = DateTime.now();
    final base = path != null
        ? entries
        : widget.index == 0
        ? catalog.recent.values.toList().reversed
        : catalog.favorites.values;
    final q = search.text.trim().toLowerCase();
    final list = base
        .where(
          (e) =>
              (override ?? filter).matches(
                e,
                catalog.favorites.containsKey(e.path),
                now,
              ) &&
              (e.name.toLowerCase().contains(q) ||
                  (recursive && e.path.toLowerCase().contains(q))),
        )
        .toList();
    if (path != null || widget.index != 0 || sort != 0 || desc) {
      list.sort((a, b) {
        if (filePrefs.flag('folders') && a.isDirectory != b.isDirectory) {
          return a.isDirectory ? -1 : 1;
        }
        final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        final v = switch (sort) {
          1 => a.modifiedAtMs.compareTo(b.modifiedAtMs),
          2 => a.sizeBytes.compareTo(b.sizeBytes),
          3 => Kind.of(a).index.compareTo(Kind.of(b).index),
          _ => byName,
        };
        return (desc ? -1 : 1) * (v == 0 ? byName : v);
      });
    }
    return list;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([catalog, owner.pickRevision]),
    builder: (context, _) {
      String t(String zh, String en) => tr(context, zh, en);
      final loc = AppLocalizations.of(context);
      final parts = path?.split('/').where((s) => s.isNotEmpty).toList() ?? [];
      final title = path == null
          ? (widget.index == 0 ? t('最近使用', 'Recents') : t('收藏', 'Favorites'))
          : parts.lastOrNull ?? '/';
      final list = items();
      final batch = selected.values.toList();
      if (ModalRoute.isCurrentOf(context) == true &&
          owner.tab == widget.index &&
          owner.selecting.value != batch.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && owner.mounted && owner.tab == widget.index) {
            owner.selecting.value = selected.isNotEmpty;
          }
        });
      }
      final labels = [
        t('名称', 'Name'),
        t('修改日期', 'Modified'),
        t('大小', 'Size'),
        t('类型', 'Type'),
      ];
      Widget row(BuildContext c, int i) {
        final e = list[i];
        return FileTile(
          key: ValueKey(e.path),
          entry: e,
          thumbnail:
              grid &&
                  filePrefs.flag('thumb') &&
                  !selected.containsKey(e.path) &&
                  galleryImage(e) &&
                  e.sizeBytes > 0 &&
                  e.sizeBytes <= 1048576
              ? RemoteImage(
                  key: ValueKey((e.path, e.modifiedAtMs)),
                  file: e,
                  read: image,
                  queue: thumbnails,
                )
              : null,
          grid: grid,
          starred: catalog.favorites.containsKey(e.path),
          selected:
              selected.containsKey(e.path) || owner.picked.containsKey(e.path),
          preview: owner.picking && !e.isDirectory ? () => open(e) : null,
          tap: () => owner.picking && !e.isDirectory
              ? (owner.widget.mode == PickMode.files ||
                        owner.widget.mode == PickMode.mixed
                    ? owner.pick(e)
                    : more(e))
              : open(e),
          more: () => more(e),
          star: () => catalog.toggle(e),
          showPath: path == null || recursive,
        );
      }

      PopupMenuItem<String> option(String id, String label) =>
          PopupMenuItem(value: id, child: Text(label));
      return Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: Navigator.canPop(context)
              ? BackButton(onPressed: () => Navigator.pop(context))
              : null,
          title: PopupMenuButton<String>(
            onSelected: menu,
            itemBuilder: (_) => [
              if (path != null)
                option('copyHere', t('拷贝当前目录路径', 'Copy current path')),
              option('workspace', t('当前工作区', 'Workspace')),
              option('home', t('主目录', 'Home')),
              option('root', t('根目录', 'Root')),
            ],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$title ▾',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  owner.widget.workspaces.connection.hostDisplayLabel(
                        owner.host,
                      ) ??
                      '—',
                  style: Theme.of(context).textTheme.labelSmall,
                  maxLines: 1,
                ),
              ],
            ),
          ),
          actions: [
            if (path != null)
              IconButton(
                onPressed: load,
                tooltip: loc.refreshAction,
                icon: const PlatformIcon(Icons.refresh_rounded, size: 18),
              ),
            PopupMenuButton<String>(
              icon: const PlatformIcon(Icons.more_horiz, size: 20),
              onSelected: menu,
              itemBuilder: (_) => [
                if (!owner.picking && list.isNotEmpty)
                  option('select', t('选择多个项目', 'Select items')),
                if (path != null) ...[
                  option('copyHere', t('拷贝当前路径', 'Copy current path')),
                  option(
                    'hidden',
                    '${hidden ? "✓ " : ""}${loc.toggleHiddenFiles}',
                  ),
                  option(
                    'recursive',
                    '${recursive ? "✓ " : ""}${t("搜索子目录", "Search subfolders")}',
                  ),
                ],
                if (path == null && widget.index == 0)
                  option('clear', t('清空最近使用', 'Clear recents')),
                option('settings', t('文件管理器设置', 'File settings')),
              ],
            ),
            CloseButton(onPressed: owner.close),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: TextField(
                autofocus: widget.searchInside,
                key: const Key('workspaceFileSearch'),
                controller: search,
                onChanged: (_) {
                  setState(() {});
                  if (recursive && search.text.isEmpty) load();
                },
                onSubmitted: (_) {
                  if (recursive) load();
                },
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  filled: true,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderSide: BorderSide.none,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  hintText: recursive
                      ? t('搜索子目录，回车确认', 'Search subfolders · Enter')
                      : loc.searchWorkspaceFilesHint,
                  prefixIcon: const PlatformIcon(Icons.search, size: 18),
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const PlatformIcon(Icons.cancel),
                          onPressed: () {
                            setState(search.clear);
                            if (recursive) load();
                          },
                        ),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    child: Row(
                      children: [
                        if (path != null)
                          for (var i = 0; i <= parts.length; i++)
                            TextButton(
                              onLongPress: () =>
                                  copyValue('/${parts.take(i).join("/")}'),
                              onPressed: i == parts.length
                                  ? null
                                  : () => go('/${parts.take(i).join("/")}'),
                              child: Text(i == 0 ? '/' : '›  ${parts[i - 1]}'),
                            ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('${list.length} ${t("项", "items")}'),
                ),
              ],
            ),
            if (MediaQuery.viewInsetsOf(context).bottom == 0)
              Row(
                children: [
                  Expanded(
                    child: PopupMenuButton<String>(
                      onSelected: menu,
                      itemBuilder: (_) => [
                        for (var i = 0; i < labels.length; i++)
                          option(
                            '$i',
                            '${labels[i]} ${sort == i ? (desc ? "↓" : "↑") : ""}',
                          ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.only(left: 16),
                        child: Text(
                          '${labels[sort]} ${desc ? "↓" : "↑"}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: t('筛选', 'Filter'),
                    onPressed: () => menu('filter'),
                    icon: Badge(
                      isLabelVisible: filter.active,
                      child: const Icon(Icons.filter_list),
                    ),
                  ),
                  if (filter.active)
                    IconButton(
                      tooltip: t('重置筛选', 'Clear filter'),
                      icon: const Icon(Icons.cancel_outlined),
                      onPressed: () => setState(() => filter = FileFilter()),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: CupertinoSlidingSegmentedControl<int>(
                      groupValue: filePrefs.get('view'),
                      onValueChanged: (v) {
                        if (v != null) filePrefs.set('view', v);
                      },
                      children: {
                        for (final (i, icon) in [
                          Icons.view_list_outlined,
                          Icons.grid_view_outlined,
                          Icons.view_headline,
                        ].indexed)
                          i: Tooltip(
                            message: [
                              t('列表', 'List'),
                              t('网格', 'Grid'),
                              t('紧凑', 'Compact'),
                            ][i],
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 5,
                              ),
                              child: Icon(icon, size: 19),
                            ),
                          ),
                      },
                    ),
                  ),
                ],
              ),
            if (owner.picking &&
                path != null &&
                owner.widget.mode != PickMode.files)
              TextButton.icon(
                onPressed: busy || error != null
                    ? null
                    : () => owner.pick(
                        Entry(name: title, path: path!, isDirectory: true),
                      ),
                icon: Icon(
                  owner.picked.containsKey(path)
                      ? Icons.check_circle
                      : Icons.create_new_folder_outlined,
                ),
                label: Text(t('选择当前目录', 'Select current folder')),
              ),
            if (busy) const LinearProgressIndicator(),
            Expanded(
              child: error != null
                  ? Center(
                      child: TextButton(
                        onPressed: load,
                        child: Text('$error ↻'),
                      ),
                    )
                  : list.isEmpty
                  ? AdaptiveEmptyState(
                      icon: Icons.folder_open_rounded,
                      title: busy ? '…' : t('没有项目', 'No items'),
                    )
                  : RefreshIndicator(
                      onRefresh: load,
                      child: grid
                          ? GridView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 154,
                                    mainAxisExtent: 156,
                                  ),
                              itemCount: list.length,
                              itemBuilder: row,
                            )
                          : ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              itemCount: list.length,
                              itemBuilder: row,
                            ),
                    ),
            ),
            if (batch.isNotEmpty)
              SafeArea(
                top: false,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    PopupMenuButton<String>(
                      onSelected: (v) => setState(() {
                        for (final e in list) {
                          if (v == 'all' || selected.remove(e.path) == null) {
                            selected[e.path] = e;
                          }
                        }
                      }),
                      itemBuilder: (_) => [
                        option('all', t('全选', 'Select all')),
                        option('invert', t('反选', 'Invert')),
                      ],
                      child: Text('${batch.length} ▾'),
                    ),
                    if (owner.widget.onContext != null)
                      IconButton(
                        icon: const PlatformIcon(Icons.add_comment_outlined),
                        onPressed: () {
                          owner.widget.onContext!(batch);
                          owner.close();
                        },
                      ),
                    IconButton(
                      tooltip: t('拷贝所选路径', 'Copy selected paths'),
                      onPressed: () =>
                          copyValue(batch.map((e) => e.path).join('\n')),
                      icon: const PlatformIcon(Icons.copy),
                    ),
                    IconButton(
                      onPressed: () {
                        catalog.favorites.addAll(selected);
                        catalog.save(true);
                        setState(selected.clear);
                      },
                      icon: const PlatformIcon(Icons.star),
                    ),
                    if (batch.every((e) => !e.isDirectory)) ...[
                      IconButton(
                        onPressed: () => run(batch, 'save'),
                        icon: const PlatformIcon(Icons.download),
                      ),
                      IconButton(
                        onPressed: () => run(batch, 'share'),
                        icon: const PlatformIcon(Icons.ios_share),
                      ),
                    ],
                    CloseButton(onPressed: () => setState(selected.clear)),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}

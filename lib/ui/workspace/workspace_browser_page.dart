import 'package:adaptive_ui/adaptive_ui.dart';

import 'dart:io';
import 'dart:async';

import 'package:flutter/cupertino.dart'
    show CupertinoPageRoute, CupertinoTabBar, CupertinoSlidingSegmentedControl;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/content_reference.dart';
import '../../state/content_preview_source.dart';
import '../../state/workspace_controller.dart';
import '../../remote/remote_fs_service.dart';
import '../../remote/preview_file_reader.dart';
import '../../l10n/app_localizations.dart';
import '../preview/content_preview.dart';
import '../files/catalog.dart';
import '../files/file_preferences.dart';
import '../files/filters.dart';
import '../files/action_panel.dart';
import '../files/images.dart';
import '../files/file_tile.dart';
import '../files/export.dart';
part '../files/directory.dart';
part '../files/actions.dart';

enum PickMode { files, directories, mixed, workspace }

class WorkspaceBrowserPage extends StatefulWidget {
  final WorkspaceController workspaces;
  final String rootPath;
  final PickMode? mode;
  final ValueChanged<List<Entry>>? onContext;
  final ValueChanged<Entry>? onWorkspace;
  final String? hostKey;
  final String? title;
  final ValueChanged<String>? onMentionFile;

  const WorkspaceBrowserPage({
    super.key,
    required this.workspaces,
    required this.rootPath,
    this.hostKey,
    this.mode,
    this.onContext,
    this.onWorkspace,
    this.title,
    this.onMentionFile,
  });

  @override
  State<WorkspaceBrowserPage> createState() => _WorkspaceBrowserPageState();
}

class _WorkspaceBrowserPageState extends State<WorkspaceBrowserPage> {
  late final host =
      widget.hostKey ??
      widget.workspaces.connection.verifiedHost?.hostKey ??
      '__unbound__';
  late final pool =
      widget.workspaces.connection.resolveHost(host)?.poolKey ?? '';
  late final catalog = Catalog('$host/$pool')..load();
  final stacks = List.generate(3, (_) => GlobalKey<NavigatorState>());
  int tab = 2;
  final picked = <String, Entry>{};
  final pickRevision = ValueNotifier<int>(0);
  final selecting = ValueNotifier<bool>(false);
  bool get picking => widget.mode != null;
  void finish(List<Entry> values) {
    if (active) Navigator.pop(context, values);
  }

  void pick(Entry e) {
    if (widget.mode == PickMode.workspace) {
      finish([e]);
      return;
    }
    setState(() {
      if (picked.remove(e.path) == null) picked[e.path] = e;
    });
    pickRevision.value++;
  }

  bool get active =>
      mounted &&
      widget.workspaces.connection.resolveHost(host)?.poolKey == pool;
  void close() => Navigator.pop(context);
  @override
  void dispose() {
    pickRevision.dispose();
    selecting.dispose();
    catalog.dispose();
    super.dispose();
  }

  Route<void> route(String? path, int index) =>
      CupertinoPageRoute<void>(builder: (_) => _Directory(this, path, index));
  @override
  Widget build(BuildContext context) {
    void selectTab(int i) {
      if (tab == i) {
        stacks[i].currentState!.popUntil((r) => r.isFirst);
      }
      setState(() => tab = i);
    }

    return Scaffold(
      body: IndexedStack(
        index: tab,
        children: [
          for (var i = 0; i < 3; i++)
            NavigatorPopHandler<void>(
              enabled: tab == i,
              onPopWithResult: (_) {
                if (tab == i) stacks[i].currentState!.maybePop();
              },
              child: Navigator(
                key: stacks[i],
                onGenerateRoute: (_) =>
                    route(i == 2 ? widget.rootPath : null, i),
              ),
            ),
        ],
      ),
      bottomNavigationBar: ValueListenableBuilder<bool>(
        valueListenable: selecting,
        builder: (_, selecting, child) =>
            selecting ? const SizedBox.shrink() : child!,
        child: picked.isNotEmpty
            ? SafeArea(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    TextButton(
                      onPressed: () {
                        setState(picked.clear);
                        pickRevision.value++;
                      },
                      child: Text(tr(context, '清空', 'Clear')),
                    ),
                    FilledButton(
                      onPressed: () => finish(picked.values.toList()),
                      child: Text(
                        '${tr(context, "添加", "Add")} (${picked.length})',
                      ),
                    ),
                  ],
                ),
              )
            : Theme.of(context).platform == TargetPlatform.iOS
            ? CupertinoTabBar(
                currentIndex: tab,
                activeColor: Theme.of(context).colorScheme.primary,
                inactiveColor: Theme.of(context).colorScheme.onSurfaceVariant,
                backgroundColor: Theme.of(context)
                    .colorScheme
                    .surfaceContainerLow,
                iconSize: 22,
                onTap: selectTab,
                items: [
                  BottomNavigationBarItem(
                    icon: const PlatformIcon(Icons.history),
                    label: tr(context, '最近使用', 'Recents'),
                  ),
                  BottomNavigationBarItem(
                    icon: const PlatformIcon(Icons.star_outline),
                    activeIcon: const PlatformIcon(Icons.star),
                    label: tr(context, '收藏', 'Favorites'),
                  ),
                  BottomNavigationBarItem(
                    icon: const PlatformIcon(Icons.folder_outlined),
                    activeIcon: const PlatformIcon(Icons.folder),
                    label: tr(context, '浏览', 'Browse'),
                  ),
                ],
              )
            : NavigationBar(
                height: 62,
                selectedIndex: tab,
                onDestinationSelected: selectTab,
                destinations: [
                  NavigationDestination(
                    icon: const PlatformIcon(Icons.history),
                    label: tr(context, '最近使用', 'Recents'),
                  ),
                  NavigationDestination(
                    icon: const PlatformIcon(Icons.star_outline),
                    selectedIcon: const PlatformIcon(Icons.star),
                    label: tr(context, '收藏', 'Favorites'),
                  ),
                  NavigationDestination(
                    icon: const PlatformIcon(Icons.folder_outlined),
                    selectedIcon: const PlatformIcon(Icons.folder),
                    label: tr(context, '浏览', 'Browse'),
                  ),
                ],
              ),
      ),
    );
  }
}

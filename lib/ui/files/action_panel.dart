import 'package:flutter/material.dart';
import 'package:adaptive_ui/surfaces.dart';

import 'catalog.dart';

typedef ActionSpec = (String, IconData, String, String);

Future<String?> showFilePanel(
  BuildContext context,
  Entry e, {
  required bool starred,
  required bool relative,
  required bool canChat,
  required bool canStart,
  required bool canSelect,
  required bool canPick,
  required bool picked,
  required bool recent,
}) {
  final folder = e.isDirectory;
  final quick = <ActionSpec>[
    ('copy', Icons.copy, '拷贝路径', 'Copy path'),
    (
      'star',
      starred ? Icons.star : Icons.star_border,
      starred ? '取消收藏' : '收藏',
      starred ? 'Unfavorite' : 'Favorite',
    ),
    if (folder)
      ('search', Icons.search, '搜索', 'Search')
    else
      ('save', Icons.download, '下载', 'Download'),
    if (folder && canChat)
      ('context', Icons.add_comment_outlined, '加入聊天', 'Add to chat')
    else if (folder)
      ('info', Icons.info_outline, '信息', 'Info')
    else
      ('share', Icons.ios_share, '分享', 'Share'),
  ];
  final primary = <ActionSpec>[
    if (canPick)
      (
        'pick',
        Icons.check_circle_outline,
        picked ? '取消选择' : '选择',
        picked ? 'Deselect' : 'Select',
      ),
    if (!folder && canChat)
      ('context', Icons.add_comment_outlined, '添加到当前聊天', 'Add to chat'),
    (
      'open',
      folder ? Icons.folder_open : Icons.visibility_outlined,
      folder ? '打开目录' : '打开预览',
      'Open',
    ),
    ('copies', Icons.content_copy, '更多拷贝方式', 'More copy options'),
    if (folder)
      ('register', Icons.workspaces_outline, '保存为工作区', 'Save as workspace'),
    if (folder && canStart)
      ('workspace', Icons.chat_bubble_outline, '在此新建聊天', 'Start chat here'),
    ('parent', Icons.folder_open, '所在目录', 'Show enclosing folder'),
    if (folder && e.path != '/')
      (
        'size',
        Icons.storage,
        '计算大小（跳过受保护文件）',
        'Calculate size (excluding protected files)',
      ),
    if (canSelect) ('select', Icons.check_circle_outline, '选择多个项目', 'Select'),
    if (recent) ('remove', Icons.history, '移出最近使用', 'Remove from recents'),
  ];
  final copies = <ActionSpec>[
    ('name', Icons.title, '拷贝名称', 'Copy name'),
    if (!folder && e.name.lastIndexOf('.') > 0)
      ('stem', Icons.short_text, '不含扩展名的名称', 'Name without extension'),
    ('copy', Icons.copy, '拷贝路径', 'Copy path'),
    if (relative)
      (
        'relative',
        Icons.account_tree_outlined,
        '工作区相对路径',
        'Workspace-relative path',
      ),
    ('shell', Icons.terminal, '终端路径（带引号）', 'Shell-quoted path'),
    ('parentPath', Icons.folder_outlined, '上级目录路径', 'Parent path'),
    ('link', Icons.link, 'Markdown 链接', 'Markdown link'),
    ('summary', Icons.summarize_outlined, '信息摘要', 'Summary'),
  ];
  bool more = false;
  return adaptiveSheet<String>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    constraints: BoxConstraints(
      maxWidth: 600,
      maxHeight: MediaQuery.sizeOf(context).height * .82,
    ),
    builder: (c) => StatefulBuilder(
      builder: (c, update) {
        String label(ActionSpec a) => tr(c, a.$3, a.$4);
        void choose(String id) {
          if (id == 'copies') {
            update(() => more = true);
          } else {
            Navigator.pop(c, id);
          }
        }

        return SafeArea(
          child: ListView(
            key: ValueKey(more),
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            children: [
              ListTile(
                leading: more
                    ? BackButton(onPressed: () => update(() => more = false))
                    : Icon(
                        Kind.of(e).icon,
                        color: Theme.of(c).colorScheme.primary,
                        size: 34,
                      ),
                title: Text(
                  more ? tr(c, '更多拷贝方式', 'More copy options') : e.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  e.path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: tr(c, '显示信息', 'Get info'),
                  icon: const Icon(Icons.info_outline),
                  onPressed: () => choose('info'),
                ),
              ),
              if (!more)
                LayoutBuilder(
                  builder: (c, b) {
                    final n =
                        b.maxWidth < 300 ||
                            MediaQuery.textScalerOf(c).scale(13) > 18
                        ? 2
                        : 4;
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final a in quick)
                          SizedBox(
                            width: (b.maxWidth - 8 * (n - 1)) / n,
                            child: TextButton(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                backgroundColor: Theme.of(c)
                                    .colorScheme
                                    .surfaceContainerHighest
                                    .withValues(alpha: .55),
                              ),
                              onPressed: () => choose(a.$1),
                              child: Column(
                                children: [
                                  Icon(a.$2),
                                  const SizedBox(height: 6),
                                  Text(
                                    label(a),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              const SizedBox(height: 10),
              Card(
                elevation: 0,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final a in more ? copies : primary)
                      ListTile(
                        leading: Icon(a.$2, size: 21),
                        title: Text(label(a)),
                        trailing: a.$1 == 'copies'
                            ? const Icon(Icons.chevron_right)
                            : null,
                        onTap: () => choose(a.$1),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

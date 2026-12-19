part of 'tool_hub.dart';

extension _PhoneReview on _Hub {
  Widget phoneAccess() {
    final link = chat.phoneBridge;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(link == null ? Icons.link : Icons.link_off),
      title: Text(
        link == null
            ? tr('新建可申请手机资料的对话', 'New chat with phone references')
            : tr('关闭手机资料访问', 'Revoke phone access'),
      ),
      subtitle: Text(
        tr(
          '仅支持兼容的 Codex / ACP。只读，每次预览，最长 30 分钟。',
          'Compatible Codex / ACP only. Review each read. Expires after 30 minutes.',
        ),
      ),
      enabled: link != null || chat.canStartPhone,
      onTap: () => guard(() async {
        if (link != null) {
          await link.close();
          return;
        }
        final controller = chat;
        final target = controller.activeConversation;
        final host = controller.connection.savedHosts[target?.hostKey];
        final owner = agent;
        final nav = Navigator.of(context, rootNavigator: true);
        if (host == null ||
            !await ask(
              tr('新对话 · 每次分享前确认', 'New chat · Review each disclosure'),
              '${host.user}@${host.host}:${host.port}\n${host.fingerprint}\n${target?.agentTitle} · $owner\n${tr("可申请搜索所选助手的资料、本机对话与归档，或查看上下文用量。锁屏、离开会话或断线后撤销。不传手机密钥。", "Can request library, history including archives, or usage. Switching chats, backgrounding or disconnecting revokes access.")}',
            )) {
          return;
        }
        if (!mounted ||
            target != controller.activeConversation ||
            host != controller.connection.savedHosts[target?.hostKey]) {
          return;
        }
        bool active = true;
        AppLifecycleListener? listener;
        void disposeListener() {
          listener?.dispose();
          listener = null;
        }

        listener = AppLifecycleListener(
          onStateChange: (s) {
            if (s != AppLifecycleState.resumed) {
              active = false;
              unawaited(controller.phoneBridge?.close());
            }
          },
        );
        final input = widget.composer;
        final before = input?.text;
        final ok = await controller.startPhone(
          (kind, q, valid) =>
              reviewPhone(nav, controller, owner, kind, q, valid),
          () =>
              active &&
              nav.mounted &&
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed,
          disposeListener,
          draft: before,
        );
        if (!ok) {
          disposeListener();
          throw ModelFailure(
            tr(
              '后端未接入，请使用资料页手动引用',
              'Unavailable. Select excerpts in Library instead.',
            ),
          );
        }
        if (mounted) {
          if (input != null && input.text == before) input.clear();
          Navigator.of(context).popUntil((r) => r.isFirst);
        }
      }),
    );
  }
}

Future<String?> reviewPhone(
  NavigatorState nav,
  ChatController chat,
  String owner,
  String kind,
  String query,
  bool Function() valid,
) async {
  final snapshot = chat.activeConversation;
  final message = chat.entries.lastOrNull;
  final db = chat.hub;
  bool permitted(String name) =>
      !db.unavailable && !db.disabled(owner).contains(name);
  bool shareable(Json row) =>
      permitted(row['kind'] == 'memory' ? 'memory_search' : 'knowledge_search');
  final history = <Json>[];
  final hits = <String>[];
  final records = <Json>[];
  if (kind == 'history') {
    if (!permitted('history_search')) return null;
    for (final row in Recall.history(
      chat.searchableConversations,
      query,
    ).take(20)) {
      history.add(row);
      hits.add('${row["title"]}\n${row["excerpt"]}');
    }
  } else if (kind == 'library') {
    for (final row in Recall.find(db, owner, query).where(shareable).take(20)) {
      records.add(row);
      final preview = Recall.preview(row, query);
      hits.add('${preview["title"]}\n${preview["excerpt"]}');
    }
  } else {
    final u = snapshot?.latestUsage;
    if (u != null) {
      hits.add(
        jsonEncode({
          'used': u.contextUsed,
          'window': u.contextWindow,
          'estimate': u.estimated,
        }),
      );
    }
  }
  bool current() =>
      nav.mounted &&
      valid() &&
      snapshot == chat.activeConversation &&
      identical(message, chat.entries.lastOrNull) &&
      (kind != 'history' || permitted('history_search')) &&
      (kind != 'context' || permitted('context_status')) &&
      records.every((e) => shareable(e) && identical(db.get(e['id']), e));
  if (!current()) return null;
  final selected = <int>{};
  String content() => selected.map((i) => hits[i]).join('\n\n');
  String t(String z, String e) => localText(nav.context, z, e);
  bool preview = false;
  final route = DialogRoute<String>(
    context: nav.context,
    barrierDismissible: false,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(
          '${snapshot?.agentTitle} · ${snapshot?.hostLabel}\n${t("请求手机资料", "Phone reference request")}',
        ),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$kind · $query'),
            if (preview)
              SelectableText(content())
            else ...[
              if (hits.isEmpty)
                Text(t('无匹配，仅手机可见', 'No matches. Visible only here.')),
              for (final (i, hit) in hits.indexed)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  subtitle: history.isEmpty
                      ? null
                      : Text(
                          [
                            history[i]['agent'],
                            history[i]['host'],
                          ].whereType<String>().join(' · '),
                        ),
                  title: Text(
                    hit,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: selected.contains(i),
                  onChanged: (v) => set(() {
                    if (v == true) {
                      selected.add(i);
                    } else {
                      selected.remove(i);
                    }
                  }),
                ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(t('拒绝', 'Deny')),
          ),
          if (preview)
            TextButton(
              onPressed: () => set(() => preview = false),
              child: Text(t('重选', 'Edit')),
            ),
          FilledButton(
            onPressed: selected.isEmpty || content().length > 12000
                ? null
                : () {
                    if (preview) {
                      Navigator.pop(c, content());
                    } else {
                      set(() => preview = true);
                    }
                  },
            child: Text(
              preview
                  ? t('仅发送以上内容', 'Send these excerpts')
                  : t('预览所选', 'Preview selection'),
            ),
          ),
        ],
      ),
    ),
  );
  final timer = Timer.periodic(const Duration(milliseconds: 300), (_) {
    if (!current() && route.isActive) nav.removeRoute(route);
  });
  try {
    final text = await nav.push(route);
    if (!current() || text == null) return null;
    if (kind == 'history') {
      final latest = Recall.history(chat.searchableConversations, query);
      if (!selected.every(
        (i) => latest.any((e) => jsonEncode(e) == jsonEncode(history[i])),
      )) {
        return null;
      }
    }
    return text;
  } finally {
    timer.cancel();
  }
}

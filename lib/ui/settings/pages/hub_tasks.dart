part of 'tool_hub.dart';

extension _Tasks on _Hub {
  String stateName(String state) => tr(
    const {
          'running': '执行中',
          'completed': '已完成',
          'cancelled': '已取消',
          'failed': '失败',
          'waiting': '待审批',
          'starting': '启动中',
          'paused': '已暂停',
          'interrupted': '已中断',
          'scheduled': '定时',
          'blocked': '需处理',
          'denied': '已拒绝',
          'unconfirmed': '结果未知',
        }[state] ??
        '待核实',
    state,
  );
  String when(Json row) {
    final dt =
        DateTime.tryParse(row['time'] ?? '')?.toLocal() ??
        (row['due'] is int
            ? DateTime.fromMillisecondsSinceEpoch(row['due'] * 1000)
            : null);
    return dt == null
        ? ''
        : '${MaterialLocalizations.of(context).formatShortDate(dt)} ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(dt))}';
  }

  Widget tasks() {
    final ledger = {
      for (final r in store.list('run'))
        if ((r['steps'] as List?)?.isNotEmpty == true) r['id']: r,
    };
    for (final run in chat.agentRuns) {
      ledger[run.id] = run.project(ledger[run.id]);
    }
    final rows = [...store.list('job'), ...ledger.values];
    rows.sort(
      (a, b) =>
          (b['time'] ?? '').toString().compareTo((a['time'] ?? '').toString()),
    );
    final filtered = rows.where(
      (r) =>
          taskFilter == 'all' ||
          r['state'] == taskFilter ||
          taskFilter == 'running' &&
              ['paused', 'starting'].contains(r['state']) ||
          taskFilter == 'failed' &&
              ['blocked', 'interrupted'].contains(r['state']),
    );
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        FilledButton.tonalIcon(
          onPressed: () => guard(schedule),
          label: Text(tr('交给可信电脑', 'Run on trusted computer')),
          icon: const Icon(Icons.add_task),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final f in [
                'all',
                'running',
                'waiting',
                'cancelled',
                'scheduled',
                'completed',
                'failed',
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(f == 'all' ? tr('全部', 'All') : stateName(f)),
                    selected: taskFilter == f,
                    onSelected: (_) => redraw(() => taskFilter = f),
                  ),
                ),
            ],
          ),
        ),
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              tr(
                '这里显示工具调用、流程和电脑任务。普通问答保留在聊天中。',
                'Tool runs, flows and computer jobs appear here. Ordinary replies stay in chat.',
              ),
            ),
          ),
        for (final r in filtered) task(r),
      ],
    );
  }

  Widget task(Json row) {
    final live = store.live[row['id']];
    final remote = row['kind'] == 'job';
    final state = row['state'];
    final spec = row['spec'];
    final message = row['message'];
    return ExpansionTile(
      key: PageStorageKey(row['id']),
      leading: Icon(remote ? Icons.computer : Icons.phone_iphone),
      title: Text(
        row['goal'] ?? spec['task'],
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          stateName(state),
          if (row['name'] != null) row['name'],
          when(row),
        ].join(' · '),
      ),
      children: [
        if (widget.composer != null && live == null && chat.activeId == origin)
          draft(
            remote
                ? jsonEncode({
                    'task': spec['task'],
                    'state': state,
                    'result': row['result'],
                  })
                : HubNetwork.excerpt(
                    jsonEncode({
                      'goal': row['goal'],
                      'state': state,
                      'steps': row['steps'],
                    }),
                    12000,
                  ),
          ),
        if (remote) ...[
          SelectableText(
            '${spec["exe"]} · ${spec["cwd"]}\n${DateTime.fromMillisecondsSinceEpoch((row["due"] ?? spec["due"]) * 1000)} · ${spec["interval"]}s\n${row["result"] ?? ""}',
          ),
          if (state == 'blocked')
            Text(
              tr(
                '请检查电脑上的登录、CLI 和目录，然后手动恢复。',
                'Check login, CLI and workspace before resuming.',
              ),
            ),
          Wrap(
            children: [
              for (final a in [
                'status',
                if (['scheduled', 'running'].contains(state)) 'pause',
                if (['paused', 'blocked'].contains(state)) 'resume',
                if (!['completed', 'cancelled'].contains(state)) 'cancel',
              ])
                TextButton(
                  onPressed: () => guard(() async {
                    if (a == 'status' || await ask(a, jsonEncode(spec))) {
                      await chat.remoteJob(row, a);
                    }
                  }),
                  child: Text(
                    tr(
                      const {
                        'status': '刷新',
                        'pause': '暂停',
                        'resume': '恢复',
                        'cancel': '取消',
                      }[a]!,
                      a,
                    ),
                  ),
                ),
            ],
          ),
        ] else ...[
          Text('${row["model"] ?? ""} · ${row["tokens"] ?? 0} tokens'),
          if (message != null)
            for (final step in message.toolCalls) ToolRow(call: step)
          else
            for (final s in row['steps'])
              ListTile(
                title: Text('${s["tool"]} · ${stateName(s["state"])}'),
                subtitle: SelectableText('${s["args"]}\n${s["output"] ?? ""}'),
              ),
          if (live != null)
            Wrap(
              children: [
                TextButton(
                  onPressed: () {
                    live.paused = !live.paused;
                    store.changed();
                  },
                  child: Text(
                    live.paused
                        ? tr('恢复', 'Resume')
                        : tr('下一步暂停', 'Pause next'),
                  ),
                ),
                TextButton(
                  onPressed: () => guard(() async {
                    live.steering =
                        await prompt(tr('下一轮补充指令', 'Next round instruction')) ??
                        live.steering;
                  }),
                  child: Text(tr('补充指令', 'Steer')),
                ),
                TextButton(
                  onPressed: live.cancel,
                  child: Text(tr('停止', 'Stop')),
                ),
              ],
            )
          else
            TextButton(
              onPressed: () => store.remove(row['id']),
              child: Text(tr('清除记录', 'Remove record')),
            ),
        ],
      ],
    );
  }

  Future<void> schedule() async {
    final targets = chat.targets;
    if (targets.isEmpty) {
      await ask(
        tr('暂无可用电脑', 'No eligible computer'),
        tr(
          '请先保存已验证主机和绝对路径的 Codex 或 Claude Agent。',
          'Save a verified host and an absolute Codex or Claude CLI path first.',
        ),
      );
      return;
    }
    var target = targets.keys.first, goal = '', repeat = 0;
    DateTime? due;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, u) => AlertDialog(
          scrollable: true,
          title: Text(tr('电脑任务', 'Computer task')),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButton<String>(
                  isExpanded: true,
                  value: target,
                  items: [
                    for (final e in targets.entries)
                      DropdownMenuItem(
                        value: e.key,
                        child: Text(
                          '${e.value.$1.displayLabel} · ${e.value.$2.title}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (s) => u(() => target = s!),
                ),
                TextField(
                  maxLines: null,
                  decoration: InputDecoration(
                    labelText: tr('只读任务', 'Read-only task'),
                  ),
                  onChanged: (s) => goal = s,
                ),
                TextButton(
                  onPressed: () async {
                    final now = DateTime.now();
                    final day = await showDatePicker(
                      context: c,
                      firstDate: now,
                      lastDate: DateTime(now.year + 2),
                    );
                    if (day == null || !c.mounted) return;
                    final t = await showTimePicker(
                      context: c,
                      initialTime: TimeOfDay.now(),
                    );
                    if (t != null && c.mounted) {
                      u(
                        () => due = day.add(
                          Duration(hours: t.hour, minutes: t.minute),
                        ),
                      );
                    }
                  },
                  child: Text(
                    due?.toString() ?? tr('立即 · 点按定时', 'Now · set time'),
                  ),
                ),
                DropdownButton<int>(
                  isExpanded: true,
                  value: repeat,
                  items: [
                    for (final s in [0, 3600, 86400, 604800])
                      DropdownMenuItem(
                        value: s,
                        child: Text(
                          s == 0
                              ? tr('仅一次', 'Once')
                              : tr('每 ${s ~/ 3600} 小时', 'Every ${s ~/ 3600}h'),
                        ),
                      ),
                  ],
                  onChanged: (s) => u(() => repeat = s!),
                ),
                Text(
                  tr(
                    '使用电脑现有账号。暂停会中断本轮，恢复会重新执行。',
                    'Uses the computer account. Resume restarts interrupted work.',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('检查任务', 'Review')),
            ),
          ],
        ),
      ),
    );
    if (ok == true && goal.trim().isNotEmpty) {
      if (due?.isBefore(DateTime.now()) == true) throw const FormatException();
      await chat.submitRemote(
        target,
        goal,
        (due ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000,
        repeat,
        ask,
      );
    }
  }

  Widget library() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      selector(),
      libraryHeader(),
      FilledButton.tonalIcon(
        onPressed: () => guard(() async {
          final f = (await FilePicker.pickFiles(
            type: FileType.custom,
            allowedExtensions: [
              'txt',
              'md',
              'csv',
              'json',
              if (Platform.isIOS) 'pdf',
            ],
          )).firstOrNull;
          if (f == null) return;
          final pdf = f.name.toLowerCase().endsWith('.pdf');
          if (await f.xFile.length() > (pdf ? 10000000 : 500000)) {
            throw const FormatException();
          }
          final bytes = await f.xFile.readAsBytes();
          final text = pdf
              ? (await const MethodChannel('agent_chat/library')
                        .invokeMethod<String>('pdf', bytes) ??
                    '')
              : utf8.decode(bytes);
          if (text.trim().isEmpty || text.length > 500000) {
            throw const FormatException();
          }
          if (await ask(f.name, HubNetwork.excerpt(text, 500))) {
            await store.save({
              'id': HubStore.uid(),
              'kind': 'knowledge',
              'agent': agent,
              'title': f.name,
              'text': text,
            });
          }
        }),
        icon: const Icon(Icons.upload_file),
        label: Text(tr('导入文本资料', 'Import text files')),
      ),
      for (final kind in ['knowledge', 'memory', 'artifact']) ...[
        Padding(
          padding: const EdgeInsets.only(top: 18),
          child: Text(
            tr(
              const {
                'knowledge': '知识库',
                'memory': '记忆',
                'artifact': '生成文档',
              }[kind]!,
              kind,
            ),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        if (!store.list(kind).any((e) => e['agent'] == agent))
          ListTile(
            contentPadding: EdgeInsets.zero,
            subtitle: Text(
              kind == 'artifact'
                  ? tr(
                      '让助手整理资料并生成一份文档',
                      'Ask your assistant to generate a document',
                    )
                  : tr('点上方添加，或从对话中保存', 'Add above or save from a message'),
            ),
          ),
        for (final e
            in libraryQuery.isEmpty
                ? store.list(kind)
                : Recall.find(
                    store,
                    agent,
                    libraryQuery,
                    kind: kind,
                    project: chat.toolScope?.id,
                  ))
          if (e['agent'] == agent)
            ExpansionTile(
              title: Text(e['title']),
              subtitle: Text('${e["source"] ?? kind} · v${e["version"] ?? 1}'),
              children: [
                SelectableText(e['text']),
                actions(e),
                if (widget.composer != null && chat.activeId == origin)
                  draft(HubNetwork.excerpt(e['text'], 12000)),
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => guard(() async {
                        final s = await prompt(e['title'], initial: e['text']);
                        if (s != null) {
                          await store.save({
                            ...e,
                            'text': s,
                            'version': (e['version'] ?? 1) + 1,
                            'automatic': false,
                          });
                        }
                      }),
                    ),
                    IconButton(
                      icon: const Icon(Icons.share_outlined),
                      onPressed: () => guard(() async {
                        final box = context.findRenderObject() as RenderBox;
                        final name = (e['title'] as String).replaceAll(
                          RegExp(r'[^\w\u4e00-\u9fff.-]'),
                          '_',
                        );
                        await SharePlus.instance.share(
                          ShareParams(
                            files: [
                              XFile.fromData(
                                utf8.encode(e['text']),
                                mimeType: 'text/plain',
                              ),
                            ],
                            fileNameOverrides: [
                              name.endsWith('.csv') ? name : '$name.md',
                            ],
                            sharePositionOrigin:
                                box.localToGlobal(Offset.zero) & box.size,
                          ),
                        );
                      }),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => guard(() async {
                        if (await ask(tr('删除', 'Delete'), e['title'])) {
                          store.remove(e['id']);
                        }
                      }),
                    ),
                  ],
                ),
              ],
            ),
      ],
    ],
  );
}

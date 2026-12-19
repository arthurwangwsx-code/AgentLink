part of 'chat_controller.dart';

extension AgentHub on ChatController {
  ToolRegistry registryFor(
    ConversationRecord? conv,
    bool Function() valid, {
    String? agent,
  }) {
    late ToolRegistry registry;
    registry = ToolRegistry(
      connection,
      commandPolicy,
      conv == null ? null : _scopes[conv.id],
      valid,
      hub: hub,
      access: conv == null
          ? AccessLevel.ask
          : _levels[conv.id] ?? AccessLevel.ask,
      agent: agent ?? conv?.assistantId ?? 'general',
      mode: conv?.isLocal == true ? conv!.modeId ?? 'standard' : 'standard',
      manage: (name, args, ask) => _manage(registry, name, args, ask),
    );
    return registry;
  }

  List<HostProfile> get hubHosts => connection.savedHosts.values
      .where((h) => h.fingerprint.isNotEmpty)
      .toList();
  String targetId(HostProfile h, AgentProfile a) => sha256
      .convert(
        utf8.encode(
          jsonEncode([
            h.poolKey,
            h.hostKey,
            a.executable,
            a.cwd,
            a.configId,
            a.protocol.name,
          ]),
        ),
      )
      .toString()
      .substring(0, 20);
  Map<String, (HostProfile, AgentProfile)> get targets => {
    for (final h in hubHosts)
      for (final a in connection.candidatesForHost(h.hostKey))
        if (a.protocol != BackendProtocol.acp &&
            a.executable.startsWith('/') &&
            RegExp(r'^/(?:.*/)?(?:codex|claude)(?:-[a-z0-9_-]+)?$')
                .hasMatch(a.executable) &&
            a.args.isEmpty &&
            a.envVars.isEmpty &&
            !a.configId.startsWith('session-'))
          targetId(h, a): (h, a),
  };
  Future<Json> remoteJob(Json job, String action) async {
    final h = connection.resolveHost(job['host']);
    if (h == null ||
        h.poolKey != job['pool'] ||
        connection.permissionPolicy.isStrictDeny &&
            action != 'status' &&
            action != 'cancel') {
      throw const ModelFailure('主机或权限已改变 · Host changed');
    }
    final remote = RemoteEnvironment(connection, h, 'codex', 'codex-personal');
    if (action == 'submit') await hub.save(job);
    final response = await remote.request('job:$action', {
      'id': job['id'],
      if (action == 'submit') 'spec': job['spec'],
    });
    final latest = hub.get(job['id']);
    if (latest == null || (latest['seq'] ?? -1) > response['seq']) {
      return latest ?? job;
    }
    final next = <String, dynamic>{
      ...job,
      'seq': response['seq'],
      'state': response['state'],
      'due': response['due'],
      'result': SecretRedactor.redact(response['result']),
    };
    await hub.save(next);
    return next;
  }

  Future<Json> submitRemote(
    String target,
    String task,
    int due,
    int interval,
    Approve ask,
  ) async {
    final (h, a) = targets[target]!;
    if (!await ask(
      '${a.title} · ${h.user}@${h.host}',
      '${h.fingerprint}\n${a.executable} · ${a.cwd}\n$task\n${DateTime.fromMillisecondsSinceEpoch(due * 1000)} · $interval s\n电脑已有账号 · 只读 CLI · 可能计费 / Existing account · May incur charges',
    )) {
      throw const ModelFailure('Denied');
    }
    if (targets[target] == null) throw const ModelFailure('Target changed');
    return remoteJob({
      'id': HubStore.uid(),
      'kind': 'job',
      'host': h.hostKey,
      'pool': h.poolKey,
      'name': a.title,
      'state': 'unknown',
      'spec': {
        'task': task,
        'exe': a.executable,
        'cwd': a.cwd,
        'due': due,
        'interval': interval,
      },
    }, 'submit');
  }

  Future<String> _manage(
    ToolRegistry reg,
    String name,
    Json args,
    Approve ask,
  ) async {
    Future<bool> approve(String title, String details) async {
      final ok = await ask(title, details);
      reg.check();
      return ok && reg.enabled(name);
    }

    final assistants = await catalog.visible();
    reg.check();
    switch (name) {
      case 'history_search':
        final q = (args['query'] as String).toLowerCase();
        if (q.trim().isEmpty) throw const FormatException();
        final hits = Recall.history(
          searchableConversations,
          q,
        ).take(8).toList();
        if (hits.isEmpty) return 'No results';
        final text = jsonEncode(hits);
        return await approve('跨会话历史 → 当前模型 · Share history', text)
            ? text
            : 'Denied';
      case 'list_agents':
      case 'list_hosts':
        final text = jsonEncode(
          name == 'list_agents'
              ? [
                  for (final a in assistants) {'name': a.name, 'id': a.id},
                  for (final e in targets.entries)
                    {
                      'name': e.value.$2.title,
                      'host': e.value.$1.displayLabel,
                      'id': e.key,
                    },
                ]
              : [
                  for (final h in hubHosts)
                    {
                      'id': h.hostKey,
                      'name': h.displayLabel,
                      'online': connection.isHostConnected(h.hostKey),
                      'agents': connection
                          .candidatesForHost(h.hostKey)
                          .map((a) => a.title)
                          .toList(),
                    },
                ],
        );
        return await approve('资源列表 → 当前模型 · Inventory', text) ? text : 'Denied';
      case 'delegate':
        final task = args['task'] as String, id = args['agent'] as String;
        if (targets.containsKey(id)) {
          var job = await submitRemote(
            id,
            task,
            DateTime.now().millisecondsSinceEpoch ~/ 1000,
            0,
            approve,
          );
          for (
            int i = 0;
            i < 90 &&
                ['running', 'scheduled', 'starting'].contains(job['state']);
            i++
          ) {
            await Future<void>.delayed(const Duration(seconds: 2));
            reg.check();
            job = await remoteJob(job, 'status');
          }
          return job['state'] == 'completed'
              ? job['result']
              : 'Task ${job["id"]} · ${job["state"]}. Check task center.';
        }
        final a = assistants
            .where((v) => v.id == id && id != reg.agent)
            .firstOrNull;
        if (a == null) throw const ModelFailure('Unknown or recursive Agent');
        final resolved = await catalog.resolve(a);
        if (resolved == null) throw const ModelFailure('Configure Agent first');
        final (channel, model) = resolved;
        final grant = 'grant-${reg.agent}-$id';
        if ((reg.scope != null ||
                hub.get(grant)?['revision'] !=
                    '${channel.id}/${channel.revision}/$model') &&
            !await approve('${a.name} · $model', '${channel.baseUrl}\n$task')) {
          return 'Denied';
        }
        reg.check();
        final client = http.Client();
        reg.delegates.add(client);
        try {
          final key = await catalog.key(channel.id);
          reg.check();
          final result = StringBuffer();
          final calls = await ModelProvider(channel, key, client).complete(
            [
              {'role': 'user', 'content': task},
            ],
            a.prompt,
            model,
            [],
            result.write,
            (_) {},
          );
          if (calls.isNotEmpty) {
            throw const ModelFailure('Read-only delegation');
          }
          return SecretRedactor.redact(result.toString());
        } finally {
          client.close();
          reg.delegates.remove(client);
        }
      default:
        final host = hubHosts
            .where((h) => h.hostKey == args['host'])
            .firstOrNull;
        if (host == null) throw const ModelFailure('Unknown host');
        final profile = args['profile'] as String;
        final remote = RemoteEnvironment(
          connection,
          host,
          profile.split('-').first,
          profile,
        );
        final title = '${host.user}@${host.host} · $profile';
        if (!remote.valid ||
            !await approve(
              title,
              '${host.fingerprint}\n检测 CLI、依赖及托管状态 · Inspect CLI, dependencies & profile',
            )) {
          return 'Denied';
        }
        final before = await remote.request('probe');
        if (name == 'inspect_environment') {
          return jsonEncode({
            for (final k in [
              'os',
              'arch',
              'version',
              'node',
              'npm',
              'free',
              'installed',
              'drift',
              'model',
              'default',
              'profiles',
            ])
              k: before[k],
          });
        }
        final op = args['action'];
        if (![
          'install',
          'upgrade',
          'repair',
          'apply',
          'default',
          'rollback',
        ].contains(op)) {
          throw const FormatException();
        }
        final payload = <String, dynamic>{'revision': before['revision']};
        var details =
            '$op · ${before["exe"]} · ${before["version"]}\n${before["rc"]}';
        if (op == 'apply') {
          final choice = (await catalog.choices())
              .where(
                (v) =>
                    v.$1.id == args['channel'] &&
                    v.$2 == args['model'] &&
                    RemoteEnvironment.compatible(remote.cli, v.$1),
              )
              .firstOrNull;
          if (choice == null || before['vault'] == '') {
            throw const ModelFailure(
              'Use remote environment settings for file storage or compatible channels',
            );
          }
          final (ch, m) = choice;
          details =
              '持久写入电脑凭据库 · Save key in ${before["vault"]}\n${ch.name} · ${ch.normalizedBaseUrl} · $m\n${before["path"]}';
          if (!await approve(title, details)) return 'Denied';
          final secret = await catalog.key(ch.id);
          ch.endpoint('models', secret);
          if (secret.isEmpty ||
              !(await catalog.choices()).any(
                (v) =>
                    v.$1.id == ch.id &&
                    v.$1.revision == ch.revision &&
                    v.$2 == m,
              )) {
            throw const ModelFailure('Channel changed');
          }
          payload.addAll({
            'source': ch.id,
            'channelRevision': ch.revision,
            'model': m,
            'protocol': ch.protocol.wireName,
            'url': ch.normalizedBaseUrl,
            'secret': secret,
            'bearer': ch.bearer,
            'storage': before['vault'],
          });
        } else {
          if (['install', 'upgrade', 'repair'].contains(op)) {
            details +=
                ' \n执行 npm 安装脚本 · Run npm scripts · ${remote.cli == "codex" ? "@openai/codex" : "@anthropic-ai/claude-code"}';
          }
          if (!await approve(title, details)) return 'Denied';
        }
        reg.check();
        await remote.request(op, payload);
        final after = await remote.request('probe');
        if (op == 'apply') await remote.register(after);
        return jsonEncode({
          'version': after['version'],
          'installed': after['installed'],
          'default': after['default'],
          'model': after['model'],
          'drift': after['drift'],
        });
    }
  }
}

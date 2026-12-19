part of 'tool_registry.dart';

extension WorkspaceTools on ToolRegistry {
  List<ToolScope> get workspaces =>
      scope == null ? [] : [scope!, ...scope!.additional];
  ToolRegistry scoped(String id) {
    final match = workspaces.where((s) => s.id == id).firstOrNull;
    if (match == null ||
        !match.matches(connection.savedHosts[match.host.hostKey])) {
      throw const ModelFailure('Workspace authorization changed');
    }
    return ToolRegistry(
      connection,
      policy,
      match,
      () => !stopped && valid(),
      agent: agent,
      mode: mode,
      hub: hub,
      access: access,
    );
  }

  Future<String> workspaceAction(String name, Json args, Approve ask) async {
    check();
    if (name == 'workspace_list') {
      final details = jsonEncode([
        for (final s in workspaces)
          if (s.matches(connection.savedHosts[s.host.hostKey]))
            {
              'workspace': s.id,
              'host': s.host.displayLabel,
              'cwd': s.cwd,
              'write': s.modify,
            },
      ]);
      return await ask('授权工作区 → 模型 · Share workspaces', details)
          ? details
          : 'Denied';
    }
    Future<String> use(
      String id,
      String action,
      Json data, {
      bool confirm = false,
    }) async {
      if (!ToolRegistry.sshNames.contains(action) || !enabled(name)) {
        throw const FormatException();
      }
      final r = scoped(id);
      children.add(r);
      try {
        return await r.execute(
          action,
          data,
          ask,
          forceReview: confirm || workspaces.length > 1,
        );
      } finally {
        children.remove(r);
        await r.stop();
      }
    }

    if (name == 'workspace_call') {
      final params = jsonDecode(args['arguments']);
      if (params is! Json) throw const FormatException();
      return use(args['workspace'], args['tool'], params);
    }
    final from = args['source'], to = args['target'];
    final a = scoped(from).scope!, b = scoped(to).scope!;
    if (!b.modify ||
        !enabled(name) ||
        !await ask(
          '跨工作区复制 · Copy text',
          '${a.host.displayLabel}:${a.cwd}/${args["path"]}\n→ ${b.host.displayLabel}:${b.cwd}/${args["destination"]}',
        )) {
      return 'Denied';
    }
    check();
    final text = await use(from, 'read_text', {'path': args['path']});
    if (text == 'Denied') return text;
    return use(to, 'write_text', {
      'path': args['destination'],
      'text': text,
    }, confirm: true);
  }
}

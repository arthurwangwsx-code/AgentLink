part of 'tool_registry.dart';

extension HubTools on ToolRegistry {
  static const labels = {
    'context_status': '上下文余量',
    'context_breakdown': '上下文组成',
    'context_compact': '压缩上下文',
    'context_recall': '回顾历史',
    'usage_status': '本轮用量',
    'skill_search': '搜索技能',
    'skill_describe': '技能说明',
    'skill_load': '加载技能',
    'skill_resources': '技能资料',
    'workspace_list': '授权工作区',
    'workspace_call': '通用 SSH',
    'files_transfer': '跨目录复制文本',
    'memory_search': '搜索记忆',
    'memory_get': '读取记忆',
    'memory_update': '更新记忆',
    'memory_delete': '删除记忆',
    'knowledge_list': '浏览资料',
    'knowledge_read': '读取资料',
    'knowledge_save': '保存知识',
    'document_update': '修改文档',
    'clock': '设备时间',
    'calculate': '计算器',
    'date_shift': '日期推算',
    'convert_units': '单位转换',
    'base64': '文本编码',
    'capability_status': '当前能力',
    'tool_search': '发现工具',
    'tool_describe': '工具说明',
    'tool_call': '调用工具',
    'list_files': '浏览目录',
    'find_files': '查找文件',
    'read_text': '读取文本',
    'write_text': '写入文本',
    'create_directory': '新建目录',
    'run_command': '执行命令',
    'system_info': '系统与磁盘',
    'git_status': 'Git 状态',
    'git_diff': 'Git 差异',
    'git_log': '提交记录',
    'git_branches': '分支列表',
    'web_read': '阅读网页',
    'web_search': '网页搜索',
    'knowledge_search': '检索知识',
    'history_search': '检索历史',
    'save_memory': '保存记忆',
    'create_document': '生成文档',
    'list_hosts': '查看主机',
    'list_agents': '发现助手',
    'list_models': '可用模型',
    'delegate': '委派任务',
    'create_agent': '创建助手',
    'inspect_environment': '检查远程环境',
    'configure_environment': '配置远程环境',
    'list_tasks': '任务记录',
    'set_plan': '更新计划',
  };
  String group(String n) {
    if (!ToolRegistry.definitions.containsKey(n)) return '自定义 · Custom';
    if (n.startsWith('memory_') ||
        n.startsWith('knowledge_') ||
        n.startsWith('document_')) {
      return '研究 · Research';
    }
    if (n.startsWith('workspace_') ||
        n == 'files_transfer' ||
        ToolRegistry.sshNames.contains(n)) {
      return 'SSH · Git';
    }
    if ([
      'web_read',
      'web_search',
      'knowledge_search',
      'history_search',
      'save_memory',
      'create_document',
    ].contains(n)) {
      return '研究 · Research';
    }
    if ([
      'list_hosts',
      'list_agents',
      'list_models',
      'delegate',
      'create_agent',
      'inspect_environment',
      'configure_environment',
      'list_tasks',
      'set_plan',
    ].contains(n)) {
      return '管理 · Agents';
    }
    return '基础 · Basic';
  }

  String label(String n) => labels[n] ?? catalog[n]?.$1 ?? n;
  List<Json> discover(String query) => [
    for (final n in catalog.keys)
      if ('$n ${label(n)} ${group(n)} ${catalog[n]!.$1}'.toLowerCase().contains(
        query.toLowerCase(),
      ))
        {'name': n, 'label': label(n), 'status': reason(n) ?? 'available'},
  ];

  (String, Json) unpack(String name, Json args) {
    if (name == 'tool_call') {
      if (!enabled(name) ||
          args.length != 2 ||
          args['name'] is! String ||
          args['arguments'] is! String) {
        throw const FormatException();
      }
      name = args['name'];
      args = jsonDecode(args['arguments']) as Json;
    }
    final fields = catalog[name]?.$2;
    if (name == 'tool_call' ||
        fields == null ||
        !enabled(name) ||
        fields.length != args.length ||
        fields.any((f) => args[f] is! String)) {
      throw const FormatException();
    }
    return (name, args);
  }

  Future<String> extra(String name, Json args, Approve ask) async {
    final store = hub!;
    final catalog = LocalCatalog(connection.secureCredentials);
    final query = args['query'] as String? ?? '';
    Future<bool> approve(String title, String details) async {
      final ok = await ask(title, details);
      check();
      return ok && enabled(name);
    }

    switch (name) {
      case 'skill_search':
        return jsonEncode(
          SkillLibrary(store, agent, projectId).search(query).take(20).toList(),
        );
      case 'skill_describe':
      case 'skill_load':
      case 'skill_resources':
        final skill = SkillLibrary(store, agent, projectId).get(args['name']);
        return jsonEncode({
          'name': skill['name'],
          'description': skill['description'],
          'version': skill['version'],
          if (name == 'skill_load') 'instructions': skill['body'],
          if (name == 'skill_resources') 'resources': skill['resources'] ?? {},
        });
      case 'context_status':
      case 'usage_status':
      case 'context_breakdown':
        return jsonEncode(
          runtimeStatus.isEmpty
              ? {'status': 'No active request'}
              : runtimeStatus,
        );
      case 'context_compact':
        compactRequested = true;
        return 'Requested for next round; current tool exchange will be preserved';
      case 'context_recall':
        if (!enabled('history_search') || manage == null) return 'Denied';
        return manage!('history_search', args, ask);
      case 'capability_status':
      case 'tool_search':
        return jsonEncode(discover(query));
      case 'tool_describe':
        final n = args['name'];
        return this.catalog.containsKey(n)
            ? jsonEncode({...schema(n), 'status': reason(n) ?? 'available'})
            : 'Unknown';
      case 'tool_call':
        final (n, a) = unpack(name, args);
        return execute(n, a, ask);
      case 'set_plan':
        return HubNetwork.excerpt(args['steps'], 2000);
      case 'date_shift':
        return DateTime.parse(args['date'])
            .add(Duration(days: int.parse(args['days'])))
            .toIso8601String();
      case 'convert_units':
        const length = {'m': 1, 'km': 1000, 'mi': 1609.344, 'ft': 0.3048},
            mass = {'kg': 1, 'g': .001, 'lb': .45359237};
        final units = length.containsKey(args['from']) ? length : mass;
        if (!units.containsKey(args['from']) ||
            !units.containsKey(args['to'])) {
          throw const FormatException();
        }
        return '${double.parse(args['value']) * units[args['from']]! / units[args['to']]!} ${args['to']}';
      case 'base64':
        return args['action'] == 'decode'
            ? utf8.decode(base64Decode(args['text']))
            : base64Encode(utf8.encode(args['text']));
      case 'web_read':
        final url = HubNetwork.endpoint(args['url']);
        if (!await approve('HTTPS · ${url.host}', url.toString())) {
          return 'Denied';
        }
        return network.read(url.toString());
      case 'web_search':
        if (!await approve('Brave Search', query)) return 'Denied';
        final key = (await store.credentials.read('hub:search'))?.password;
        if (key == null) throw const ModelFailure('Search key missing');
        check();
        return network.search(query, key);
      case 'workspace_list':
      case 'workspace_call':
      case 'files_transfer':
        return workspaceAction(name, args, ask);
      case 'knowledge_list':
      case 'knowledge_read':
      case 'knowledge_search':
      case 'memory_search':
      case 'memory_get':
      case 'memory_update':
      case 'memory_delete':
      case 'document_update':
        return recall(name, args, ask);
      case 'knowledge_save':
      case 'save_memory':
      case 'create_document':
        if (!await approve(args['title'], args['text'])) return 'Denied';
        final id = HubStore.uid();
        await store.save({
          ...args,
          'agent': agent,
          'id': id,
          'kind': name == 'knowledge_save'
              ? 'knowledge'
              : name == 'save_memory'
              ? 'memory'
              : 'artifact',
          'source': 'Agent',
          'version': 1,
        });
        return 'Saved $id · ${args['title']}';
      case 'list_models':
        if (!await approve(
          '模型列表 · Models',
          'Share model and channel identifiers with this model?',
        )) {
          return 'Denied';
        }
        return jsonEncode([
          for (final v in await catalog.choices())
            {'channel': v.$1.id, 'name': v.$1.name, 'model': v.$2},
        ]);
      case 'create_agent':
        if ((args['name'] as String).trim().isEmpty ||
            (await catalog.assistants()).any((a) => a.name == args['name'])) {
          throw const FormatException();
        }
        if (!await approve(
          '创建 Agent · ${args['name']}',
          args['instructions'],
        )) {
          return 'Denied';
        }
        await catalog.updateAssistant(
          Assistant('a${HubStore.uid()}', args['name'], args['instructions']),
        );
        return 'Created ${args["name"]}';
      case 'list_tasks':
        return jsonEncode([
          for (final r in store.list('run').take(20))
            {'id': r['id'], 'state': r['state'], 'time': r['time']},
        ]);
      default:
        final item = store.get(name);
        if (item?['kind'] == 'tool') return custom(item!, args['input'], ask);
        if (manage != null) return manage!(name, args, ask);
        throw const FormatException();
    }
  }

  Future<String> custom(Json item, String input, Approve ask) async {
    final id = item['id'], store = hub!;
    void validate() {
      check();
      if (!identical(store.get(id), item) || !enabled(id)) {
        throw const ModelFailure('Tool changed');
      }
    }

    validate();
    final template = item['template'] as String;
    if (item['type'] == 'ssh') {
      return execute('run_command', {
        'command': template.replaceAll('{{input}}', ToolRegistry.quote(input)),
      }, ask);
    }
    if (item['type'] == 'flow') {
      final steps = item['steps'] as List;
      if (steps.isEmpty || steps.length > 20) throw const FormatException();
      var value = input;
      for (final step in steps) {
        validate();
        final n = step['name'] as String;
        if (n == 'tool_call' || store.get(n)?['type'] == 'flow') {
          throw const FormatException();
        }
        if ((step['when'] ?? '') != '' && !value.contains(step['when'])) {
          continue;
        }
        final a = <String, dynamic>{
          for (final e in (step['args'] as Map).entries)
            e.key: (e.value as String)
                .replaceAll('{{input}}', input)
                .replaceAll('{{previous}}', value),
        };
        value = await execute(n, a, ask);
        if (value == 'Denied' ||
            value.startsWith('exit ') && !value.startsWith('exit 0\n')) {
          return value;
        }
        value = HubNetwork.excerpt(value);
      }
      return value;
    }
    final url = HubNetwork.endpoint(template);
    if (!await ask(
      '${item["name"]} · ${item["type"]}',
      '$url\n${item["method"] ?? ""}\n$input',
    )) {
      return 'Denied';
    }
    final key = (await store.credentials.read('hub:$id'))?.password ?? '';
    validate();
    if (item['type'] == 'mcp') {
      final name = item['method'] as String;
      final response = await network.mcpCall(
        url,
        key,
        name.isEmpty ? 'tools/list' : 'tools/call',
        name.isEmpty
            ? {}
            : {'name': name, 'arguments': jsonDecode(input) as Json},
      );
      return HubNetwork.excerpt(
        SecretRedactor.redact(
          key.isEmpty ? response : response.replaceAll(key, '[redacted]'),
        ),
      );
    }
    final post = item['method'] == 'POST';
    final endpoint = post ? url : url.replace(queryParameters: {'q': input});
    final result = await network.request(
      endpoint,
      body: post ? jsonEncode(jsonDecode(input)) : null,
      headers: {if (key.isNotEmpty) 'Authorization': 'Bearer $key'},
    );
    return HubNetwork.excerpt(
      SecretRedactor.redact(
        key.isEmpty ? result.$1 : result.$1.replaceAll(key, "[redacted]"),
      ),
    );
  }
}

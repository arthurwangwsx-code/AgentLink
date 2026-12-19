part of 'chat_controller.dart';

extension LocalChat on ChatController {
  String openLocal(
    ModelChannelProfile channel,
    String model,
    Assistant assistant, {
    String draft = '',
    String? source,
    String? currentDraft,
  }) {
    if (currentDraft != null) activeConversation?.draft = currentDraft;
    _parkDraft();
    final id = 'local-${DateTime.now().microsecondsSinceEpoch}';
    final conv = ConversationRecord(
      id: id,
      title: assistant.name,
      route: 'local:${channel.id}:${assistant.id}',
      channelId: channel.id,
      assistantId: assistant.id,
      sourceId: source,
      hostLabel: channel.name,
      agentTitle: assistant.name,
      modelId: model,
      modeId: 'standard',
      draft: draft,
    );
    conversations[id] = conv;
    activeId = id;
    configureLocal(mode: assistant.mode);
    return draft;
  }

  void configureLocal({
    required String mode,
    ToolScope? scope,
    AccessLevel level = AccessLevel.ask,
    ModelChannelProfile? channel,
    String? model,
  }) {
    final conv = activeConversation;
    if (conv == null || !conv.isLocal) return;
    final rt = runtimes.runtimeFor(conv.id);
    if (rt.running) {
      if (scope == null) {
        _levels.remove(conv.id);
        _scopes.remove(conv.id);
        unawaited(rt.session?.cancel());
        _notify();
      }
      return;
    }
    if (level == AccessLevel.full &&
        (mode != 'standard' ||
            scope == null ||
            !scope.modify ||
            !scope.matches(connection.savedHosts[scope.host.hostKey]) ||
            connection.permissionPolicy.isStrictDeny)) {
      return;
    }
    _levels[conv.id] = level;
    rt.detachSession(closeSession: true);
    _scopes.remove(conv.id);
    if (scope != null && mode != 'plain') {
      _scopes[conv.id] = ToolScope(
        scope.host,
        scope.cwd,
        scope.modify,
        level: level,
        additional: List.unmodifiable(scope.additional),
      );
    }
    rt.autoApproveForChat = false;
    rt.permissionPreset = level == AccessLevel.full
        ? ChatPermissionPreset.fullAccess
        : level != AccessLevel.read
        ? ChatPermissionPreset.workspaceEdit
        : ChatPermissionPreset.readOnly;
    rt.chatMode = mode == 'plan'
        ? ChatCollabMode.plan
        : ChatCollabMode.standard;
    conv.modeId = mode;
    if (channel != null && model != null) {
      conv.channelId = channel.id;
      conv.modelId = model;
      conv.hostLabel = channel.name;
    }
    localError = null;
    persistNow();
    _notify();
  }

  AgentSession _localSession(ConversationRecord conv, ConversationRuntime rt) {
    if (rt.hasLiveSession &&
        (rt.session is! LocalAgentSession ||
            identical(
              (rt.session as LocalAgentSession).tools.scope,
              _scopes[conv.id],
            ))) {
      return rt.session!;
    }
    rt.autoApproveForChat = false;
    final scope = _scopes[conv.id];
    final session = LocalAgentSession(
      conv,
      catalog,
      registryFor(
        conv,
        () =>
            !_disposed &&
            identical(conversations[conv.id], conv) &&
            identical(_scopes[conv.id], scope) &&
            rt.session?.isClosed == false,
      ),
    );
    rt.bindSession(session, _sessionEventsFor(conv, rt, session));
    return session;
  }
}

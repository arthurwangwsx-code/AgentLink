part of 'chat_controller.dart';

/// Changes organization separately from the immutable execution context.
extension ChatWorkspaces on ChatController {
  void classify(String id, WorkspaceRecord? workspace) {
    final conv = conversations[id];
    if (conv == null ||
        conv.isLocal ||
        workspace != null && conv.hostKey != workspace.hostKey) {
      return;
    }
    conv.workspaceId = workspace?.id;
    persistNow();
    _notify();
  }

  void forgetWorkspace(String id) {
    for (final c in conversations.values) {
      if (c.workspaceId == id) c.workspaceId = null;
    }
    persistNow();
    _notify();
  }

  void replaceAttachment(ComposerAttachment old, ComposerAttachment next) {
    final index = pendingAttachments.indexOf(old);
    if (index < 0) return;
    pendingAttachments[index] = next;
    _notify();
  }

  String? startWorkspace(
    WorkspaceRecord? workspace,
    String draft, {
    bool forceNew = false,
  }) {
    final old = activeConversation;
    final host = connection.verifiedHost;
    final agent = old == null
        ? connection.selectedAgent
        : _agentProfileForConversation(old);
    if (host == null ||
        agent == null ||
        old != null && old.hostKey != host.hostKey ||
        workspace != null && workspace.hostKey != host.hostKey) {
      return null;
    }
    final base = old?.defaultCwd ?? agent.cwd;
    final scoped = agent.copyWith(cwd: workspace?.remotePath ?? base);
    final replace =
        !forceNew &&
        old != null &&
        old.entries.isEmpty &&
        old.remoteSessionId == null &&
        old.persistentScope.isEmpty &&
        old.sourceId == null &&
        old.folderId == null &&
        !old.isPinned &&
        runtimes.runtimeFor(old.id).queuedTurns.isEmpty &&
        !isConversationRunning(old.id) &&
        !runtimes.runtimeFor(old.id).hasLiveSession;
    unawaited(rememberWorkspace?.call(host.hostKey, agent, workspace));
    final carry = replace
        ? List.of(pendingAttachments)
        : <ComposerAttachment>[];
    final value = newConversation(
      host,
      scoped,
      currentDraft: draft,
      workspace: workspace,
      defaultCwd: base,
    );
    if (replace) {
      runtimes.remove(old.id);
      conversations.remove(old.id);
      _attachmentDrafts.remove(old.id);
      pendingAttachments.addAll(carry);
      activeConversation!.draft = draft;
      persistNow();
      _notify();
      return draft;
    }
    return value;
  }
}

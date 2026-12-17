import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../attachments/image_processor.dart';
import '../backends/agent_adapter.dart';
import '../domain/agent_capabilities.dart';
import '../domain/agent_profile.dart';
import '../domain/attachment_models.dart';
import '../domain/chat_models.dart';
import '../domain/host_profile.dart';
import '../feel/feel_service.dart';
import '../storage/archive_store.dart';
import 'command_policy_engine.dart';
import 'connection_controller.dart';
import 'interface_prefs_controller.dart';
import 'session_runtime_manager.dart';

export 'session_runtime_manager.dart' show QueuedTurn;

class ArchiveStats {
  final int conversationCount;
  final int messageCount;
  final int archiveBytes;
  final int maxBytes;
  final bool readOnlyProtected;

  const ArchiveStats({
    required this.conversationCount,
    required this.messageCount,
    required this.archiveBytes,
    required this.maxBytes,
    required this.readOnlyProtected,
  });
}

enum ConversationFilter { all, running, needsApproval, pinned }

class ChatController extends ChangeNotifier {
  static const int maxAttachmentsPerMessage = 9;

  final ConnectionController connection;
  final CommandPolicyEngine commandPolicy;
  final InterfacePrefsController? interfacePrefs;
  final FeelService? feel;
  final SessionRuntimeManager runtimes = SessionRuntimeManager();
  final Map<String, ConversationRecord> conversations = {};
  final List<ChatFolder> folders = [];

  void Function(ConversationRecord conversation, String summary)?
  onTurnCompleted;
  void Function(ConversationRecord conversation, PendingPermission request)?
  onPermissionRequested;

  final ValueNotifier<String> _idleStreamingText = ValueNotifier<String>('');
  final ValueNotifier<String> _idleStreamingThinking = ValueNotifier<String>(
    '',
  );

  final List<ComposerAttachment> pendingAttachments = [];

  String activeId = '';
  String? quotedText;
  bool uploadingAttachments = false;
  bool archiveIssue = false;

  ArchiveStore? _archive;
  Timer? _draftTimer;
  bool _disposed = false;

  ChatController({
    required this.connection,
    ArchiveStore? archiveStore,
    CommandPolicyEngine? commandPolicy,
    this.interfacePrefs,
    this.feel,
  }) : _archive = archiveStore,
       commandPolicy = commandPolicy ?? CommandPolicyEngine();

  ConversationRuntime? get _activeRuntime =>
      activeId.isEmpty ? null : runtimes.existing(activeId);

  ConversationRuntime? get _ensureActiveRuntime =>
      activeId.isEmpty ? null : runtimes.runtimeFor(activeId);

  /// Whether the currently viewed conversation is actively generating a turn.
  bool get running => isConversationRunning(activeId);

  /// Whether ANY conversation (foreground or background) is running.
  bool get anyRunning => runtimes.anyRunning;

  int get runningCount => runtimes.runningCount;

  /// Fine-grained notifiers for the active conversation's streaming reply.
  ValueNotifier<String> get streamingText =>
      _activeRuntime?.streamingText ?? _idleStreamingText;

  ValueNotifier<String> get streamingThinking =>
      _activeRuntime?.streamingThinking ?? _idleStreamingThinking;

  List<QueuedTurn> get queuedTurns =>
      _activeRuntime?.queuedTurns ?? const <QueuedTurn>[];

  bool get autoApproveForChat => _activeRuntime?.autoApproveForChat ?? false;

  ChatPermissionPreset get activePermissionPreset =>
      _activeRuntime?.permissionPreset ??
      interfacePrefs?.defaultChatPermission ??
      ChatPermissionPreset.workspaceEdit;

  ChatCollabMode get activeChatMode =>
      _activeRuntime?.chatMode ??
      interfacePrefs?.defaultChatMode ??
      ChatCollabMode.standard;

  PendingPermission? get pendingPermission => _activeRuntime?.pendingPermission;
  set pendingPermission(PendingPermission? value) {
    final rt = _ensureActiveRuntime;
    if (rt != null) rt.pendingPermission = value;
  }

  PendingQuestion? get pendingQuestion => _activeRuntime?.pendingQuestion;
  set pendingQuestion(PendingQuestion? value) {
    final rt = _ensureActiveRuntime;
    if (rt != null) rt.pendingQuestion = value;
  }

  PendingPlanReview? get pendingPlanReview => _activeRuntime?.pendingPlanReview;
  set pendingPlanReview(PendingPlanReview? value) {
    final rt = _ensureActiveRuntime;
    if (rt != null) rt.pendingPlanReview = value;
  }

  void setPermissionPreset(
    ChatPermissionPreset preset, {
    bool saveAsDefault = false,
  }) {
    final rt = _ensureActiveRuntime;
    if (rt != null) {
      rt.permissionPreset = preset;
      rt.autoApproveForChat = preset == ChatPermissionPreset.fullAccess;
    }
    if (saveAsDefault) {
      unawaited(interfacePrefs?.setDefaultChatPermission(preset));
    }
    notifyListeners();
  }

  void setChatMode(ChatCollabMode mode, {bool saveAsDefault = false}) {
    final rt = _ensureActiveRuntime;
    if (rt != null) {
      rt.chatMode = mode;
    }
    if (saveAsDefault) {
      unawaited(interfacePrefs?.setDefaultChatMode(mode));
    }
    notifyListeners();
  }

  bool isConversationRunning(String id) =>
      id.isNotEmpty && runtimes.isRunning(id);

  bool hasUnreadReply(String id) => runtimes.hasUnread(id);

  bool hasPendingApproval(String id) =>
      id.isNotEmpty && runtimes.hasPendingApproval(id);

  bool get activeTurnInterrupted =>
      activeId.isNotEmpty && runtimes.isInterrupted(activeId);

  /// Whether the active conversation currently has an online session ready
  /// (either its own live session or the shared connection's active session
  /// on the same host).
  bool get isActiveConversationOnline {
    final rt = _activeRuntime;
    if (rt != null && rt.hasLiveSession) return true;
    final conv = activeConversation;
    if (conv != null &&
        conv.hostKey != null &&
        connection.verifiedHost != null &&
        connection.verifiedHost!.hostKey != conv.hostKey) {
      return false;
    }
    return connection.isAgentOnline;
  }

  /// Resolves a human-readable host label for [conv], preferring the latest
  /// saved/connected host display label, falling back to the archived snapshot.
  String? hostLabelFor(ConversationRecord? conv) {
    if (conv == null) return connection.verifiedHost?.displayLabel;
    if (conv.hostKey != null && conv.hostKey!.isNotEmpty) {
      final live = connection.resolveHost(conv.hostKey);
      if (live != null) return live.displayLabel;
    }
    if (conv.hostLabel != null && conv.hostLabel!.isNotEmpty) {
      return conv.hostLabel;
    }
    return connection.hostDisplayLabel(conv.hostKey);
  }

  void clearInterruptedFlag() {
    if (activeId.isEmpty) return;
    final rt = runtimes.existing(activeId);
    if (rt != null && rt.interruptedByDisconnect) {
      rt.interruptedByDisconnect = false;
      notifyListeners();
    }
  }

  ConversationRecord? get activeConversation => conversations[activeId];

  List<ChatMessage> get entries => activeConversation?.entries ?? const [];

  List<ConversationRecord> get sortedConversations {
    final list = conversations.values.where((c) => !c.isArchived).toList();
    list.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return b.updatedAtMs.compareTo(a.updatedAtMs);
    });
    return list;
  }

  List<ConversationRecord> get archivedConversations {
    final list = conversations.values.where((c) => c.isArchived).toList();
    list.sort(
      (a, b) => (b.archivedAtMs ?? b.updatedAtMs).compareTo(
        a.archivedAtMs ?? a.updatedAtMs,
      ),
    );
    return list;
  }

  List<ConversationRecord> filteredConversations({
    String query = '',
    ConversationFilter filter = ConversationFilter.all,
    String? folderId,
    String? hostKey,
    bool includeArchived = false,
  }) {
    final lower = query.trim().toLowerCase();
    final list = conversations.values.where((c) {
      if (!includeArchived && c.isArchived) return false;
      if (hostKey != null && hostKey.isNotEmpty && c.hostKey != hostKey) {
        return false;
      }
      if (folderId != null && folderId.isNotEmpty && c.folderId != folderId) {
        return false;
      }
      switch (filter) {
        case ConversationFilter.all:
          break;
        case ConversationFilter.running:
          if (!isConversationRunning(c.id)) return false;
        case ConversationFilter.needsApproval:
          if (!hasPendingApproval(c.id)) return false;
        case ConversationFilter.pinned:
          if (!c.isPinned) return false;
      }
      if (lower.isEmpty) return true;
      if ('${c.title} ${c.agentTitle ?? ''} ${c.hostLabel ?? ''} ${c.hostKey ?? ''} ${c.cwd ?? ''}'
          .toLowerCase()
          .contains(lower)) {
        return true;
      }
      return c.entries.any((m) => m.body.toLowerCase().contains(lower));
    }).toList();
    list.sort((a, b) {
      if (a.isArchived != b.isArchived) return a.isArchived ? 1 : -1;
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return b.updatedAtMs.compareTo(a.updatedAtMs);
    });
    return list;
  }

  Future<void> loadFolders() async {
    try {
      final raw = await connection.prefs.loadFolders();
      folders
        ..clear()
        ..addAll(raw.map(ChatFolder.fromJson).where((f) => f.id.isNotEmpty));
      _notify();
    } catch (_) {}
  }

  Future<ChatFolder> createFolder(String name) async {
    final trimmed = name.trim();
    final folder = ChatFolder(
      id: 'fld_${DateTime.now().microsecondsSinceEpoch}',
      name: trimmed.isEmpty ? 'Folder' : trimmed,
    );
    folders.add(folder);
    _notify();
    await _persistFolders();
    return folder;
  }

  Future<void> deleteFolder(String folderId) async {
    folders.removeWhere((f) => f.id == folderId);
    for (final c in conversations.values) {
      if (c.folderId == folderId) c.folderId = null;
    }
    persistNow();
    _notify();
    await _persistFolders();
  }

  Future<void> _persistFolders() async {
    try {
      await connection.prefs.saveFolders(
        folders.map((f) => f.toJson()).toList(),
      );
    } catch (_) {}
  }

  void moveConversationToFolder(String conversationId, String? folderId) {
    final conv = conversations[conversationId];
    if (conv == null) return;
    conv.folderId = folderId;
    persistNow();
    notifyListeners();
  }

  void togglePinConversation(String id) {
    final conv = conversations[id];
    if (conv == null) return;
    conv.isPinned = !conv.isPinned;
    persistNow();
    notifyListeners();
  }

  void renameConversation(String id, String nextTitle) {
    final conv = conversations[id];
    final trimmed = nextTitle.trim();
    if (conv == null || trimmed.isEmpty) return;
    conv.title = trimmed;
    persistNow();
    notifyListeners();
  }

  void archiveConversation(String id) {
    final conv = conversations[id];
    if (conv == null || conv.isArchived) return;
    if (isConversationRunning(id)) {
      unawaited(stopConversation(id));
    }
    conv.isArchived = true;
    conv.archivedAtMs = DateTime.now().millisecondsSinceEpoch;
    if (activeId == id) {
      activeId = '';
      _resetComposerDraftUi();
      connection.clearSelectedAgent(closeSession: !anyRunning);
    }
    persistNow();
    notifyListeners();
  }

  void unarchiveConversation(String id, {bool open = false}) {
    final conv = conversations[id];
    if (conv == null) return;
    conv.isArchived = false;
    conv.archivedAtMs = null;
    if (open) {
      activeId = id;
      _resetComposerDraftUi();
      _syncConnectionViewFor(id);
    }
    persistNow();
    notifyListeners();
  }

  void batchArchive(Iterable<String> ids) {
    for (final id in ids.toList()) {
      archiveConversation(id);
    }
  }

  void batchDelete(Iterable<String> ids) {
    for (final id in ids.toList()) {
      deleteConversation(id);
    }
  }

  void switchMessageVersion(int messageIndex, int targetVersion) {
    final conv = activeConversation;
    if (conv == null ||
        messageIndex < 0 ||
        messageIndex >= conv.entries.length) {
      return;
    }
    conv.entries[messageIndex].applyVersion(targetVersion);
    persistNow();
    notifyListeners();
  }

  String? forkConversationFrom(int messageIndex) {
    final conv = activeConversation;
    if (conv == null ||
        messageIndex < 0 ||
        messageIndex >= conv.entries.length) {
      return null;
    }
    final newId = DateTime.now().microsecondsSinceEpoch.toString();
    final forkedEntries = conv.entries
        .sublist(0, messageIndex + 1)
        .map((m) => m.clone())
        .toList();
    final forked = ConversationRecord(
      id: newId,
      title: '${conv.title} (fork)',
      route: conv.route,
      hostKey: conv.hostKey,
      hostLabel: hostLabelFor(conv),
      workspaceId: conv.workspaceId,
      folderId: conv.folderId,
      agentTitle: conv.agentTitle,
      protocol: conv.protocol,
      executable: conv.executable,
      cwd: conv.cwd,
      args: List.of(conv.args),
      modelId: conv.modelId,
      effortId: conv.effortId,
      modeId: conv.modeId,
      entries: forkedEntries,
    );
    conversations[newId] = forked;
    activeId = newId;
    _resetComposerDraftUi();
    persistNow();
    notifyListeners();
    return newId;
  }

  Future<void> regenerateReply(
    int assistantIndex, {
    VoidCallback? onStreamTick,
  }) async {
    final conv = activeConversation;
    if (conv == null) return;
    final rt = runtimes.runtimeFor(conv.id);
    final session = _resolveSessionFor(conv, rt);
    if (session == null ||
        session.isClosed ||
        rt.running ||
        assistantIndex <= 0 ||
        assistantIndex >= conv.entries.length) {
      return;
    }
    final target = conv.entries[assistantIndex];
    final promptMsg = conv.entries[assistantIndex - 1];
    if (target.isUser || !promptMsg.isUser) return;

    target.ensureVersionsInitialized();
    final sw = Stopwatch()..start();
    target.body = '';
    target.thinking = '';
    target.toolCalls.clear();
    target.diffs.clear();
    target.failed = false;
    target.elapsedMs = null;

    rt.activeAnswer = target;
    rt.activeStreamTick = onStreamTick;
    rt.running = true;
    rt.streamingText.value = '';
    rt.streamingThinking.value = '';
    rt.pendingDelta = '';
    rt.pendingThinking = '';
    rt.deltaRateBytes = 0;
    feel?.resetStreamTexture();
    notifyListeners();

    try {
      await session.sendTurn(
        AgentTurnInput(text: promptMsg.body),
        onDelta: (chunk) {
          rt.pendingDelta += chunk;
          rt.deltaRateBytes += chunk.length;
          _scheduleFlush(conv, rt);
        },
        onSessionBound: (remoteId) {
          if (conv.remoteSessionId != remoteId) {
            conv.remoteSessionId = remoteId;
            persistNow();
          }
        },
      );
    } catch (_) {
      target.failed = true;
      if (!_disposed && !anyRunning) connection.markUnconfirmedDisconnect();
    } finally {
      sw.stop();
      rt.flushTimer?.cancel();
      rt.flushTimer = null;
      _flushRuntime(conv, rt);
      target.elapsedMs = sw.elapsedMilliseconds;
      target.versions.add(target.snapshotCurrentVersion());
      target.activeVersionIndex = target.versions.length - 1;
      rt.activeAnswer = null;
      rt.activeStreamTick = null;
      rt.pendingPermission = null;
      rt.pendingQuestion = null;
      rt.running = false;
      conv.updatedAtMs = DateTime.now().millisecondsSinceEpoch;
      _notify();
      if (!_disposed) persistNow();
    }
  }

  Future<void> editAndResend(
    int userIndex,
    String editedText, {
    VoidCallback? onStreamTick,
  }) async {
    final conv = activeConversation;
    final trimmed = editedText.trim();
    if (conv == null ||
        trimmed.isEmpty ||
        userIndex < 0 ||
        userIndex >= conv.entries.length ||
        !conv.entries[userIndex].isUser) {
      return;
    }
    final rt = runtimes.runtimeFor(conv.id);
    if (rt.running) return;
    final userMsg = conv.entries[userIndex];
    userMsg.ensureVersionsInitialized();
    userMsg.body = trimmed;
    userMsg.versions.add(userMsg.snapshotCurrentVersion());
    userMsg.activeVersionIndex = userMsg.versions.length - 1;
    if (userIndex + 1 < conv.entries.length) {
      conv.entries.removeRange(userIndex + 1, conv.entries.length);
    }
    final session = _resolveSessionFor(conv, rt);
    if (session == null || session.isClosed) {
      persistNow();
      notifyListeners();
      return;
    }
    final sw = Stopwatch()..start();
    final answer = ChatMessage(
      false,
      '',
      modelId: connection.currentCapabilities.currentModelId ?? conv.modelId,
      effortId: connection.currentCapabilities.currentEffortId ?? conv.effortId,
    );
    conv.entries.add(answer);
    rt.activeAnswer = answer;
    rt.activeStreamTick = onStreamTick;
    rt.running = true;
    rt.streamingText.value = '';
    rt.streamingThinking.value = '';
    rt.pendingDelta = '';
    rt.pendingThinking = '';
    feel?.resetStreamTexture();
    notifyListeners();
    persistNow();

    try {
      await session.sendTurn(
        AgentTurnInput(text: trimmed),
        onDelta: (chunk) {
          rt.pendingDelta += chunk;
          rt.deltaRateBytes += chunk.length;
          _scheduleFlush(conv, rt);
        },
        onSessionBound: (remoteId) {
          if (conv.remoteSessionId != remoteId) {
            conv.remoteSessionId = remoteId;
            persistNow();
          }
        },
      );
    } catch (_) {
      answer.failed = true;
      if (!_disposed && !anyRunning) connection.markUnconfirmedDisconnect();
    } finally {
      sw.stop();
      rt.flushTimer?.cancel();
      rt.flushTimer = null;
      _flushRuntime(conv, rt);
      answer.elapsedMs = sw.elapsedMilliseconds;
      rt.activeAnswer = null;
      rt.activeStreamTick = null;
      rt.running = false;
      conv.updatedAtMs = DateTime.now().millisecondsSinceEpoch;
      _notify();
      if (!_disposed) persistNow();
    }
  }

  Future<void> loadArchive({bool skipForQa = false}) async {
    if (skipForQa) return;
    try {
      final store = _archive ?? await _defaultArchiveStore();
      _archive = store;
      final raw = await store.read();
      if (raw == null) return;
      final chats = raw['chats'] as Map<String, dynamic>;
      for (final entry in chats.entries) {
        final record = ConversationRecord.fromJson(
          entry.key,
          entry.value as Map<String, dynamic>,
        );
        conversations.putIfAbsent(entry.key, () => record);
      }
      final selected = raw['selected'];
      if (activeId.isEmpty &&
          selected is String &&
          conversations.containsKey(selected)) {
        activeId = selected;
      }
      _notify();
    } catch (_) {
      _archive?.preserveExisting();
      archiveIssue = true;
      _notify();
    }
  }

  Future<ArchiveStore> _defaultArchiveStore() async {
    final folder = await getApplicationSupportDirectory();
    return ArchiveStore(File('${folder.path}/agent-chat/history.json'));
  }

  String routeKey(HostProfile host, AgentProfile agent) => jsonEncode([
    host.hostKey,
    host.fingerprint,
    agent.protocol.wireName,
    agent.executable,
    agent.cwd,
    agent.args,
  ]);

  String openForAgent(
    HostProfile host,
    AgentProfile agent, {
    String? currentDraft,
  }) {
    if (currentDraft != null && activeConversation != null) {
      activeConversation!.draft = currentDraft;
    }
    _resetComposerDraftUi();
    final route = routeKey(host, agent);
    final matching = conversations.values
        .where((c) => c.route == route)
        .fold<ConversationRecord?>(
          null,
          (best, item) => best == null || item.updatedAtMs >= best.updatedAtMs
              ? item
              : best,
        );
    if (matching != null) {
      activeId = matching.id;
    } else {
      activeId = _createConversation(host, agent, route);
    }
    runtimes.markRead(activeId);
    _initRuntimeDefaults(activeId);
    _syncConnectionViewFor(activeId, fallbackAgent: agent);
    persistNow();
    notifyListeners();
    return activeConversation!.draft;
  }

  String newConversation(
    HostProfile host,
    AgentProfile agent, {
    String? currentDraft,
  }) {
    if (currentDraft != null && activeConversation != null) {
      activeConversation!.draft = currentDraft;
    }
    _resetComposerDraftUi();
    final route = routeKey(host, agent);
    activeId = _createConversation(host, agent, route);
    _initRuntimeDefaults(activeId);
    // Keep any background running conversations alive; only switch foreground agent view.
    if (anyRunning) {
      connection.focusSessionView(agent: agent, session: null);
    } else {
      connection.selectAgent(agent);
    }
    persistNow();
    notifyListeners();
    return '';
  }

  String selectConversation(
    String id, {
    String? currentDraft,
    bool autoConnectIfOffline = false,
  }) {
    if (!conversations.containsKey(id)) return '';
    if (currentDraft != null && activeConversation != null) {
      activeConversation!.draft = currentDraft;
    }
    _resetComposerDraftUi();
    activeId = id;
    runtimes.markRead(id);
    _syncConnectionViewFor(id, autoConnectIfOffline: autoConnectIfOffline);
    persistNow();
    notifyListeners();
    return activeConversation!.draft;
  }

  void _initRuntimeDefaults(String conversationId) {
    final rt = runtimes.runtimeFor(conversationId);
    if (interfacePrefs != null) {
      rt.permissionPreset = interfacePrefs!.defaultChatPermission;
      rt.autoApproveForChat =
          rt.permissionPreset == ChatPermissionPreset.fullAccess;
      rt.chatMode = interfacePrefs!.defaultChatMode;
    }
  }

  void _syncConnectionViewFor(
    String id, {
    AgentProfile? fallbackAgent,
    bool autoConnectIfOffline = false,
  }) {
    final conv = conversations[id];
    final rt = runtimes.existing(id);
    final agent = _agentProfileForConversation(conv) ?? fallbackAgent;
    final convHost = conv?.hostKey != null
        ? connection.resolveHost(conv!.hostKey)
        : connection.verifiedHost;

    if (rt != null && rt.hasLiveSession) {
      if (convHost != null &&
          connection.verifiedHost?.hostKey != convHost.hostKey) {
        connection.focusHost(convHost, agent: agent, session: rt.session);
      } else {
        connection.focusSessionView(agent: agent, session: rt.session);
      }
      return;
    }

    if (convHost != null && connection.isHostConnected(convHost.hostKey)) {
      if (connection.verifiedHost?.hostKey != convHost.hostKey) {
        connection.focusHost(convHost, agent: agent, session: null);
      } else if (anyRunning) {
        connection.focusSessionView(agent: agent, session: null);
      } else if (agent != null) {
        connection.selectAgent(agent);
      }
      if (autoConnectIfOffline && agent != null && !(rt?.running ?? false)) {
        unawaited(connectConversation(id));
      }
      return;
    }

    if (anyRunning) {
      // Never tear down a background conversation's live session!
      connection.focusSessionView(agent: agent, session: null);
      return;
    }

    if (autoConnectIfOffline &&
        convHost != null &&
        convHost.fingerprint.isNotEmpty &&
        connection.autoReconnectLastHost &&
        connection.hasAnyCredentialFor(convHost.hostKey)) {
      if (agent != null) {
        connection.focusSessionView(agent: agent, session: null);
      }
      unawaited(
        connection.autoReconnectHost(convHost.hostKey, resumeAgent: true),
      );
      return;
    }

    if (fallbackAgent != null) {
      connection.selectAgent(fallbackAgent);
    } else {
      connection.clearSelectedAgent(closeSession: false);
    }
  }

  AgentProfile? _agentProfileForConversation(ConversationRecord? conv) {
    if (conv == null || conv.executable == null || conv.cwd == null) {
      return null;
    }
    return AgentProfile(
      conv.agentTitle ?? 'Agent',
      conv.executable!,
      conv.cwd!,
      conv.args,
      conv.protocol,
    );
  }

  void deleteConversation(String id) {
    if (isConversationRunning(id)) {
      unawaited(stopConversation(id));
    }
    runtimes.remove(id);
    conversations.remove(id);
    if (activeId == id) {
      activeId = '';
      _resetComposerDraftUi();
      connection.clearSelectedAgent(closeSession: !anyRunning);
    }
    persistNow();
    notifyListeners();
  }

  void _resetComposerDraftUi() {
    pendingAttachments.clear();
    quotedText = null;
  }

  bool addAttachment(ComposerAttachment attachment) {
    if (pendingAttachments.length >= maxAttachmentsPerMessage) return false;
    pendingAttachments.add(attachment);
    notifyListeners();
    return true;
  }

  void removeAttachment(String id) {
    pendingAttachments.removeWhere((a) => a.id == id);
    notifyListeners();
  }

  void clearAttachments() {
    if (pendingAttachments.isEmpty) return;
    pendingAttachments.clear();
    notifyListeners();
  }

  void setQuote(String? text) {
    final trimmed = text?.trim();
    quotedText = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    notifyListeners();
  }

  void enqueueMessage(String text) {
    final trimmed = text.trim();
    final rt = _ensureActiveRuntime;
    if (rt == null || (trimmed.isEmpty && pendingAttachments.isEmpty)) return;
    rt.queuedTurns.add(
      QueuedTurn(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        text: trimmed,
        attachments: List.of(pendingAttachments),
      ),
    );
    pendingAttachments.clear();
    notifyListeners();
  }

  void removeQueuedTurn(String id) {
    final rt = _activeRuntime;
    if (rt == null) return;
    rt.queuedTurns.removeWhere((q) => q.id == id);
    notifyListeners();
  }

  void disableAutoApproveForChat() {
    final rt = _activeRuntime;
    if (rt == null || !rt.autoApproveForChat) return;
    rt.autoApproveForChat = false;
    if (rt.permissionPreset == ChatPermissionPreset.fullAccess) {
      rt.permissionPreset = ChatPermissionPreset.workspaceEdit;
    }
    notifyListeners();
  }

  Future<void> respondPermission(PermissionDecision decision) async {
    final rt = _activeRuntime;
    final req = rt?.pendingPermission;
    if (rt == null || req == null) return;
    rt.pendingPermission = null;
    if (decision == PermissionDecision.allowForChat) {
      rt.autoApproveForChat = true;
      rt.permissionPreset = ChatPermissionPreset.fullAccess;
    }
    unawaited(
      commandPolicy.recordAudit(
        command: req.commandOrPath.isNotEmpty ? req.commandOrPath : req.title,
        decision: decision == PermissionDecision.deny
            ? CommandRuleAction.deny
            : CommandRuleAction.allow,
        source: 'user',
      ),
    );
    feel?.moment(
      decision == PermissionDecision.deny ? HapticKind.off : HapticKind.on,
    );
    notifyListeners();
    final session = rt.session ?? connection.activeSession;
    await session?.respondPermission(req.requestId, decision);
  }

  Future<void> answerQuestion(List<String> answers) async {
    final rt = _activeRuntime;
    final q = rt?.pendingQuestion;
    if (rt == null || q == null) return;
    rt.pendingQuestion = null;
    final list = entries;
    if (list.isNotEmpty && !list.last.isUser) {
      list.last.answeredQuestions.add(
        AnsweredQuestionRecord(prompt: q.prompt, answers: List.of(answers)),
      );
    }
    persistNow();
    notifyListeners();
    final session = rt.session ?? connection.activeSession;
    await session?.answerQuestion(q.requestId, answers);
  }

  /// Hands off the current conversation to [targetAgent] in the same workspace
  /// directory, returning the pre-filled handoff brief draft.
  String handoffToAgent(
    HostProfile host,
    AgentProfile targetAgent,
    String handoffPrompt,
  ) {
    final currentCwd = activeConversation?.cwd ?? targetAgent.cwd;
    final scopedTarget = AgentProfile(
      targetAgent.title,
      targetAgent.executable,
      currentCwd,
      targetAgent.args,
      targetAgent.protocol,
    );
    newConversation(host, scopedTarget);
    if (activeConversation != null) {
      activeConversation!.draft = handoffPrompt;
      persistNow();
    }
    notifyListeners();
    return handoffPrompt;
  }

  void dismissPlanReview() {
    final rt = _activeRuntime;
    if (rt == null || rt.pendingPlanReview == null) return;
    rt.pendingPlanReview = null;
    notifyListeners();
  }

  Future<ArchiveStats> readStorageStats() async {
    final msgCount = conversations.values.fold<int>(
      0,
      (sum, c) => sum + c.entries.length,
    );
    var bytes = 0;
    final store = _archive;
    if (store != null) {
      try {
        if (await store.file.exists()) {
          bytes = await store.file.length();
        }
      } catch (_) {}
    }
    return ArchiveStats(
      conversationCount: conversations.length,
      messageCount: msgCount,
      archiveBytes: bytes,
      maxBytes: ArchiveStore.maximumBytes,
      readOnlyProtected: store?.readOnly ?? false,
    );
  }

  Future<bool> clearAllConversations() async {
    if (anyRunning) return false;
    final store = _archive;
    if (store != null && store.readOnly) return false;
    runtimes.disposeAll();
    conversations.clear();
    activeId = '';
    _idleStreamingText.value = '';
    _idleStreamingThinking.value = '';
    _resetComposerDraftUi();
    connection.clearSelectedAgent();
    notifyListeners();
    if (store != null) {
      try {
        await store.write(<String, dynamic>{
          'version': ArchiveStore.currentVersion,
          'selected': '',
          'chats': <String, dynamic>{},
        });
      } catch (_) {
        archiveIssue = true;
        notifyListeners();
        return false;
      }
    }
    return true;
  }

  void scheduleDraftSave(String draft) {
    final current = activeConversation;
    if (current == null || current.draft == draft) return;
    current.draft = draft;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 550), persistNow);
  }

  void persistNow({String? overrideDraft}) {
    final store = _archive;
    if (overrideDraft != null && activeConversation != null) {
      activeConversation!.draft = overrideDraft;
    }
    if (store == null || store.readOnly) return;
    final snapshot = <String, dynamic>{
      'version': ArchiveStore.currentVersion,
      'selected': activeId,
      'chats': conversations.map((id, c) => MapEntry(id, c.toJson())),
    };
    unawaited(
      store
          .write(snapshot)
          .then<void>(
            (_) {},
            onError: (Object _) {
              archiveIssue = true;
              _notify();
            },
          ),
    );
  }

  Future<bool> connectActiveAgent() async {
    final conv = activeConversation;
    if (conv != null) {
      return connectConversation(conv.id);
    }
    return connection.connectAgent(closePreviousSession: !anyRunning);
  }

  /// Connects (or resumes) the Agent session for [conversationId] on its bound
  /// host without tearing down other running conversations.
  Future<bool> connectConversation(String conversationId) async {
    final conv = conversations[conversationId];
    if (conv == null) return false;
    final overrides = BackendDefaults(
      modelId: conv.modelId,
      effortId: conv.effortId,
      modeId: conv.modeId,
    );
    final convHost = connection.resolveHost(conv.hostKey);
    if (convHost == null) return false;
    if (!connection.isHostConnected(convHost.hostKey)) {
      final hostOk = await connection.ensureHostConnected(
        convHost.hostKey,
        focus: conversationId == activeId,
      );
      if (!hostOk) return false;
    }

    final agent =
        _agentProfileForConversation(conv) ??
        ((conv.hostKey?.isNotEmpty ?? false) ? null : connection.selectedAgent);
    if (agent == null) return false;

    if (anyRunning ||
        (connection.verifiedHost != null &&
            connection.verifiedHost!.hostKey != convHost.hostKey)) {
      final session = await connection.openIndependentSession(
        hostOverride: convHost,
        agentOverride: agent,
        resumeSessionId: conv.remoteSessionId,
        conversationOverrides: overrides,
        updateForeground: conversationId == activeId,
      );
      if (session == null) return false;
      final rt = runtimes.runtimeFor(conv.id);
      rt.bindSession(
        session,
        (ev) => _handleSessionEventFor(conv, rt, session, ev),
      );
      notifyListeners();
      return true;
    }

    if (connection.selectedAgent?.executable != agent.executable ||
        connection.selectedAgent?.cwd != agent.cwd ||
        connection.selectedAgent?.protocol != agent.protocol) {
      connection.focusHost(convHost, agent: agent, session: null);
    }
    final ok = await connection.connectAgent(
      resumeSessionId: conv.remoteSessionId,
      conversationOverrides: overrides,
      closePreviousSession: !anyRunning,
    );
    if (ok && connection.activeSession != null) {
      final rt = runtimes.runtimeFor(conv.id);
      final s = connection.activeSession!;
      rt.bindSession(s, (ev) => _handleSessionEventFor(conv, rt, s, ev));
      notifyListeners();
    }
    return ok;
  }

  /// Automatically resumes the active conversation's Agent session once
  /// [hostKey] has finished SSH reconnection (cold start, resume, or drop).
  Future<bool> reconnectActiveConversationForHost(String hostKey) async {
    final host = connection.resolveHost(hostKey);
    if (host == null) return false;
    final conv = activeConversation;

    if (conv != null && conv.hostKey == hostKey) {
      final rt = runtimes.existing(conv.id);
      if (rt != null && rt.hasLiveSession) return true;
      if (conv.executable == null) return false;
      final matched = connection.resolveBestAutoConnectAgent(
        preferredProtocolWire: conv.protocol.wireName,
        preferredExecutable: conv.executable,
        preferredCwd: conv.cwd,
        preferredArgs: conv.args,
      );
      if (matched == null) return true;
      connection.focusHost(host, agent: matched, session: null);
      return connectConversation(conv.id);
    }

    if (conv == null && connection.verifiedHost?.hostKey == hostKey) {
      final agent = connection.resolveBestAutoConnectAgent();
      if (agent == null) return true;
      openForAgent(host, agent);
      return connectActiveAgent();
    }
    return true;
  }

  AgentSession? _resolveSessionFor(
    ConversationRecord conv,
    ConversationRuntime rt,
  ) {
    if (rt.hasLiveSession) return rt.session;
    if (conv.hostKey?.isNotEmpty ?? false) return null;
    final shared = connection.activeSession;
    if (shared != null && !shared.isClosed) {
      // Only claim the shared session if no other running runtime already owns it.
      final claimedByOther = runtimes.all.any(
        (other) =>
            other.conversationId != conv.id && identical(other.session, shared),
      );
      if (!claimedByOther) {
        rt.bindSession(
          shared,
          (ev) => _handleSessionEventFor(conv, rt, shared, ev),
        );
        return shared;
      }
    }
    return null;
  }

  void _handleSessionEventFor(
    ConversationRecord conv,
    ConversationRuntime rt,
    AgentSession session,
    AgentStreamEvent event,
  ) {
    if (_disposed) return;
    switch (event) {
      case CapabilitiesChangedEvent(:final capabilities):
        if (conv.id == activeId) {
          connection.onCapabilitiesUpdated(capabilities);
        }
        conv.modelId = capabilities.currentModelId ?? conv.modelId;
        conv.effortId = capabilities.currentEffortId ?? conv.effortId;
        conv.modeId = capabilities.currentModeId ?? conv.modeId;
      case ThinkingDeltaEvent(:final text):
        rt.pendingThinking += text;
        _scheduleFlush(conv, rt);
      case ToolCallUpdateEvent(:final toolCall):
        final list = conv.entries;
        if (list.isNotEmpty && !list.last.isUser) {
          final calls = list.last.toolCalls;
          final idx = calls.indexWhere((c) => c.id == toolCall.id);
          final prevStatus = idx >= 0 ? calls[idx].status : null;
          if (idx >= 0) {
            calls[idx] = toolCall;
          } else {
            calls.add(toolCall);
          }
          if (conv.id == activeId && prevStatus != toolCall.status) {
            switch (toolCall.status) {
              case ToolCallStatus.running:
                feel?.moment(HapticKind.toolStart);
              case ToolCallStatus.completed:
                feel?.moment(HapticKind.toolDone);
              case ToolCallStatus.failed:
                feel?.moment(HapticKind.toolFail);
              case ToolCallStatus.cancelled:
                break;
            }
          }
          _notify();
        }
      case PermissionRequestEvent(:final request):
        final cmd = request.commandOrPath.isNotEmpty
            ? request.commandOrPath
            : request.title;
        final isReadOnlyChat =
            rt.permissionPreset == ChatPermissionPreset.readOnly;
        final eval = commandPolicy.evaluate(
          cmd,
          strictDeny:
              connection.permissionPolicy.isStrictDeny || isReadOnlyChat,
          chatAutoApprove:
              rt.autoApproveForChat ||
              rt.permissionPreset == ChatPermissionPreset.fullAccess,
        );
        if (eval.action == CommandRuleAction.deny) {
          unawaited(
            commandPolicy.recordAudit(
              command: cmd,
              decision: CommandRuleAction.deny,
              source: eval.source,
            ),
          );
          unawaited(
            session.respondPermission(
              request.requestId,
              PermissionDecision.deny,
            ),
          );
        } else if (eval.action == CommandRuleAction.allow) {
          unawaited(
            commandPolicy.recordAudit(
              command: cmd,
              decision: CommandRuleAction.allow,
              source: eval.source,
            ),
          );
          unawaited(
            session.respondPermission(
              request.requestId,
              PermissionDecision.allowOnce,
            ),
          );
        } else {
          rt.pendingPermission = request;
          feel?.moment(HapticKind.approval, SoundCue.approval);
          onPermissionRequested?.call(conv, request);
          _notify();
        }
      case QuestionPromptEvent(:final question):
        rt.pendingQuestion = question;
        feel?.moment(HapticKind.question, SoundCue.question);
        _notify();
      case PlanReviewEvent(:final plan):
        rt.pendingPlanReview = plan;
        _notify();
      case TurnDiffSummaryEvent(:final diffs):
        final list = conv.entries;
        if (list.isNotEmpty && !list.last.isUser) {
          list.last.diffs
            ..clear()
            ..addAll(diffs);
          _notify();
        }
      case SessionBoundEvent(:final remoteSessionId):
        if (conv.remoteSessionId != remoteSessionId) {
          conv.remoteSessionId = remoteSessionId;
          persistNow();
        }
      case UsageUpdateEvent(:final usage):
        conv.latestUsage = usage;
        _notify();
      case TextDeltaEvent():
      case CompletedEvent():
      case FailedEvent():
        break;
    }
  }

  void _scheduleFlush(ConversationRecord conv, ConversationRuntime rt) {
    final delayMs = rt.deltaRateBytes > 4096 ? 75 : 35;
    rt.flushTimer ??= Timer(Duration(milliseconds: delayMs), () {
      rt.flushTimer = null;
      rt.deltaRateBytes = 0;
      _flushRuntime(conv, rt);
    });
  }

  void _flushRuntime(ConversationRecord conv, ConversationRuntime rt) {
    final answer = rt.activeAnswer;
    if (answer == null || _disposed) return;
    var changed = false;
    if (rt.pendingDelta.isNotEmpty) {
      answer.body += rt.pendingDelta;
      rt.pendingDelta = '';
      rt.streamingText.value = answer.body;
      if (conv.id == activeId) {
        feel?.onStreamingText(answer.body);
      }
      changed = true;
    }
    if (rt.pendingThinking.isNotEmpty) {
      answer.thinking += rt.pendingThinking;
      rt.pendingThinking = '';
      rt.streamingThinking.value = answer.thinking;
      changed = true;
    }
    if (changed && conv.id == activeId) {
      rt.activeStreamTick?.call();
    }
  }

  Future<void> interruptAndSend(
    String rawText, {
    VoidCallback? onStreamTick,
  }) async {
    if (running) {
      await stopGeneration();
    }
    await sendMessage(rawText, onStreamTick: onStreamTick);
  }

  Future<void> sendMessage(
    String rawText, {
    List<ComposerAttachment>? overrideAttachments,
    VoidCallback? onStreamTick,
    String? targetConversationId,
  }) async {
    final convId = targetConversationId ?? activeId;
    final conversation = conversations[convId];
    if (conversation == null) return;
    final convHost = connection.resolveHost(conversation.hostKey);
    if (convHost == null) return;
    final rt = runtimes.runtimeFor(conversation.id);

    final attachments = overrideAttachments ?? List.of(pendingAttachments);
    var written = rawText.trim();
    if (quotedText != null &&
        quotedText!.isNotEmpty &&
        targetConversationId == null) {
      written = '> ${quotedText!.replaceAll('\n', '\n> ')}\n\n$written';
      quotedText = null;
    }
    if ((written.isEmpty && attachments.isEmpty) || rt.running) {
      return;
    }

    // Resolve or lazily open an independent session for this conversation on
    // its bound host so multiple conversations & hosts can run concurrently.
    var session = _resolveSessionFor(conversation, rt);
    if (session == null) {
      if (!connection.isHostConnected(convHost.hostKey)) {
        await connection.ensureHostConnected(
          convHost.hostKey,
          focus: conversation.id == activeId,
        );
      }
      if (connection.isHostConnected(convHost.hostKey) ||
          connection.verifiedHost?.hostKey == convHost.hostKey) {
        final agent =
            _agentProfileForConversation(conversation) ??
            ((conversation.hostKey?.isNotEmpty ?? false)
                ? null
                : connection.selectedAgent);
        if (agent != null) {
          session = await connection.openIndependentSession(
            hostOverride: convHost,
            agentOverride: agent,
            resumeSessionId: conversation.remoteSessionId,
            conversationOverrides: BackendDefaults(
              modelId: conversation.modelId,
              effortId: conversation.effortId,
              modeId: conversation.modeId,
            ),
            updateForeground: conversation.id == activeId,
          );
          if (session != null) {
            rt.bindSession(
              session,
              (ev) => _handleSessionEventFor(conversation, rt, session!, ev),
            );
          }
        }
      }
    }
    if (session == null || session.isClosed) {
      return;
    }

    if (overrideAttachments == null) {
      pendingAttachments.clear();
    }

    final inlineImages = <PreparedImage>[];
    final stagedFiles = <StagedRemoteFile>[];
    final attachmentRefs = <MessageAttachmentRef>[];
    final maxParallel = (interfacePrefs?.maxConcurrentUploads ?? 2).clamp(1, 5);

    if (attachments.isNotEmpty) {
      uploadingAttachments = true;
      notifyListeners();
      try {
        final imageInputs =
            <({String name, Uint8List bytes, String? localPath})>[];
        final fileInputs = <ComposerAttachment>[];
        for (final item in attachments) {
          final bytes =
              item.bytes ??
              (item.localPath != null
                  ? await File(item.localPath!).readAsBytes()
                  : null);
          if (bytes == null) continue;
          if (item.isImage) {
            imageInputs.add((
              name: item.name,
              bytes: bytes,
              localPath: item.localPath,
            ));
          } else {
            fileInputs.add(
              ComposerAttachment(
                id: item.id,
                kind: item.kind,
                name: item.name,
                mimeType: item.mimeType,
                sizeBytes: bytes.length,
                localPath: item.localPath,
                bytes: bytes,
              ),
            );
          }
        }

        final imgCaps = session.capabilities.images;
        if (imageInputs.isNotEmpty) {
          final limits = imgCaps.supported
              ? imgCaps
              : const ImageCapabilities(
                  supported: true,
                  maxImageBytes: 5 * 1024 * 1024,
                  maxMessageImageBytes: 20 * 1024 * 1024,
                  maxImagesPerMessage: 9,
                  maxDimension: 2048,
                );
          final processed = await ImageProcessor.prepareImages(
            imageInputs,
            limits,
          );
          if (imgCaps.supported) {
            inlineImages.addAll(processed);
            for (final img in processed) {
              attachmentRefs.add(
                MessageAttachmentRef(
                  kind: AttachmentKind.image,
                  name: img.name,
                  mimeType: img.mimeType,
                  sizeBytes: img.bytes.length,
                  localPath: img.localCachePath,
                ),
              );
            }
          } else {
            for (var i = 0; i < processed.length; i += maxParallel) {
              final batch = processed.skip(i).take(maxParallel).toList();
              final results = await Future.wait([
                for (final img in batch)
                  connection.stageFile(
                    fileName: img.name,
                    bytes: img.bytes,
                    isImage: true,
                    localCachePath: img.localCachePath,
                    hostOverride: convHost,
                    cwdOverride: conversation.cwd,
                  ),
              ]);
              for (var j = 0; j < results.length; j++) {
                final staged = results[j];
                final img = batch[j];
                stagedFiles.add(staged);
                attachmentRefs.add(
                  MessageAttachmentRef(
                    kind: AttachmentKind.image,
                    name: staged.name,
                    mimeType: img.mimeType,
                    sizeBytes: staged.sizeBytes,
                    localPath: img.localCachePath,
                    remotePath: staged.remotePath,
                  ),
                );
              }
            }
          }
        }

        for (var i = 0; i < fileInputs.length; i += maxParallel) {
          final batch = fileInputs.skip(i).take(maxParallel).toList();
          final results = await Future.wait([
            for (final file in batch)
              connection.stageFile(
                fileName: file.name,
                bytes: file.bytes!,
                isImage: false,
                localCachePath: file.localPath,
                hostOverride: convHost,
                cwdOverride: conversation.cwd,
              ),
          ]);
          for (var j = 0; j < results.length; j++) {
            final staged = results[j];
            final file = batch[j];
            stagedFiles.add(staged);
            attachmentRefs.add(
              MessageAttachmentRef(
                kind: AttachmentKind.file,
                name: staged.name,
                mimeType: file.mimeType,
                sizeBytes: staged.sizeBytes,
                localPath: file.localPath,
                remotePath: staged.remotePath,
              ),
            );
          }
        }
      } catch (error) {
        uploadingAttachments = false;
        connection.errorStage = 'fileUpload';
        notifyListeners();
        return;
      } finally {
        uploadingAttachments = false;
      }
    }

    final sw = Stopwatch()..start();
    final answer = ChatMessage(
      false,
      '',
      modelId:
          connection.currentCapabilities.currentModelId ?? conversation.modelId,
      effortId:
          connection.currentCapabilities.currentEffortId ??
          conversation.effortId,
    );
    rt.activeAnswer = answer;
    rt.activeStreamTick = onStreamTick;
    rt.running = true;
    rt.interruptedByDisconnect = false;
    connection.clearError();
    conversation.draft = '';
    conversation.updatedAtMs = DateTime.now().millisecondsSinceEpoch;
    conversation.modelId =
        connection.currentCapabilities.currentModelId ?? conversation.modelId;
    conversation.effortId =
        connection.currentCapabilities.currentEffortId ?? conversation.effortId;
    conversation.modeId =
        connection.currentCapabilities.currentModeId ?? conversation.modeId;
    if (conversation.entries.isEmpty) {
      final titleSource = written.isNotEmpty
          ? written
          : (attachmentRefs.isNotEmpty ? attachmentRefs.first.name : 'Chat');
      conversation.title = String.fromCharCodes(titleSource.runes.take(40));
    }
    conversation.entries.addAll([
      ChatMessage(true, written, attachments: attachmentRefs),
      answer,
    ]);
    rt.streamingText.value = '';
    rt.streamingThinking.value = '';
    rt.pendingDelta = '';
    rt.pendingThinking = '';
    rt.deltaRateBytes = 0;
    if (conversation.id == activeId) {
      feel?.resetStreamTexture();
      feel?.moment(HapticKind.send, SoundCue.send);
    }
    notifyListeners();
    persistNow();

    var failed = false;
    try {
      await session.sendTurn(
        AgentTurnInput(
          text: written,
          inlineImages: inlineImages,
          stagedFiles: stagedFiles,
        ),
        onDelta: (chunk) {
          rt.pendingDelta += chunk;
          rt.deltaRateBytes += chunk.length;
          _scheduleFlush(conversation, rt);
        },
        onSessionBound: (remoteId) {
          if (conversation.remoteSessionId != remoteId) {
            conversation.remoteSessionId = remoteId;
            persistNow();
          }
        },
      );
    } catch (_) {
      failed = true;
      answer.failed = true;
      rt.interruptedByDisconnect = true;
      feel?.moment(HapticKind.error, SoundCue.error);
      if (!_disposed && !runtimes.all.any((r) => r != rt && r.running)) {
        connection.markUnconfirmedDisconnect(hostKey: conversation.hostKey);
      }
    } finally {
      sw.stop();
      rt.flushTimer?.cancel();
      rt.flushTimer = null;
      _flushRuntime(conversation, rt);
      answer.elapsedMs = sw.elapsedMilliseconds;
      rt.activeAnswer = null;
      rt.activeStreamTick = null;
      rt.pendingPermission = null;
      rt.pendingQuestion = null;
      rt.running = false;
      if (!failed && activeId != conversation.id) {
        rt.hasUnreadReply = true;
      }
      conversation.updatedAtMs = DateTime.now().millisecondsSinceEpoch;
      _notify();
      if (!_disposed) {
        persistNow();
        if (!failed && answer.body.isNotEmpty) {
          feel?.moment(
            sw.elapsedMilliseconds >= 8000
                ? HapticKind.success
                : HapticKind.settle,
            SoundCue.done,
          );
          onTurnCompleted?.call(conversation, answer.body);
        }
      }
    }

    if (!failed &&
        !_disposed &&
        rt.queuedTurns.isNotEmpty &&
        !session.isClosed) {
      final next = rt.queuedTurns.removeAt(0);
      notifyListeners();
      unawaited(
        sendMessage(
          next.text,
          overrideAttachments: next.attachments,
          onStreamTick: onStreamTick,
          targetConversationId: conversation.id,
        ),
      );
    }
  }

  Future<void> stopGeneration() => stopConversation(activeId);

  Future<void> stopConversation(String conversationId) async {
    final rt = runtimes.existing(conversationId);
    final session =
        rt?.session ??
        (conversationId == activeId ? connection.activeSession : null);
    final confirmed = await session?.cancel() ?? false;
    feel?.moment(HapticKind.stopped, SoundCue.stopped);
    if (conversationId == activeId && !anyRunning) {
      connection.markStopped(confirmed);
    }
  }

  void handleAppPaused({String? currentDraft}) {
    persistNow(overrideDraft: currentDraft);
    for (final rt in runtimes.all) {
      rt.pendingPermission = null;
      rt.pendingQuestion = null;
    }
    connection.handleAppPaused();
  }

  String _createConversation(
    HostProfile host,
    AgentProfile agent,
    String route,
  ) {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    conversations[id] = ConversationRecord(
      id: id,
      title: agent.title,
      route: route,
      hostKey: host.hostKey,
      hostLabel: host.displayLabel,
      agentTitle: agent.title,
      protocol: agent.protocol,
      executable: agent.executable,
      cwd: agent.cwd,
      args: agent.args,
      modelId: connection.currentDefaults.modelId,
      effortId: connection.currentDefaults.effortId,
      modeId: connection.currentDefaults.modeId,
    );
    return id;
  }

  void _notify() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void notifyListeners() {
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    runtimes.disposeAll();
    _draftTimer?.cancel();
    _idleStreamingText.dispose();
    _idleStreamingThinking.dispose();
    super.dispose();
  }
}

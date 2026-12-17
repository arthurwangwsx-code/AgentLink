import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../attachments/image_processor.dart';
import '../domain/agent_capabilities.dart';
import '../domain/agent_profile.dart';
import '../domain/attachment_models.dart';
import '../domain/chat_models.dart';
import '../domain/host_profile.dart';
import '../storage/archive_store.dart';
import 'command_policy_engine.dart';
import 'connection_controller.dart';
import 'session_runtime_manager.dart';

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

class QueuedTurn {
  final String id;
  final String text;
  final List<ComposerAttachment> attachments;

  const QueuedTurn({
    required this.id,
    required this.text,
    this.attachments = const [],
  });
}

class ChatController extends ChangeNotifier {
  static const int maxAttachmentsPerMessage = 9;

  final ConnectionController connection;
  final CommandPolicyEngine commandPolicy;
  final SessionRuntimeManager runtimes = SessionRuntimeManager();
  final Map<String, ConversationRecord> conversations = {};
  final List<ChatFolder> folders = [];

  void Function(ConversationRecord conversation, String summary)? onTurnCompleted;
  void Function(ConversationRecord conversation, PendingPermission request)?
  onPermissionRequested;

  /// Fine-grained notifiers for the active streaming assistant reply so token
  /// deltas don't rebuild the full chat scaffold.
  final ValueNotifier<String> streamingText = ValueNotifier<String>('');
  final ValueNotifier<String> streamingThinking = ValueNotifier<String>('');

  final List<ComposerAttachment> pendingAttachments = [];
  final List<QueuedTurn> queuedTurns = [];

  String activeId = '';
  String? quotedText;
  bool running = false;
  bool uploadingAttachments = false;
  bool archiveIssue = false;
  bool autoApproveForChat = false;

  PendingPermission? pendingPermission;
  PendingQuestion? pendingQuestion;
  PendingPlanReview? pendingPlanReview;

  ArchiveStore? _archive;
  Timer? _draftTimer;
  Timer? _flushTimer;
  String _pendingDelta = '';
  String _pendingThinking = '';
  int _deltaRateBytes = 0;
  bool _disposed = false;
  StreamSubscription<AgentStreamEvent>? _sessionEventsSub;

  ChatController({
    required this.connection,
    ArchiveStore? archiveStore,
    CommandPolicyEngine? commandPolicy,
  }) : _archive = archiveStore,
       commandPolicy = commandPolicy ?? CommandPolicyEngine();

  bool isConversationRunning(String id) =>
      (running && id == activeId) || runtimes.isRunning(id);

  bool hasUnreadReply(String id) => runtimes.hasUnread(id);

  bool hasPendingApproval(String id) =>
      (pendingPermission != null && id == activeId) ||
      runtimes.hasPendingApproval(id);

  bool get activeTurnInterrupted =>
      activeId.isNotEmpty && runtimes.isInterrupted(activeId);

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
      (a, b) =>
          (b.archivedAtMs ?? b.updatedAtMs).compareTo(a.archivedAtMs ?? a.updatedAtMs),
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
          if (!(running && c.id == activeId)) return false;
        case ConversationFilter.needsApproval:
          if (!(pendingPermission != null && c.id == activeId)) return false;
        case ConversationFilter.pinned:
          if (!c.isPinned) return false;
      }
      if (lower.isEmpty) return true;
      if ('${c.title} ${c.agentTitle ?? ''} ${c.hostKey ?? ''} ${c.cwd ?? ''}'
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
    if (activeId == id && running) {
      unawaited(stopGeneration());
    }
    conv.isArchived = true;
    conv.archivedAtMs = DateTime.now().millisecondsSinceEpoch;
    if (activeId == id) {
      activeId = '';
      _resetTransientTurnUi();
      connection.clearSelectedAgent();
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
      _resetTransientTurnUi();
      connection.clearSelectedAgent();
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
    _resetTransientTurnUi();
    persistNow();
    notifyListeners();
    return newId;
  }

  Future<void> regenerateReply(
    int assistantIndex, {
    VoidCallback? onStreamTick,
  }) async {
    final conv = activeConversation;
    final session = connection.activeSession;
    if (conv == null ||
        session == null ||
        session.isClosed ||
        running ||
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

    _activeAnswer = target;
    _activeStreamTick = onStreamTick;
    running = true;
    streamingText.value = '';
    streamingThinking.value = '';
    _pendingDelta = '';
    _pendingThinking = '';
    _deltaRateBytes = 0;
    notifyListeners();

    try {
      await session.sendTurn(
        AgentTurnInput(text: promptMsg.body),
        onDelta: (chunk) {
          _pendingDelta += chunk;
          _deltaRateBytes += chunk.length;
          _scheduleFlush();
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
      if (!_disposed) connection.markUnconfirmedDisconnect();
    } finally {
      sw.stop();
      _flushTimer?.cancel();
      _flushTimer = null;
      _flushToActiveAnswer();
      target.elapsedMs = sw.elapsedMilliseconds;
      target.versions.add(target.snapshotCurrentVersion());
      target.activeVersionIndex = target.versions.length - 1;
      _activeAnswer = null;
      _activeStreamTick = null;
      pendingPermission = null;
      pendingQuestion = null;
      running = false;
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
        running ||
        userIndex < 0 ||
        userIndex >= conv.entries.length ||
        !conv.entries[userIndex].isUser) {
      return;
    }
    final userMsg = conv.entries[userIndex];
    userMsg.ensureVersionsInitialized();
    userMsg.body = trimmed;
    userMsg.versions.add(userMsg.snapshotCurrentVersion());
    userMsg.activeVersionIndex = userMsg.versions.length - 1;
    // Remove subsequent turns and dispatch fresh assistant reply.
    if (userIndex + 1 < conv.entries.length) {
      conv.entries.removeRange(userIndex + 1, conv.entries.length);
    }
    final session = connection.activeSession;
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
    _activeAnswer = answer;
    _activeStreamTick = onStreamTick;
    running = true;
    streamingText.value = '';
    streamingThinking.value = '';
    _pendingDelta = '';
    _pendingThinking = '';
    notifyListeners();
    persistNow();

    try {
      await session.sendTurn(
        AgentTurnInput(text: trimmed),
        onDelta: (chunk) {
          _pendingDelta += chunk;
          _deltaRateBytes += chunk.length;
          _scheduleFlush();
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
      if (!_disposed) connection.markUnconfirmedDisconnect();
    } finally {
      sw.stop();
      _flushTimer?.cancel();
      _flushTimer = null;
      _flushToActiveAnswer();
      answer.elapsedMs = sw.elapsedMilliseconds;
      _activeAnswer = null;
      _activeStreamTick = null;
      running = false;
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
    _resetTransientTurnUi();
    final route = routeKey(host, agent);
    final matching = conversations.values
        .where((c) => c.route == route)
        .fold<ConversationRecord?>(
          null,
          (best, item) =>
              best == null || item.updatedAtMs >= best.updatedAtMs ? item : best,
        );
    if (matching != null) {
      activeId = matching.id;
    } else {
      activeId = _createConversation(host, agent, route);
    }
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
    _resetTransientTurnUi();
    connection.selectAgent(agent);
    final route = routeKey(host, agent);
    activeId = _createConversation(host, agent, route);
    persistNow();
    notifyListeners();
    return '';
  }

  String selectConversation(String id, {String? currentDraft}) {
    if (!conversations.containsKey(id)) return '';
    if (currentDraft != null && activeConversation != null) {
      activeConversation!.draft = currentDraft;
    }
    _resetTransientTurnUi();
    activeId = id;
    runtimes.markRead(id);
    connection.clearSelectedAgent();
    persistNow();
    notifyListeners();
    return activeConversation!.draft;
  }

  void deleteConversation(String id) {
    conversations.remove(id);
    if (activeId == id) {
      activeId = '';
      _resetTransientTurnUi();
      connection.clearSelectedAgent();
    }
    persistNow();
    notifyListeners();
  }

  void _resetTransientTurnUi() {
    pendingAttachments.clear();
    queuedTurns.clear();
    quotedText = null;
    autoApproveForChat = false;
    pendingPermission = null;
    pendingQuestion = null;
    pendingPlanReview = null;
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
    if (trimmed.isEmpty && pendingAttachments.isEmpty) return;
    queuedTurns.add(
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
    queuedTurns.removeWhere((q) => q.id == id);
    notifyListeners();
  }

  void disableAutoApproveForChat() {
    if (!autoApproveForChat) return;
    autoApproveForChat = false;
    notifyListeners();
  }

  Future<void> respondPermission(PermissionDecision decision) async {
    final req = pendingPermission;
    if (req == null) return;
    pendingPermission = null;
    if (decision == PermissionDecision.allowForChat) {
      autoApproveForChat = true;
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
    notifyListeners();
    await connection.activeSession?.respondPermission(req.requestId, decision);
  }

  Future<void> answerQuestion(List<String> answers) async {
    final q = pendingQuestion;
    if (q == null) return;
    pendingQuestion = null;
    final list = entries;
    if (list.isNotEmpty && !list.last.isUser) {
      list.last.answeredQuestions.add(
        AnsweredQuestionRecord(prompt: q.prompt, answers: List.of(answers)),
      );
    }
    persistNow();
    notifyListeners();
    await connection.activeSession?.answerQuestion(q.requestId, answers);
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
    if (pendingPlanReview == null) return;
    pendingPlanReview = null;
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
    if (running) return false;
    final store = _archive;
    if (store != null && store.readOnly) return false;
    conversations.clear();
    activeId = '';
    streamingText.value = '';
    streamingThinking.value = '';
    _resetTransientTurnUi();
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
      store.write(snapshot).then<void>(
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
    final overrides = conv == null
        ? null
        : BackendDefaults(
            modelId: conv.modelId,
            effortId: conv.effortId,
            modeId: conv.modeId,
          );
    final ok = await connection.connectAgent(
      resumeSessionId: conv?.remoteSessionId,
      conversationOverrides: overrides,
    );
    if (ok) {
      _bindSessionEvents();
    }
    return ok;
  }

  void _bindSessionEvents() {
    unawaited(_sessionEventsSub?.cancel());
    final session = connection.activeSession;
    if (session == null) return;
    _sessionEventsSub = session.events.listen(_handleSessionEvent);
  }

  void _handleSessionEvent(AgentStreamEvent event) {
    if (_disposed) return;
    switch (event) {
      case CapabilitiesChangedEvent(:final capabilities):
        connection.onCapabilitiesUpdated(capabilities);
        final conv = activeConversation;
        if (conv != null) {
          conv.modelId = capabilities.currentModelId ?? conv.modelId;
          conv.effortId = capabilities.currentEffortId ?? conv.effortId;
          conv.modeId = capabilities.currentModeId ?? conv.modeId;
        }
      case ThinkingDeltaEvent(:final text):
        _pendingThinking += text;
        _scheduleFlush();
      case ToolCallUpdateEvent(:final toolCall):
        final list = entries;
        if (list.isNotEmpty && !list.last.isUser) {
          final calls = list.last.toolCalls;
          final idx = calls.indexWhere((c) => c.id == toolCall.id);
          if (idx >= 0) {
            calls[idx] = toolCall;
          } else {
            calls.add(toolCall);
          }
          _notify();
        }
      case PermissionRequestEvent(:final request):
        final cmd = request.commandOrPath.isNotEmpty
            ? request.commandOrPath
            : request.title;
        final eval = commandPolicy.evaluate(
          cmd,
          strictDeny: connection.permissionPolicy.isStrictDeny,
          chatAutoApprove: autoApproveForChat,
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
            connection.activeSession?.respondPermission(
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
            connection.activeSession?.respondPermission(
              request.requestId,
              PermissionDecision.allowOnce,
            ),
          );
        } else {
          pendingPermission = request;
          final conv = activeConversation;
          if (conv != null) {
            onPermissionRequested?.call(conv, request);
          }
          _notify();
        }
      case QuestionPromptEvent(:final question):
        pendingQuestion = question;
        _notify();
      case PlanReviewEvent(:final plan):
        pendingPlanReview = plan;
        _notify();
      case TurnDiffSummaryEvent(:final diffs):
        final list = entries;
        if (list.isNotEmpty && !list.last.isUser) {
          list.last.diffs
            ..clear()
            ..addAll(diffs);
          _notify();
        }
      case SessionBoundEvent(:final remoteSessionId):
        final conv = activeConversation;
        if (conv != null && conv.remoteSessionId != remoteSessionId) {
          conv.remoteSessionId = remoteSessionId;
          persistNow();
        }
      case UsageUpdateEvent(:final usage):
        final conv = activeConversation;
        if (conv != null) {
          conv.latestUsage = usage;
          _notify();
        }
      case TextDeltaEvent():
      case CompletedEvent():
      case FailedEvent():
        break;
    }
  }

  void _scheduleFlush() {
    final delayMs = _deltaRateBytes > 4096 ? 75 : 35;
    _flushTimer ??= Timer(Duration(milliseconds: delayMs), () {
      _flushTimer = null;
      _deltaRateBytes = 0;
      _flushToActiveAnswer();
    });
  }

  ChatMessage? _activeAnswer;
  VoidCallback? _activeStreamTick;

  void _flushToActiveAnswer() {
    final answer = _activeAnswer;
    if (answer == null || _disposed) return;
    var changed = false;
    if (_pendingDelta.isNotEmpty) {
      answer.body += _pendingDelta;
      _pendingDelta = '';
      streamingText.value = answer.body;
      changed = true;
    }
    if (_pendingThinking.isNotEmpty) {
      answer.thinking += _pendingThinking;
      _pendingThinking = '';
      streamingThinking.value = answer.thinking;
      changed = true;
    }
    if (changed) _activeStreamTick?.call();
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
  }) async {
    final session = connection.activeSession;
    final attachments = overrideAttachments ?? List.of(pendingAttachments);
    var written = rawText.trim();
    if (quotedText != null && quotedText!.isNotEmpty) {
      written = '> ${quotedText!.replaceAll('\n', '\n> ')}\n\n$written';
      quotedText = null;
    }
    final conversation = activeConversation;
    if (session == null ||
        session.isClosed ||
        (written.isEmpty && attachments.isEmpty) ||
        conversation == null ||
        running) {
      return;
    }

    if (overrideAttachments == null) {
      pendingAttachments.clear();
    }

    // Prepare attachments (dual-track: inline images vs SSH staged files).
    final inlineImages = <PreparedImage>[];
    final stagedFiles = <StagedRemoteFile>[];
    final attachmentRefs = <MessageAttachmentRef>[];

    if (attachments.isNotEmpty) {
      uploadingAttachments = true;
      notifyListeners();
      try {
        final imageInputs = <({String name, Uint8List bytes, String? localPath})>[];
        final fileInputs = <ComposerAttachment>[];
        for (final item in attachments) {
          final bytes = item.bytes ??
              (item.localPath != null ? await File(item.localPath!).readAsBytes() : null);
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
            for (final img in processed) {
              final staged = await connection.stageFile(
                fileName: img.name,
                bytes: img.bytes,
                isImage: true,
                localCachePath: img.localCachePath,
              );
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

        for (final file in fileInputs) {
          final staged = await connection.stageFile(
            fileName: file.name,
            bytes: file.bytes!,
            isImage: false,
            localCachePath: file.localPath,
          );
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
      } catch (error) {
        uploadingAttachments = false;
        connection.errorStage = error is Exception ? 'fileUpload' : 'fileUpload';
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
    _activeAnswer = answer;
    _activeStreamTick = onStreamTick;
    running = true;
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
    streamingText.value = '';
    streamingThinking.value = '';
    _pendingDelta = '';
    _pendingThinking = '';
    _deltaRateBytes = 0;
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
          _pendingDelta += chunk;
          _deltaRateBytes += chunk.length;
          _scheduleFlush();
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
      runtimes.runtimeFor(conversation.id).interruptedByDisconnect = true;
      if (!_disposed) connection.markUnconfirmedDisconnect();
    } finally {
      sw.stop();
      _flushTimer?.cancel();
      _flushTimer = null;
      _flushToActiveAnswer();
      answer.elapsedMs = sw.elapsedMilliseconds;
      _activeAnswer = null;
      _activeStreamTick = null;
      pendingPermission = null;
      pendingQuestion = null;
      running = false;
      final rt = runtimes.runtimeFor(conversation.id);
      rt.running = false;
      if (!failed && activeId != conversation.id) {
        rt.hasUnreadReply = true;
      }
      conversation.updatedAtMs = DateTime.now().millisecondsSinceEpoch;
      _notify();
      if (!_disposed) {
        persistNow();
        if (!failed && answer.body.isNotEmpty) {
          onTurnCompleted?.call(conversation, answer.body);
        }
      }
    }

    // Drain next queued turn automatically when the turn finished cleanly.
    if (!failed && !_disposed && queuedTurns.isNotEmpty && connection.isAgentOnline) {
      final next = queuedTurns.removeAt(0);
      notifyListeners();
      unawaited(
        sendMessage(
          next.text,
          overrideAttachments: next.attachments,
          onStreamTick: onStreamTick,
        ),
      );
    }
  }

  Future<void> stopGeneration() async {
    final session = connection.activeSession;
    final confirmed = await session?.cancel() ?? false;
    connection.markStopped(confirmed);
  }

  void handleAppPaused({String? currentDraft}) {
    persistNow(overrideDraft: currentDraft);
    pendingPermission = null;
    pendingQuestion = null;
    unawaited(_sessionEventsSub?.cancel());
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
    unawaited(_sessionEventsSub?.cancel());
    _flushTimer?.cancel();
    _draftTimer?.cancel();
    streamingText.dispose();
    streamingThinking.dispose();
    super.dispose();
  }
}

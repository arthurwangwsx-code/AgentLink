import '../runtime/phone_bridge.dart';
import '../transport/ssh/ssh_connection_pool.dart';
import '../transport/ssh/ssh_transport.dart';
import '../domain/run_protocol.dart';
import '../runtime/hub_store.dart';
import '../runtime/recall.dart';
import '../runtime/permission_broker.dart';

import '../runtime/model_provider.dart';
import '../remote/remote_environment.dart';
import '../storage/redactor.dart';

import 'package:http/http.dart' as http;

import '../domain/extension_entry.dart';
import '../runtime/local_agent_session.dart';
import '../runtime/local_catalog.dart';
import '../runtime/tool_registry.dart';
import '../transport/http_ws/gateway_transport.dart';
import 'quota_controller.dart';
import '../domain/persistent_session.dart';
import 'remote_history_projection.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../attachments/image_processor.dart';
import '../backends/agent_adapter.dart';
import '../demo/demo_sandbox.dart';
import '../domain/agent_capabilities.dart';
import '../domain/agent_profile.dart';
import '../domain/attachment_models.dart';
import '../domain/chat_models.dart';
import '../domain/host_profile.dart';
import '../domain/host_workspace_models.dart';
import '../feel/feel_service.dart';
import '../storage/archive_store.dart';
import '../storage/history_index.dart';
import '../backends/native_history.dart';
import 'command_policy_engine.dart';
import 'connection_controller.dart';
import 'interface_prefs_controller.dart';
import 'session_runtime_manager.dart';

export 'session_runtime_manager.dart' show QueuedTurn;
part 'chat_turns.dart';
part 'chat_workspaces.dart';
part 'local_chat.dart';
part 'hub_actions.dart';
part 'session_controls.dart';
part 'phone_access.dart';
part 'history_access.dart';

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

enum ConversationFilter { all, running, needsApproval, pinned, localAI, remote }

class ChatController extends ChangeNotifier {
  static const int maxAttachmentsPerMessage = 9;

  final ConnectionController connection;
  final CommandPolicyEngine commandPolicy;
  final InterfacePrefsController? interfacePrefs;
  final FeelService? feel;
  final SessionRuntimeManager runtimes = SessionRuntimeManager();
  final Map<String, ConversationRecord> conversations = {};
  final List<ChatFolder> folders = [];
  final Set<String> _demoConversationIds = {};

  void Function(ConversationRecord conversation, String summary)?
  onTurnCompleted;
  void Function(ConversationRecord conversation)? onTurnStarted;
  void Function(ConversationRecord conversation, String summary, int elapsedMs)?
  onTurnFinished;
  void Function(ConversationRecord conversation, String reason)? onTurnFailed;
  void Function(ConversationRecord conversation, ToolCallState toolCall)?
  onToolCallUpdated;
  void Function(ConversationRecord conversation, PendingPermission request)?
  onPermissionRequested;
  void Function(ConversationRecord conversation, PendingQuestion question)?
  onQuestionRequested;
  void Function(ConversationRecord conversation, PendingPlanReview plan)?
  onPlanReviewRequested;
  void Function(ConversationRecord conversation, String requestId)?
  onInteractionResolved;
  void Function(String conversationId)? onConversationActivated;

  final ValueNotifier<String> _idleStreamingText = ValueNotifier<String>('');
  final ValueNotifier<String> _idleStreamingThinking = ValueNotifier<String>(
    '',
  );

  final List<ComposerAttachment> pendingAttachments = [];

  (String, int)? searchTarget;
  final _levels = <String, AccessLevel>{};
  late final hub = HubStore(connection.secureCredentials);
  late final catalog = LocalCatalog(connection.secureCredentials);
  final _scopes = <String, ToolScope>{};
  bool get local => activeConversation?.isLocal == true;
  ToolScope? get toolScope => _scopes[activeId];
  PhoneBridge? phoneBridge;
  String? _phoneChat;
  bool _openingPhone = false;
  String activeId = '';
  String? quotedText;
  bool uploadingAttachments = false;
  String? localError;
  bool archiveIssue = false;

  ArchiveStore? _archive;
  final _historyIndex = HistoryIndex();
  Timer? _draftTimer;
  bool _disposed = false;

  final Future<bool> Function(String target, bool remote)? requestSharing;
  final _asking = <String>{};

  Future<bool> _allowSharing(ConversationRecord conv) async {
    final ask = requestSharing;
    if (ask == null ||
        (isDemoMode && DemoSandbox.isDemoHostKey(conv.hostKey))) {
      return true;
    }
    if (!_asking.add(conv.id)) return false;
    try {
      final model = conv.modelId;
      final channelId = conv.channelId;
      final scope = _scopes[conv.id];
      final host = conv.isLocal
          ? _scopes[conv.id]?.host
          : connection.resolveHost(conv.hostKey);
      final session = runtimes.existing(conv.id)?.session;
      final agent = conv.agentTitle ?? conv.executable ?? 'Agent';
      String target;
      ModelChannelProfile? bound;
      if (conv.isLocal) {
        bound = (await catalog.channels())
            .where((c) => c.id == channelId)
            .firstOrNull;
        if (bound == null) return false;
        final uri = Uri.tryParse(bound.normalizedBaseUrl);
        if (uri == null || !uri.hasAuthority || uri.userInfo.isNotEmpty) {
          return false;
        }
        target = [
          uri.origin,
          ?model,
          for (final s in [?scope, ...?scope?.additional])
            'SSH · ${s.host.endpointKey} ${s.cwd}',
        ].join(' · ');
      } else {
        if (host == null) return false;
        target = ['SSH', host.endpointKey, agent, ?model].join(' · ');
      }
      if (_disposed || !await ask(target, !conv.isLocal)) return false;
      if (_disposed ||
          !identical(conversations[conv.id], conv) ||
          !identical(scope, _scopes[conv.id]) ||
          conv.channelId != channelId ||
          conv.modelId != model ||
          !identical(runtimes.existing(conv.id)?.session, session) ||
          (conv.isLocal
                      ? _scopes[conv.id]?.host
                      : connection.resolveHost(conv.hostKey))
                  ?.poolKey !=
              host?.poolKey) {
        return false;
      }
      if (bound != null) {
        final local = _resolveSessionFor(conv, runtimes.runtimeFor(conv.id));
        if (local is! LocalAgentSession) return false;
        local.authorizedChannel = bound;
      }
      return true;
    } finally {
      _asking.remove(conv.id);
    }
  }

  ChatController({
    this.requestSharing,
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
  RemoteSessionSnapshot? persistentSnapshotFor(String id) =>
      runtimes.existing(id)?.remoteSnapshot;

  RemoteExecutionState persistentStateFor(String id) {
    final runtime = runtimes.existing(id);
    if (runtime == null ||
        !runtime.hasLiveSession ||
        runtime.remoteSnapshot?.stale == true) {
      return RemoteExecutionState.unknown;
    }
    if (runtime.pendingPermission != null) {
      return RemoteExecutionState.waitingApproval;
    }
    if (runtime.pendingQuestion != null) {
      return RemoteExecutionState.waitingInput;
    }
    if (runtime.running) {
      return runtime.remoteSnapshot?.state ==
              RemoteExecutionState.waitingApproval
          ? RemoteExecutionState.waitingApproval
          : runtime.remoteSnapshot?.state == RemoteExecutionState.waitingInput
          ? RemoteExecutionState.waitingInput
          : RemoteExecutionState.running;
    }
    return RemoteExecutionState.idle;
  }

  bool get running => isConversationRunning(activeId);

  bool get readOnlyRemote {
    final s = _activeRuntime?.session;
    return s is ControlledSession && !(s as ControlledSession).canControl;
  }

  Future<bool> takeControl() async {
    final s = _activeRuntime?.session;
    if (s is! ControlledSession) return false;
    try {
      final ok = await (s as ControlledSession).takeControl();
      _notify();
      return ok && identical(_activeRuntime?.session, s);
    } catch (_) {
      return false;
    }
  }

  bool get observingOnly {
    if (readOnlyRemote) return true;
    final rt = _activeRuntime;
    final session = rt?.session;
    return rt != null &&
        rt.running &&
        rt.activeAnswer == null &&
        session is PersistentAgentSession &&
        !(session as PersistentAgentSession).persistence.attachRunning;
  }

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

  ChatCollabMode get activeChatMode => controlsSnapshot.plan
      ? ChatCollabMode.plan
      : _activeRuntime?.chatMode ??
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
    if (local) return;
    _levels.remove(activeId);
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
    if (running || readOnlyRemote) return;
    if (mode == ChatCollabMode.plan || controlsSnapshot.plan) {
      if (!controlsSnapshot.canPlan) return;
      unawaited(planMode(mode == ChatCollabMode.plan));
    }
    final rt = _ensureActiveRuntime;
    if (rt != null) {
      rt.chatMode = mode == ChatCollabMode.plan
          ? ChatCollabMode.standard
          : mode;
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
    if (local) return true;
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
    if (conv?.isLocal == true) return conv!.hostLabel;
    if (conv == null) return connection.verifiedHost?.displayLabel;
    if (conv.hostKey != null && conv.hostKey!.isNotEmpty) {
      final live = connection.resolveHost(conv.hostKey ?? '__unbound__');
      if (live != null) return live.displayLabel;
    }
    if (conv.hostLabel != null && conv.hostLabel!.isNotEmpty) {
      return conv.hostLabel;
    }
    return (conv.hostKey?.isNotEmpty ?? false)
        ? connection.hostDisplayLabel(conv.hostKey)
        : 'Unassigned host';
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

  List<ConversationRecord> get searchableConversations =>
      conversations.values.toList()
        ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));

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
    final matched = lower.isEmpty
        ? null
        : _matches(lower, archived: includeArchived);
    final list = conversations.values.where((c) {
      if (!includeArchived && c.isArchived) return false;
      if (hostKey != null && hostKey.isNotEmpty && c.hostKey != hostKey) {
        return false;
      }
      if (folderId != null && folderId.isNotEmpty && c.folderId != folderId) {
        return false;
      }
      switch (filter) {
        case ConversationFilter.localAI:
          if (!c.isLocal) return false;
        case ConversationFilter.remote:
          if (c.isLocal) return false;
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
      if (matched != null) return matched.contains(c.id);
      if ('${c.title} ${c.modelId ?? ''} ${c.agentTitle ?? ''} ${c.hostLabel ?? ''} ${c.hostKey ?? ''} ${c.cwd ?? ''}'
          .toLowerCase()
          .contains(lower)) {
        return true;
      }
      return c.entries.any(
        (m) => Recall.messageText(m).toLowerCase().contains(lower),
      );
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
      if (!conv.isLocal) {
        connection.clearSelectedAgent(closeSession: !anyRunning);
      }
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
      channelId: conv.channelId,
      assistantId: conv.assistantId,
      sourceId: conv.id,
      hostKey: conv.hostKey,
      hostLabel: hostLabelFor(conv),
      workspaceId: conv.workspaceId,
      executionWorkspaceId: conv.executionWorkspaceId,
      defaultCwd: conv.defaultCwd,
      folderId: conv.folderId,
      agentTitle: conv.agentTitle,
      protocol: conv.protocol,
      executable: conv.executable,
      cwd: conv.cwd,
      args: List.of(conv.args),
      agentEnvVars: Map<String, String>.from(conv.agentEnvVars),
      agentConfigId: conv.agentConfigId,
      requiresAgentEnvironment: conv.requiresAgentEnvironment,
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
    if (requestSharing != null &&
        (!await _allowSharing(conv) ||
            rt.running ||
            activeConversation != conv ||
            assistantIndex >= conv.entries.length ||
            conv.entries[assistantIndex] != target)) {
      return;
    }
    if (conv.isLocal &&
        (assistantIndex != conv.entries.length - 1 ||
            promptMsg.attachments.isNotEmpty)) {
      localError = '请从最新文本消息重试 · Retry the latest text turn';
      _notify();
      return;
    }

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
      rt.pendingPermission = null;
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
    final session = _resolveSessionFor(conv, rt);
    // An edit-and-resend is not a local edit. Leave history untouched if
    // there is no session to receive the new prompt.
    if (session == null || session.isClosed) return;
    final userMsg = conv.entries[userIndex];
    if (requestSharing != null &&
        (!await _allowSharing(conv) ||
            rt.running ||
            activeConversation != conv ||
            userIndex >= conv.entries.length ||
            conv.entries[userIndex] != userMsg)) {
      return;
    }
    userMsg.ensureVersionsInitialized();
    userMsg.body = trimmed;
    userMsg.versions.add(userMsg.snapshotCurrentVersion());
    userMsg.activeVersionIndex = userMsg.versions.length - 1;
    if (userIndex + 1 < conv.entries.length) {
      conv.entries.removeRange(userIndex + 1, conv.entries.length);
    }
    final sw = Stopwatch()..start();
    final answer = ChatMessage(
      false,
      '',
      modelId: conv.isLocal
          ? conv.modelId
          : connection.currentCapabilities.currentModelId ?? conv.modelId,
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
      rt.pendingPermission = null;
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
        for (final m in record.entries) {
          if (m.delivery == 'pending') m.delivery = 'unknown';
        }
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

  String routeKey(HostProfile host, AgentProfile agent) {
    final parts = <Object?>[
      host.hostKey,
      host.fingerprint,
      agent.protocol.wireName,
      agent.executable,
      agent.cwd,
      agent.args,
    ];
    if (agent.configId.isNotEmpty) {
      parts.add(agent.configId);
    } else if (agent.envVars.isNotEmpty) {
      final sortedEnv = <String, String>{
        for (final k in (agent.envVars.keys.toList()..sort()))
          k: agent.envVars[k] ?? '',
      };
      parts.add(sha256.convert(utf8.encode(jsonEncode(sortedEnv))).toString());
    }
    return jsonEncode(parts);
  }

  String openForAgent(
    HostProfile host,
    AgentProfile agent, {
    String? currentDraft,
  }) {
    if (currentDraft != null && activeConversation != null) {
      activeConversation!.draft = currentDraft;
    }
    _parkDraft();
    final current = activeConversation;
    final binding =
        current?.hostKey == host.hostKey &&
            current?.executionWorkspaceId != null
        ? resolveWorkspace?.call(host.hostKey, current?.executionWorkspaceId)
        : rememberedWorkspace?.call(host.hostKey, agent);
    final original = agent.cwd;
    if (binding != null) agent = agent.copyWith(cwd: binding.remotePath);
    final route = routeKey(host, agent);
    final matching = conversations.values
        .where((c) => c.route == route && c.executionWorkspaceId == binding?.id)
        .fold<ConversationRecord?>(
          null,
          (best, item) => best == null || item.updatedAtMs >= best.updatedAtMs
              ? item
              : best,
        );
    if (matching != null) {
      activeId = matching.id;
    } else {
      activeId = _createConversation(
        host,
        agent,
        route,
        workspace: binding,
        defaultCwd: binding == null ? null : original,
      );
    }
    _restoreFiles();
    runtimes.markRead(activeId);
    _initRuntimeDefaults(activeId);
    _syncConnectionViewFor(activeId, fallbackAgent: agent);
    persistNow();
    onConversationActivated?.call(activeId);
    notifyListeners();
    return activeConversation!.draft;
  }

  WorkspaceRecord? Function(String?, String?)? resolveWorkspace;
  WorkspaceRecord? Function(String, AgentProfile)? rememberedWorkspace;
  Future<void> Function(String, AgentProfile, WorkspaceRecord?)?
  rememberWorkspace;
  String newConversation(
    HostProfile host,
    AgentProfile agent, {
    WorkspaceRecord? workspace,
    String? defaultCwd,
    String? currentDraft,
  }) {
    if (currentDraft != null && activeConversation != null) {
      activeConversation!.draft = currentDraft;
    }
    _parkDraft();
    final route = routeKey(host, agent);
    activeId = _createConversation(
      host,
      agent,
      route,
      workspace: workspace,
      defaultCwd: defaultCwd,
    );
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
    _parkDraft();
    activeId = id;
    _restoreFiles();
    runtimes.markRead(id);
    _syncConnectionViewFor(
      id,
      autoConnectIfOffline:
          autoConnectIfOffline ||
          activeConversation?.persistentSessions == true,
    );
    persistNow();
    onConversationActivated?.call(id);
    notifyListeners();
    return activeConversation!.draft;
  }

  void _initRuntimeDefaults(String conversationId) {
    final rt = runtimes.runtimeFor(conversationId);
    if (interfacePrefs != null) {
      rt.permissionPreset =
          interfacePrefs!.defaultChatPermission ==
              ChatPermissionPreset.fullAccess
          ? ChatPermissionPreset.workspaceEdit
          : interfacePrefs!.defaultChatPermission;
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
    if (conv?.isLocal == true) {
      if (rt == null) configureLocal(mode: conv!.modeId ?? 'standard');
      return;
    }
    final agent = _agentProfileForConversation(conv) ?? fallbackAgent;
    final convHost = connection.resolveHost(conv?.hostKey ?? '__unbound__');

    if (rt != null && rt.hasLiveSession) {
      if (convHost != null &&
          connection.verifiedHost?.hostKey != convHost.hostKey) {
        connection.focusHost(convHost, agent: agent, session: rt.session);
      } else {
        connection.focusSessionView(agent: agent, session: rt.session);
      }
      if (conv?.persistentSessions == true &&
          !rt.running &&
          conv!.entries.isNotEmpty) {
        unawaited(pullRemoteHistory(id));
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

    if (convHost != null && agent != null && fallbackAgent == null) {
      // Keep the previous SSH pool alive without exposing its Agent to this draft.
      connection.clearSelectedAgent(closeSession: false);
      warmActiveProfile();
      if (autoConnectIfOffline &&
          connection.autoReconnectLastHost &&
          connection.hasAnyCredentialFor(convHost.hostKey)) {
        unawaited(_restoreTarget(id, convHost));
      }
      return;
    }

    if (fallbackAgent != null) {
      connection.selectAgent(fallbackAgent);
    } else {
      connection.clearSelectedAgent(closeSession: false);
    }
  }

  Future<void> _restoreTarget(String id, HostProfile host) async {
    try {
      final ok = await connection.ensureHostConnected(
        host.hostKey,
        focus: false,
      );
      if (_disposed ||
          !ok ||
          activeId != id ||
          connection.resolveHost(host.hostKey)?.poolKey != host.poolKey) {
        return;
      }
      _syncConnectionViewFor(id, autoConnectIfOffline: true);
    } catch (_) {
      // The offline conversation remains readable and can be retried.
    }
  }

  final quota = QuotaController();

  AgentQuotaTarget? quotaTargetFor(ConversationRecord? conversation) {
    final host = connection.resolveHost(conversation?.hostKey);
    final agent = _agentProfileForConversation(conversation);
    if (host == null || agent == null) return null;
    return AgentQuotaTarget(host, connection.configuredAgent(host, agent));
  }

  List<AgentQuotaTarget> get quotaTargets {
    final targets = <String, AgentQuotaTarget>{};
    for (final host in connection.savedHosts.values) {
      for (final agent in connection.candidatesForHost(host.hostKey)) {
        final target = AgentQuotaTarget(
          host,
          connection.configuredAgent(host, agent),
        );
        targets[target.key] = target;
      }
    }
    for (final conversation in sortedConversations) {
      final target = quotaTargetFor(conversation);
      if (target != null) targets.putIfAbsent(target.key, () => target);
    }
    return targets.values.toList();
  }

  AgentProfile? get historyAgent => activeConversation?.executable == null
      ? connection.selectedAgent
      : _agentProfileForConversation(activeConversation);

  AgentProfile? _agentProfileForConversation(ConversationRecord? conv) {
    if (conv == null || conv.executable == null || conv.cwd == null) {
      return null;
    }
    final configId = conv.agentConfigId ?? '';
    var env = conv.agentEnvVars;
    if (configId.isNotEmpty) {
      final hostKey = conv.hostKey;
      if (hostKey == null) return null;
      final matches = connection
          .customAgentsForHost(hostKey)
          .where((config) => config.id == configId);
      if (matches.length != 1) return null;
      final saved = matches.single.toAgentProfile(fallbackCwd: conv.cwd!);
      if (saved.executable != conv.executable ||
          saved.protocol != conv.protocol ||
          saved.cwd != (conv.defaultCwd ?? conv.cwd) ||
          !listEquals(saved.args, conv.args)) {
        return null;
      }
      env = saved.envVars;
    }
    if (conv.requiresAgentEnvironment && env.isEmpty) return null;
    return AgentProfile(
      conv.agentTitle ?? 'Agent',
      conv.executable!,
      conv.cwd!,
      conv.args,
      conv.protocol,
      env,
      configId,
      conv.persistentSessions,
      conv.persistentScope,
      conv.foregroundOnly,
    );
  }

  void deleteConversation(String id) {
    if (isConversationRunning(id)) {
      unawaited(stopConversation(id));
    }
    runtimes.remove(id);
    _levels.remove(id);
    _scopes.remove(id);
    _attachmentDrafts.remove(id);
    _historyIndex.close();
    final deleted = conversations.remove(id);
    if (activeId == id) {
      activeId = '';
      _resetComposerDraftUi();
      if (deleted?.isLocal != true) {
        connection.clearSelectedAgent(closeSession: !anyRunning);
      }
    }
    persistNow();
    notifyListeners();
  }

  final _attachmentDrafts = <String, List<ComposerAttachment>>{};
  void _parkDraft() {
    if (activeId.isNotEmpty && pendingAttachments.isNotEmpty) {
      _attachmentDrafts[activeId] = List.of(pendingAttachments);
    }
    _resetComposerDraftUi();
  }

  void _restoreFiles() {
    pendingAttachments.addAll(_attachmentDrafts.remove(activeId) ?? const []);
  }

  void warmActiveProfile() {
    final conv = activeConversation;
    final host = connection.resolveHost(conv?.hostKey ?? '');
    final agent = _agentProfileForConversation(conv);
    if (host != null &&
        agent != null &&
        routeKey(host, agent) == conv?.route &&
        connection.activeSession == null) {
      connection.prepareCapabilities(host, agent);
    }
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

  bool enqueueMessage(String text) {
    final trimmed = text.trim();
    final rt = _ensureActiveRuntime;
    if (rt == null || (trimmed.isEmpty && pendingAttachments.isEmpty)) {
      return false;
    }
    rt.queuedTurns.add(
      QueuedTurn(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        text: trimmed,
        attachments: List.of(pendingAttachments),
      ),
    );
    pendingAttachments.clear();
    notifyListeners();
    return true;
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
    final conv = activeConversation;
    if (rt == null || req == null || conv == null) return;
    final session = _resolveSessionFor(conv, rt);
    if (session == null) return;
    rt.pendingPermission = null;
    // A backend-wide grant would bypass subsequent local checks.
    if (decision == PermissionDecision.allowForChat) {
      decision = conv.isLocal
          ? PermissionDecision.deny
          : PermissionDecision.allowOnce;
    }
    if (connection.permissionPolicy.isStrictDeny ||
        !conv.isLocal &&
            PermissionBroker(commandPolicy)
                    .scan(
                      req.commandOrPath.isEmpty ? req.title : req.commandOrPath,
                      level:
                          rt.permissionPreset == ChatPermissionPreset.readOnly
                          ? AccessLevel.read
                          : AccessLevel.ask,
                      strict: false,
                    )
                    .action ==
                CommandRuleAction.deny) {
      decision = PermissionDecision.deny;
    }
    unawaited(
      commandPolicy.recordAudit(
        command: conv.isLocal
            ? 'Local tool · ${req.requestId}'
            : req.commandOrPath.isNotEmpty
            ? req.commandOrPath
            : req.title,
        decision: decision == PermissionDecision.deny
            ? CommandRuleAction.deny
            : CommandRuleAction.allow,
        source: 'user',
      ),
    );
    feel?.moment(
      decision == PermissionDecision.deny ? HapticKind.off : HapticKind.on,
    );
    onInteractionResolved?.call(conv, req.requestId);
    notifyListeners();
    await session.respondPermission(req.requestId, decision);
  }

  final _answeringQuestions = <PendingQuestion>{};

  Future<bool> answerQuestion(List<String> answers) async {
    final rt = _activeRuntime;
    final q = rt?.pendingQuestion;
    final conv = activeConversation;
    if (rt == null || q == null || conv == null) return false;
    final session = _resolveSessionFor(conv, rt);
    if (session == null || !_answeringQuestions.add(q)) return false;
    try {
      if (requestSharing != null &&
          (!await _allowSharing(conv) ||
              rt.pendingQuestion != q ||
              activeConversation != conv)) {
        return false;
      }
      await session.answerQuestion(q.requestId, answers);
    } catch (_) {
      return false;
    } finally {
      _answeringQuestions.remove(q);
    }
    if (identical(rt.pendingQuestion, q)) rt.pendingQuestion = null;
    final list = conv.entries;
    if (list.isNotEmpty && !list.last.isUser) {
      list.last.answeredQuestions.add(
        AnsweredQuestionRecord(prompt: q.prompt, answers: List.of(answers)),
      );
    }
    persistNow();
    onInteractionResolved?.call(conv, q.requestId);
    notifyListeners();
    return true;
  }

  /// Hands off the current conversation to [targetAgent] in the same workspace
  /// directory, returning the pre-filled handoff brief draft.
  String handoffToAgent(
    HostProfile host,
    AgentProfile targetAgent,
    String handoffPrompt,
  ) {
    final prior = activeConversation;
    final same = prior != null && prior.hostKey == host.hostKey;
    final binding = same
        ? resolveWorkspace?.call(host.hostKey, prior.executionWorkspaceId)
        : null;
    final scopedTarget = targetAgent.copyWith(
      cwd: same ? prior.cwd : targetAgent.cwd,
    );
    newConversation(
      host,
      scopedTarget,
      workspace: binding,
      defaultCwd: targetAgent.cwd,
    );
    if (activeConversation != null) {
      activeConversation!.draft = handoffPrompt;
      persistNow();
    }
    notifyListeners();
    return handoffPrompt;
  }

  void dismissPlanReview() {
    final rt = _activeRuntime;
    final conv = activeConversation;
    final plan = rt?.pendingPlanReview;
    if (rt == null || plan == null) return;
    rt.pendingPlanReview = null;
    if (conv != null) {
      onInteractionResolved?.call(conv, plan.requestId);
    }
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
    _attachmentDrafts.clear();
    _levels.clear();
    _scopes.clear();
    _historyIndex.close();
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

  bool get isDemoMode => connection.isDemoMode;

  /// Enters offline Interactive Demo Mode and seeds two sample conversations
  /// across `Demo Mac Studio` and `Demo GPU Server` without touching history.
  void enterDemoMode({Duration stepDelay = const Duration(milliseconds: 35)}) {
    connection.enterDemoMode(stepDelay: stepDelay);
    // Clean any stale demo chats first.
    for (final id in _demoConversationIds.toList()) {
      runtimes.remove(id);
      _attachmentDrafts.remove(id);
      conversations.remove(id);
    }
    _demoConversationIds.clear();

    const macHost = DemoSandbox.demoHostMac;
    const gpuHost = DemoSandbox.demoHostGpu;
    const macAgent = DemoSandbox.codexDemo;
    const gpuAgent = DemoSandbox.hermesDemo;

    final now = DateTime.now().millisecondsSinceEpoch;
    final gpuConvId = 'demo_conv_gpu';
    conversations[gpuConvId] = ConversationRecord(
      id: gpuConvId,
      title: 'GPU Server · Model Benchmark',
      route: routeKey(gpuHost, gpuAgent),
      hostKey: gpuHost.hostKey,
      hostLabel: gpuHost.displayLabel,
      agentTitle: gpuAgent.title,
      protocol: gpuAgent.protocol,
      executable: gpuAgent.executable,
      cwd: gpuAgent.cwd,
      args: gpuAgent.args,
      modelId: 'claude-4-5-sonnet',
      effortId: 'high',
      modeId: 'auto',
      updatedAtMs: now - 60000,
      entries: [
        ChatMessage(
          true,
          'Check GPU utilization and latency on Demo GPU Server.',
        ),
        ChatMessage(
          false,
          '**[Demo · Demo GPU Server · Hermes]**\n\n'
          'GPU memory is healthy (`14.2 / 24.0 GB`), median token latency is `18 ms`.\n'
          '- Switch between `Demo Mac Studio` and `Demo GPU Server` anytime in the left drawer.\n'
          '- You can also send a message right here to test live streaming replies.',
          thinking: 'Querying simulated GPU telemetry and service health…',
          modelId: 'claude-4-5-sonnet',
          effortId: 'high',
          elapsedMs: 640,
        ),
      ],
    );
    _demoConversationIds.add(gpuConvId);

    final macConvId = 'demo_conv_mac';
    conversations[macConvId] = ConversationRecord(
      id: macConvId,
      title: 'AgentLink Sandbox · Quick Tour',
      route: routeKey(macHost, macAgent),
      hostKey: macHost.hostKey,
      hostLabel: macHost.displayLabel,
      agentTitle: macAgent.title,
      protocol: macAgent.protocol,
      executable: macAgent.executable,
      cwd: macAgent.cwd,
      args: macAgent.args,
      modelId: 'gpt-6-luna',
      effortId: 'medium',
      modeId: 'auto',
      updatedAtMs: now,
      entries: [
        ChatMessage(true, 'Show me what AgentLink can do on my Mac.'),
        ChatMessage(
          false,
          'Welcome to **AgentLink Interactive Demo Mode**!\n\n'
          'Try these features right now (100% offline, no SSH server needed):\n'
          '1. **Send any prompt below** to watch live streaming Markdown, thinking steps, tool calls, and diff previews.\n'
          '2. **Swipe from the left edge** to filter conversations across `Demo Mac Studio` and `Demo GPU Server`.\n'
          '3. **Tap the model pill** in the top bar to switch models and reasoning effort.\n'
          '4. Tap **Exit Demo** anytime to connect your own Mac/Linux SSH host.',
          thinking: 'Preparing interactive sandbox tour on Demo Mac Studio…',
          toolCalls: const [
            ToolCallState(
              id: 'demo_intro_tool',
              verb: 'Run',
              summary: 'Inspect workspace & check git status',
              status: ToolCallStatus.completed,
              argsJson: 'git status --short',
              output: 'On branch main — working tree clean',
            ),
          ],
          diffs: const [
            FileDiffSummary(
              path: 'lib/app_demo.dart',
              addedLines: 8,
              removedLines: 2,
              unifiedDiff:
                  '@@ -1,4 +1,10 @@\n'
                  '-// Setup pending\n'
                  '+// Connected to private SSH host via AgentLink\n'
                  '+const ready = true;\n',
            ),
          ],
          modelId: 'gpt-6-luna',
          effortId: 'medium',
          elapsedMs: 520,
        ),
      ],
    );
    _demoConversationIds.add(macConvId);

    activeId = macConvId;
    final macSession = connection.activeSession;
    if (macSession != null) {
      final rt = runtimes.runtimeFor(macConvId);
      rt.bindSession(
        macSession,
        _sessionEventsFor(conversations[macConvId]!, rt, macSession),
      );
    }
    notifyListeners();
  }

  /// Exits Demo Mode and cleans up all temporary sandbox conversations.
  void exitDemoMode() {
    for (final id in _demoConversationIds.toList()) {
      runtimes.remove(id);
      _attachmentDrafts.remove(id);
      conversations.remove(id);
    }
    _demoConversationIds.clear();
    if (!conversations.containsKey(activeId)) {
      activeId = sortedConversations.isNotEmpty
          ? sortedConversations.first.id
          : '';
    }
    connection.exitDemoMode();
    notifyListeners();
  }

  void persistNow({String? overrideDraft}) {
    unawaited(
      _writeArchive(overrideDraft: overrideDraft).catchError((Object _) {
        archiveIssue = true;
        _notify();
      }),
    );
  }

  Future<void> _writeArchive({String? overrideDraft}) async {
    final store = _archive;
    if (overrideDraft != null && activeConversation != null) {
      activeConversation!.draft = overrideDraft;
    }
    if (store == null || store.readOnly) return;
    final persistedChats = <String, dynamic>{};
    for (final entry in conversations.entries) {
      if (_demoConversationIds.contains(entry.key) ||
          DemoSandbox.isDemoHostKey(entry.value.hostKey)) {
        continue;
      }
      persistedChats[entry.key] = entry.value.toJson();
    }
    final persistedSelected = _demoConversationIds.contains(activeId)
        ? ''
        : activeId;
    final snapshot = <String, dynamic>{
      'version': ArchiveStore.currentVersion,
      'selected': persistedSelected,
      'chats': persistedChats,
    };
    await store.write(snapshot);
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
    final convHost = connection.resolveHost(conv.hostKey ?? '__unbound__');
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

    if (activeId != conversationId ||
        anyRunning ||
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
      rt.bindSession(session, _sessionEventsFor(conv, rt, session));
      _restorePersistentSession(conv, rt, session);
      notifyListeners();
      return true;
    }

    if (connection.selectedAgent?.foregroundOnly != agent.foregroundOnly ||
        connection.selectedAgent?.persistentScope != agent.persistentScope ||
        connection.selectedAgent?.persistentSessions !=
            agent.persistentSessions ||
        connection.selectedAgent?.executable != agent.executable ||
        connection.selectedAgent?.cwd != agent.cwd ||
        connection.selectedAgent?.protocol != agent.protocol ||
        connection.selectedAgent?.configId != agent.configId ||
        !listEquals(connection.selectedAgent?.args, agent.args) ||
        !mapEquals(connection.selectedAgent?.envVars, agent.envVars)) {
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
      rt.bindSession(s, _sessionEventsFor(conv, rt, s));
      _restorePersistentSession(conv, rt, s);
      notifyListeners();
    }
    return ok;
  }

  final _pulls = <String, Future<bool>>{};

  Future<bool> pullRemoteHistory(String id) => _pulls.putIfAbsent(
    id,
    () => _pull(id).whenComplete(() {
      _pulls.remove(id);
    }),
  );

  Future<bool> _pull(String id) async {
    final conv = conversations[id];
    final sid = conv?.remoteSessionId;
    if (conv == null ||
        conv.isLocal ||
        id != activeId ||
        sid == null ||
        sid.isEmpty ||
        !conv.persistentSessions) {
      return false;
    }
    final rt = runtimes.runtimeFor(id);
    bool valid() =>
        !_disposed &&
        identical(conversations[id], conv) &&
        conv.remoteSessionId == sid &&
        rt.remoteSnapshot?.sessionId == sid &&
        rt.remoteSnapshot?.stale == false;
    try {
      final session = rt.session;
      if (rt.activeAnswer != null) return false;
      if (!rt.hasLiveSession) return await connectConversation(id) && valid();
      if (session is! PersistentAgentSession) return false;
      final source = session as PersistentAgentSession;
      if (!source.persistence.readableHistory) return false;
      try {
        await source.syncAfterResume();
      } catch (_) {
        if (!identical(rt.session, session) ||
            rt.activeAnswer != null ||
            activeId != id ||
            _disposed) {
          return false;
        }
        await source.detach();
        if (!identical(rt.session, session) || activeId != id || _disposed) {
          return false;
        }
        return await connectConversation(id) && valid();
      }
      final latest = source.remoteSnapshot;
      if (!identical(rt.session, session) ||
          latest == null ||
          latest.stale ||
          latest.sessionId != sid ||
          _disposed ||
          rt.activeAnswer != null) {
        return false;
      }
      if (!identical(rt.remoteSnapshot, latest)) {
        _applyRemoteSnapshot(conv, rt, latest);
      }
      return valid();
    } catch (_) {
      return false;
    }
  }

  /// Automatically resumes the active conversation's Agent session once
  /// [hostKey] has finished SSH reconnection (cold start, resume, or drop).
  Future<bool> reconnectActiveConversationForHost(String hostKey) async {
    final host = connection.resolveHost(hostKey);
    if (host == null) return false;
    final conv = activeConversation;

    if (conv != null && conv.hostKey == hostKey) {
      final rt = runtimes.existing(conv.id);
      if (rt != null && rt.hasLiveSession) {
        final current = rt.session!;
        if (current is! PersistentAgentSession || conv.entries.isEmpty) {
          return true;
        }
        final persistent = current as PersistentAgentSession;
        if (!persistent.persistence.survivesDisconnect) return true;
        try {
          await persistent.syncAfterResume();
          if (!identical(rt.session, current)) return false;
        } catch (_) {
          if (!identical(rt.session, current)) return false;
          final sending = rt.activeAnswer != null;
          await persistent.detach();
          // The original send owns its failure/reattach path until it settles.
          if (sending ||
              activeId != conv.id ||
              !identical(rt.session, current)) {
            return false;
          }
          if (!connection.autoReconnectLastHost) return false;
          return connectConversation(conv.id);
        }
        return true;
      }
      if (conv.executable == null) return false;
      final matched = connection.resolveBestAutoConnectAgent(
        preferredProtocolWire: conv.protocol.wireName,
        preferredExecutable: conv.executable,
        // Discovered CLI paths are rooted at HOME. A bound thread can
        // belong to a different project on the same verified account.
        preferredCwd:
            conv.persistentScope.isNotEmpty &&
                (conv.agentConfigId ?? '').isEmpty
            ? null
            : conv.defaultCwd ?? conv.cwd,
        preferredArgs: conv.args,
        preferredConfigId: conv.agentConfigId ?? '',
      );
      if (matched == null) return true;
      connection.focusHost(
        host,
        agent: matched.copyWith(cwd: conv.cwd),
        session: null,
      );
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
    if (conv.isLocal) return _localSession(conv, rt);
    if (!(conv.hostKey?.isNotEmpty ?? false) ||
        connection.resolveHost(conv.hostKey) == null) {
      return null;
    }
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
        rt.bindSession(shared, _sessionEventsFor(conv, rt, shared));
        return shared;
      }
    }
    return null;
  }

  void _restorePersistentSession(
    ConversationRecord conv,
    ConversationRuntime rt,
    AgentSession session,
  ) {
    if (session is ImportedTranscript && conv.entries.isEmpty) {
      final history = (session as ImportedTranscript).importedHistory;
      if (history != null) {
        _applyRemoteSnapshot(conv, rt, history);
        persistNow();
      }
    }
    if (session is! PersistentAgentSession) return;
    final persistent = session as PersistentAgentSession;
    if (!persistent.persistence.survivesDisconnect) return;
    persistent.attachObserver();
    conv.persistentSessions = true;
    conv.persistentScope = persistent.runtimeScope;
    conv.remoteSessionId = session.remoteSessionId;
    final snapshot = persistent.remoteSnapshot;
    if (snapshot != null) _applyRemoteSnapshot(conv, rt, snapshot);
    persistNow();
  }

  void _applyRemoteSnapshot(
    ConversationRecord conv,
    ConversationRuntime rt,
    RemoteSessionSnapshot snapshot,
  ) {
    if (snapshot.sessionId != conv.remoteSessionId) return;
    if (snapshot.stale) {
      rt.pendingPermission = null;
      rt.pendingQuestion = null;
    }
    rt.remoteSnapshot = snapshot;
    rt.running =
        !snapshot.stale &&
        (snapshot.state == RemoteExecutionState.running ||
            snapshot.state == RemoteExecutionState.waitingApproval ||
            snapshot.state == RemoteExecutionState.waitingInput);
    rt.interruptedByDisconnect = snapshot.stale;
    if (!snapshot.stale && snapshot.turns.isNotEmpty) {
      final projected = mergeRemoteHistory(conv.entries, snapshot);
      // Preserve the local archive if the server returned no readable items.
      if (projected.isNotEmpty) {
        if (conv.recoveryBackup.isEmpty &&
            conv.entries.any(
              (m) => m.remoteTurnId == null && m.delivery == null,
            )) {
          conv.recoveryBackup.addAll(conv.entries.map((m) => m.clone()));
        }
        conv.entries
          ..clear()
          ..addAll(projected);
      }
      rt.streamingText.value = '';
      rt.streamingThinking.value = '';
    }
    _notify();
    persistNow();
  }

  void Function(AgentStreamEvent) _sessionEventsFor(
    ConversationRecord conv,
    ConversationRuntime runtime,
    AgentSession session,
  ) {
    final target = quotaTargetFor(conv);
    return (event) =>
        _handleSessionEventFor(conv, runtime, session, event, target);
  }

  void _handleSessionEventFor(
    ConversationRecord conv,
    ConversationRuntime rt,
    AgentSession session,
    AgentStreamEvent event,
    AgentQuotaTarget? quotaTarget,
  ) {
    if (_disposed || !identical(rt.session, session)) return;
    switch (event) {
      case InteractionResolvedEvent(:final requestId):
        if (rt.pendingPermission?.requestId == requestId) {
          rt.pendingPermission = null;
        }
        if (rt.pendingQuestion?.requestId == requestId) {
          rt.pendingQuestion = null;
        }
        if (rt.pendingPlanReview?.requestId == requestId) {
          rt.pendingPlanReview = null;
        }
        onInteractionResolved?.call(conv, requestId);
        _notify();
      case RemoteTurnAcceptedEvent(:final turnId):
        final pending = conv.entries.where(
          (m) => m.isUser && m.delivery == 'pending',
        );
        if (pending.isNotEmpty) {
          final accepted = pending.last;
          accepted.remoteTurnId = turnId;
          accepted.delivery = 'accepted';
          rt.activeAnswer?.remoteTurnId = turnId;
          persistNow();
        }
      case RemoteSnapshotEvent(:final snapshot):
        _applyRemoteSnapshot(conv, rt, snapshot);
      case CapabilitiesChangedEvent(:final capabilities):
        if (session is ControlledSession &&
            !(session as ControlledSession).canControl) {
          rt.pendingPermission = null;
          rt.pendingQuestion = null;
        }
        _notify();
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
            calls[idx] = RunProtocol.merge(calls[idx], toolCall);
          } else {
            calls.add(RunProtocol.merge(null, toolCall));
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
          onToolCallUpdated?.call(conv, toolCall);
          _notify();
        }
      case PermissionRequestEvent(:final request):
        if (conv.isLocal) {
          if (connection.permissionPolicy.isStrictDeny ||
              conv.modeId == 'plain' ||
              session is! LocalAgentSession) {
            unawaited(
              session.respondPermission(
                request.requestId,
                PermissionDecision.deny,
              ),
            );
          } else {
            rt.pendingPermission = request;
            feel?.moment(HapticKind.approval, SoundCue.approval);
            onPermissionRequested?.call(conv, request);
            _notify();
          }
          break;
        }
        final cmd = request.commandOrPath.isNotEmpty
            ? request.commandOrPath
            : request.title;
        final isReadOnlyChat =
            rt.permissionPreset == ChatPermissionPreset.readOnly;
        final level = isReadOnlyChat
            ? AccessLevel.read
            : _levels[conv.id] ??
                  (connection.permissionPolicy.isAutoApprove ||
                          rt.autoApproveForChat
                      ? AccessLevel.smart
                      : AccessLevel.ask);
        final eval = PermissionBroker(commandPolicy).scan(
          cmd,
          level: level,
          strict: connection.permissionPolicy.isStrictDeny,
          human:
              request.requiresHumanDecision ||
              request.commandOrPath.trim().isEmpty,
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
        onQuestionRequested?.call(conv, question);
        _notify();
      case PlanReviewEvent(:final plan):
        rt.pendingPlanReview = plan;
        feel?.moment(HapticKind.question, SoundCue.question);
        onPlanReviewRequested?.call(conv, plan);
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
      case AgentQuotaEvent(:final snapshot):
        if (quotaTarget != null) quota.observe(quotaTarget, snapshot);
      case UsageUpdateEvent(:final usage, :final turnTotals):
        conv.latestUsage = usage;
        if (turnTotals) rt.activeAnswer?.turnUsage = usage;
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
    VoidCallback? onAccepted,
  }) async {
    final origin = activeId;
    if (running) await stopGeneration();
    if (activeId != origin) return;
    await sendMessage(
      rawText,
      onStreamTick: onStreamTick,
      onAccepted: onAccepted,
    );
  }

  final _submitting = <String>{};

  Future<void> sendMessage(
    String rawText, {
    List<ComposerAttachment>? overrideAttachments,
    VoidCallback? onStreamTick,
    VoidCallback? onAccepted,
    String? targetConversationId,
  }) async {
    final convId = targetConversationId ?? activeId;
    if (!_submitting.add(convId)) return;
    var reserved = true;
    try {
      await _sendMessage(
        rawText,
        convId: convId,
        overrideAttachments: overrideAttachments,
        onStreamTick: onStreamTick,
        onAccepted: () {
          _submitting.remove(convId);
          reserved = false;
          onAccepted?.call();
        },
        useQuote: targetConversationId == null,
      );
    } finally {
      if (reserved) _submitting.remove(convId);
    }
  }

  Future<void> stopGeneration() => stopConversation(activeId);

  Future<void> stopConversation(String conversationId) async {
    final rt = runtimes.existing(conversationId);
    final conv = conversations[conversationId];
    final session =
        rt?.session ??
        (rt != null && conv != null && conversationId == activeId
            ? _resolveSessionFor(conv, rt)
            : null);
    final confirmed = await session?.cancel() ?? false;
    feel?.moment(HapticKind.stopped, SoundCue.stopped);
    if (conv?.isLocal != true && conversationId == activeId && !anyRunning) {
      connection.markStopped(confirmed);
    }
  }

  Future<void> get archiveFlushed => _archive?.flushed ?? Future<void>.value();

  void handleAppPaused({String? currentDraft}) {
    persistNow(overrideDraft: currentDraft);
    connection.handleAppPaused();
  }

  String _createConversation(
    HostProfile host,
    AgentProfile agent,
    String route, {
    WorkspaceRecord? workspace,
    String? defaultCwd,
  }) {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final defaults =
        connection.verifiedHost?.hostKey == host.hostKey &&
            connection.selectedAgent == agent
        ? connection.currentDefaults
        : const BackendDefaults();
    conversations[id] = ConversationRecord(
      id: id,
      title: agent.title,
      route: route,
      hostKey: host.hostKey,
      hostLabel: host.displayLabel,
      historyOrigin: historyScope(host, agent),
      agentTitle: agent.title,
      protocol: agent.protocol,
      executable: agent.executable,
      cwd: agent.cwd,
      workspaceId: workspace?.id,
      executionWorkspaceId: workspace?.id,
      defaultCwd: defaultCwd,
      args: agent.args,
      agentEnvVars: Map<String, String>.from(agent.envVars),
      agentConfigId: agent.configId.isEmpty ? null : agent.configId,
      foregroundOnly: agent.foregroundOnly,
      persistentSessions:
          !agent.foregroundOnly &&
          (agent.persistentSessions ||
              connection
                  .backendConfigFor(
                    host.hostKey,
                    ConnectionController.backendIdFor(agent),
                  )
                  .persistentSessions),
      modelId: defaults.modelId,
      effortId: defaults.effortId,
      modeId: defaults.modeId,
    );
    if (connection.isDemoMode && DemoSandbox.isDemoHostKey(host.hostKey)) {
      _demoConversationIds.add(id);
    }
    return id;
  }

  void _notify() {
    if (_phoneChat != null && activeId != _phoneChat) {
      unawaited(phoneBridge?.close());
    }
    if (!_disposed) super.notifyListeners();
  }

  @override
  void notifyListeners() {
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _historyIndex.close();
    unawaited(phoneBridge?.close());
    hub.dispose();
    quota.dispose();
    runtimes.disposeAll();
    _draftTimer?.cancel();
    _idleStreamingText.dispose();
    _idleStreamingThinking.dispose();
    super.dispose();
  }
}

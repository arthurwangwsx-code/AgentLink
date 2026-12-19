export 'stream_events.dart';

import 'agent_profile.dart';
import 'attachment_models.dart';
import 'stream_events.dart';

class ChatFolder {
  final String id;
  String name;
  final int createdAtMs;

  ChatFolder({required this.id, required this.name, int? createdAtMs})
    : createdAtMs = createdAtMs ?? DateTime.now().millisecondsSinceEpoch;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'createdAt': createdAtMs,
  };

  factory ChatFolder.fromJson(Map<String, dynamic> json) => ChatFolder(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    createdAtMs: json['createdAt'] as int?,
  );
}

class ChatMessageVersion {
  final String body;
  final String thinking;
  final List<ToolCallState> toolCalls;
  final List<FileDiffSummary> diffs;
  final int? elapsedMs;
  final bool failed;
  final int timestampMs;

  const ChatMessageVersion({
    required this.body,
    this.thinking = '',
    this.toolCalls = const [],
    this.diffs = const [],
    this.elapsedMs,
    this.failed = false,
    required this.timestampMs,
  });

  Map<String, dynamic> toJson() => {
    'body': body,
    if (thinking.isNotEmpty) 'thinking': thinking,
    if (toolCalls.isNotEmpty)
      'tools': toolCalls.map((t) => t.toJson()).toList(),
    if (diffs.isNotEmpty) 'diffs': diffs.map((d) => d.toJson()).toList(),
    if (elapsedMs != null) 'elapsedMs': elapsedMs,
    if (failed) 'failed': true,
    'ts': timestampMs,
  };

  factory ChatMessageVersion.fromJson(Map<String, dynamic> data) =>
      ChatMessageVersion(
        body: data['body'] as String? ?? '',
        thinking: data['thinking'] as String? ?? '',
        toolCalls: (data['tools'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ToolCallState.fromJson)
            .toList(),
        diffs: (data['diffs'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(FileDiffSummary.fromJson)
            .toList(),
        elapsedMs: data['elapsedMs'] as int?,
        failed: data['failed'] == true,
        timestampMs: data['ts'] as int? ?? 0,
      );
}

class ChatMessage {
  final bool isUser;
  String? remoteTurnId;
  String? delivery;
  String? runId;
  TokenUsageSnapshot? turnUsage;
  String body;
  String thinking;
  final List<ToolCallState> toolCalls;
  final List<FileDiffSummary> diffs;
  final List<MessageAttachmentRef> attachments;
  final List<AnsweredQuestionRecord> answeredQuestions;
  final List<ChatMessageVersion> versions;
  int activeVersionIndex;
  String? modelId;
  String? effortId;
  int? elapsedMs;
  bool failed;
  int timestampMs;

  ChatMessage(
    this.isUser,
    this.body, {
    this.thinking = '',
    this.remoteTurnId,
    this.delivery,
    this.runId,
    this.turnUsage,
    List<ToolCallState>? toolCalls,
    List<FileDiffSummary>? diffs,
    List<MessageAttachmentRef>? attachments,
    List<AnsweredQuestionRecord>? answeredQuestions,
    List<ChatMessageVersion>? versions,
    this.activeVersionIndex = 0,
    this.modelId,
    this.effortId,
    this.elapsedMs,
    this.failed = false,
    int? timestampMs,
  }) : toolCalls = toolCalls ?? [],
       diffs = diffs ?? [],
       attachments = attachments ?? [],
       answeredQuestions = answeredQuestions ?? [],
       versions = versions ?? [],
       timestampMs = timestampMs ?? DateTime.now().millisecondsSinceEpoch;

  bool get hasProcessSteps => thinking.isNotEmpty || toolCalls.isNotEmpty;

  int get versionCount => versions.isEmpty ? 1 : versions.length;

  bool get hasMultipleVersions => versions.length > 1;

  ChatMessageVersion snapshotCurrentVersion() => ChatMessageVersion(
    body: body,
    thinking: thinking,
    toolCalls: List.of(toolCalls),
    diffs: List.of(diffs),
    elapsedMs: elapsedMs,
    failed: failed,
    timestampMs: timestampMs,
  );

  void ensureVersionsInitialized() {
    if (versions.isEmpty) {
      versions.add(snapshotCurrentVersion());
      activeVersionIndex = 0;
    } else if (activeVersionIndex >= 0 &&
        activeVersionIndex < versions.length) {
      versions[activeVersionIndex] = snapshotCurrentVersion();
    }
  }

  void applyVersion(int index) {
    if (index < 0 || index >= versions.length) return;
    ensureVersionsInitialized();
    activeVersionIndex = index;
    final target = versions[index];
    body = target.body;
    thinking = target.thinking;
    toolCalls
      ..clear()
      ..addAll(target.toolCalls);
    diffs
      ..clear()
      ..addAll(target.diffs);
    elapsedMs = target.elapsedMs;
    failed = target.failed;
  }

  ChatMessage clone() => ChatMessage.fromJson(toJson());

  Map<String, dynamic> toJson() => {
    'user': isUser,
    if (remoteTurnId != null) 'remoteTurnId': remoteTurnId,
    if (delivery != null) 'delivery': delivery,
    if (runId != null) 'runId': runId,
    if (turnUsage != null) 'turnUsage': turnUsage!.toJson(),
    'body': body,
    if (thinking.isNotEmpty) 'thinking': thinking,
    if (toolCalls.isNotEmpty)
      'tools': toolCalls.map((t) => t.toJson()).toList(),
    if (diffs.isNotEmpty) 'diffs': diffs.map((d) => d.toJson()).toList(),
    if (attachments.isNotEmpty)
      'attachments': attachments.map((a) => a.toJson()).toList(),
    if (answeredQuestions.isNotEmpty)
      'answeredQuestions': answeredQuestions.map((q) => q.toJson()).toList(),
    if (versions.length > 1)
      'versions': versions.map((v) => v.toJson()).toList(),
    if (versions.length > 1) 'activeVersion': activeVersionIndex,
    if (modelId != null) 'modelId': modelId,
    if (effortId != null) 'effortId': effortId,
    if (elapsedMs != null) 'elapsedMs': elapsedMs,
    if (failed) 'failed': true,
    'ts': timestampMs,
  };

  factory ChatMessage.fromJson(Map<String, dynamic> data) => ChatMessage(
    data['user'] as bool,
    data['body'] as String,
    remoteTurnId: data['remoteTurnId'] as String?,
    delivery: data['delivery'] == 'pending'
        ? 'unknown'
        : data['delivery'] as String?,
    runId: data['runId'] as String?,
    turnUsage: data['turnUsage'] is Map<String, dynamic>
        ? TokenUsageSnapshot.fromJson(data['turnUsage'] as Map<String, dynamic>)
        : null,
    thinking: data['thinking'] as String? ?? '',
    toolCalls: (data['tools'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ToolCallState.fromJson)
        .toList(),
    diffs: (data['diffs'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(FileDiffSummary.fromJson)
        .toList(),
    attachments: (data['attachments'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(MessageAttachmentRef.fromJson)
        .toList(),
    answeredQuestions: (data['answeredQuestions'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AnsweredQuestionRecord.fromJson)
        .toList(),
    versions: (data['versions'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ChatMessageVersion.fromJson)
        .toList(),
    activeVersionIndex: data['activeVersion'] as int? ?? 0,
    modelId: data['modelId'] as String?,
    effortId: data['effortId'] as String?,
    elapsedMs: data['elapsedMs'] as int?,
    failed: data['failed'] == true,
    timestampMs: data['ts'] as int?,
  );
}

class ConversationRecord {
  bool compact;
  String? channelId;
  String? assistantId;
  String? sourceId;
  String? historyOrigin;
  bool get isLocal => channelId != null;

  final String id;
  String title;
  final String route;
  final String? hostKey;
  String? hostLabel;
  String? workspaceId;
  final String? executionWorkspaceId;
  final String? defaultCwd;
  String? folderId;
  bool isPinned;
  bool isArchived;
  int? archivedAtMs;
  final String? agentTitle;
  final BackendProtocol protocol;
  final String? executable;
  final String? cwd;
  final List<String> args;
  final Map<String, String> agentEnvVars;
  final String? agentConfigId;
  final bool requiresAgentEnvironment;
  bool persistentSessions;
  String persistentScope;
  bool foregroundOnly;
  final List<ChatMessage> recoveryBackup;
  String? remoteSessionId;
  String? modelId;
  String? effortId;
  String? modeId;
  TokenUsageSnapshot? latestUsage;
  int updatedAtMs;
  String draft;
  final List<ChatMessage> entries;

  ConversationRecord({
    this.compact = false,
    this.channelId,
    this.assistantId,
    this.sourceId,
    this.historyOrigin,
    required this.id,
    required this.title,
    required this.route,
    this.hostKey,
    this.hostLabel,
    this.workspaceId,
    this.executionWorkspaceId,
    this.defaultCwd,
    this.folderId,
    this.isPinned = false,
    this.isArchived = false,
    this.archivedAtMs,
    this.agentTitle,
    this.protocol = BackendProtocol.acp,
    this.executable,
    this.cwd,
    this.args = const ['acp'],
    this.agentEnvVars = const {},
    this.agentConfigId,
    this.requiresAgentEnvironment = false,
    this.persistentSessions = false,
    this.persistentScope = '',
    this.foregroundOnly = false,
    List<ChatMessage>? recoveryBackup,
    this.remoteSessionId,
    this.modelId,
    this.effortId,
    this.modeId,
    this.latestUsage,
    int? updatedAtMs,
    this.draft = '',
    List<ChatMessage>? entries,
  }) : recoveryBackup = recoveryBackup ?? [],
       updatedAtMs = updatedAtMs ?? DateTime.now().millisecondsSinceEpoch,
       entries = entries ?? [];

  AgentProfile? get agentProfile {
    if (executable == null || cwd == null) return null;
    return AgentProfile(
      agentTitle ?? title,
      executable!,
      cwd!,
      args,
      protocol,
      agentEnvVars,
      agentConfigId ?? '',
    );
  }

  int get totalToolCalls =>
      entries.fold<int>(0, (sum, m) => sum + m.toolCalls.length);

  List<FileDiffSummary> get allDiffs =>
      entries.expand((m) => m.diffs).toList(growable: false);

  int get totalElapsedMs =>
      entries.fold<int>(0, (sum, m) => sum + (m.elapsedMs ?? 0));

  Map<String, dynamic> toJson() => {
    'title': title,
    'route': route,
    if (recoveryBackup.isNotEmpty)
      'recoveryBackup': recoveryBackup.map((m) => m.toJson()).toList(),
    if (compact) 'compact': true,
    if (channelId != null) 'channelId': channelId,
    if (assistantId != null) 'assistantId': assistantId,
    if (sourceId != null) 'sourceId': sourceId,
    if (historyOrigin != null) 'historyOrigin': historyOrigin,
    if (hostKey != null) 'hostKey': hostKey,
    if (hostLabel != null && hostLabel!.isNotEmpty) 'hostLabel': hostLabel,
    if (workspaceId != null) 'workspaceId': workspaceId,
    if (executionWorkspaceId != null)
      'executionWorkspaceId': executionWorkspaceId,
    if (defaultCwd != null) 'defaultCwd': defaultCwd,
    if (folderId != null) 'folderId': folderId,
    if (isPinned) 'isPinned': true,
    if (isArchived) 'isArchived': true,
    if (archivedAtMs != null) 'archivedAt': archivedAtMs,
    if (agentTitle != null) 'agentTitle': agentTitle,
    'protocol': protocol.wireName,
    if (persistentSessions) 'persistentSessions': true,
    if (foregroundOnly) 'foregroundOnly': true,
    if (persistentScope.isNotEmpty) 'persistentScope': persistentScope,
    if (executable != null) 'executable': executable,
    if (cwd != null) 'cwd': cwd,
    'args': args,
    if (requiresAgentEnvironment || agentEnvVars.isNotEmpty)
      'requiresAgentEnvironment': true,
    if (agentConfigId != null && agentConfigId!.isNotEmpty)
      'agentConfigId': agentConfigId,
    if (remoteSessionId != null) 'remoteSessionId': remoteSessionId,
    if (modelId != null) 'modelId': modelId,
    if (effortId != null) 'effortId': effortId,
    if (modeId != null) 'modeId': modeId,
    if (latestUsage != null) 'usage': latestUsage!.toJson(),
    'updatedAt': updatedAtMs,
    'draft': draft,
    'entries': entries
        .where(
          (m) =>
              m.body.isNotEmpty ||
              m.thinking.isNotEmpty ||
              m.toolCalls.isNotEmpty ||
              m.attachments.isNotEmpty,
        )
        .map((m) => m.toJson())
        .toList(),
  };

  factory ConversationRecord.fromJson(String id, Map<String, dynamic> data) {
    final rawAgentEnv = data['agentEnvVars'];
    return ConversationRecord(
      id: id,
      title: data['title'] as String,
      route: data['route'] as String,
      compact: data['compact'] == true,
      channelId: data['channelId'] as String?,
      assistantId: data['assistantId'] as String?,
      sourceId: data['sourceId'] as String?,
      historyOrigin: data['historyOrigin'] as String?,
      hostKey: data['hostKey'] as String?,
      hostLabel: data['hostLabel'] as String?,
      workspaceId: data['workspaceId'] as String?,
      executionWorkspaceId: data['executionWorkspaceId'] as String?,
      defaultCwd: data['defaultCwd'] as String?,
      folderId: data['folderId'] as String?,
      isPinned: data['isPinned'] == true,
      isArchived: data['isArchived'] == true,
      archivedAtMs: data['archivedAt'] as int?,
      agentTitle: data['agentTitle'] as String?,
      protocol: BackendProtocol.parse(data['protocol'] as String?),
      executable: data['executable'] as String?,
      cwd: data['cwd'] as String?,
      args:
          (data['args'] as List?)?.map((e) => e.toString()).toList() ??
          const ['acp'],
      agentConfigId: data['agentConfigId'] as String?,
      requiresAgentEnvironment:
          data['requiresAgentEnvironment'] == true ||
          (rawAgentEnv is Map && rawAgentEnv.isNotEmpty),
      recoveryBackup: (data['recoveryBackup'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ChatMessage.fromJson)
          .toList(),
      remoteSessionId: data['remoteSessionId'] as String?,
      persistentSessions: data['persistentSessions'] == true,
      foregroundOnly: data['foregroundOnly'] == true,
      persistentScope: data['persistentScope'] as String? ?? '',
      modelId: data['modelId'] as String?,
      effortId: data['effortId'] as String?,
      modeId: data['modeId'] as String?,
      latestUsage: data['usage'] is Map<String, dynamic>
          ? TokenUsageSnapshot.fromJson(data['usage'] as Map<String, dynamic>)
          : null,
      updatedAtMs: data['updatedAt'] as int?,
      draft: data['draft'] as String? ?? '',
      entries: (data['entries'] as List? ?? const [])
          .map((m) => ChatMessage.fromJson(m as Map<String, dynamic>))
          .toList(),
    );
  }
}

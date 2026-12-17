export 'stream_events.dart';

import 'agent_profile.dart';
import 'attachment_models.dart';
import 'stream_events.dart';

class ChatMessage {
  final bool isUser;
  String body;
  String thinking;
  final List<ToolCallState> toolCalls;
  final List<FileDiffSummary> diffs;
  final List<MessageAttachmentRef> attachments;
  int? elapsedMs;
  bool failed;
  final int timestampMs;

  ChatMessage(
    this.isUser,
    this.body, {
    this.thinking = '',
    List<ToolCallState>? toolCalls,
    List<FileDiffSummary>? diffs,
    List<MessageAttachmentRef>? attachments,
    this.elapsedMs,
    this.failed = false,
    int? timestampMs,
  }) : toolCalls = toolCalls ?? [],
       diffs = diffs ?? [],
       attachments = attachments ?? [],
       timestampMs = timestampMs ?? DateTime.now().millisecondsSinceEpoch;

  bool get hasProcessSteps => thinking.isNotEmpty || toolCalls.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'user': isUser,
    'body': body,
    if (thinking.isNotEmpty) 'thinking': thinking,
    if (toolCalls.isNotEmpty)
      'tools': toolCalls.map((t) => t.toJson()).toList(),
    if (diffs.isNotEmpty) 'diffs': diffs.map((d) => d.toJson()).toList(),
    if (attachments.isNotEmpty)
      'attachments': attachments.map((a) => a.toJson()).toList(),
    if (elapsedMs != null) 'elapsedMs': elapsedMs,
    if (failed) 'failed': true,
    'ts': timestampMs,
  };

  factory ChatMessage.fromJson(Map<String, dynamic> data) => ChatMessage(
    data['user'] as bool,
    data['body'] as String,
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
    elapsedMs: data['elapsedMs'] as int?,
    failed: data['failed'] == true,
    timestampMs: data['ts'] as int?,
  );
}

class ConversationRecord {
  final String id;
  String title;
  final String route;
  final String? hostKey;
  final String? agentTitle;
  final BackendProtocol protocol;
  final String? executable;
  final String? cwd;
  final List<String> args;
  String? remoteSessionId;
  String? modelId;
  String? effortId;
  String? modeId;
  int updatedAtMs;
  String draft;
  final List<ChatMessage> entries;

  ConversationRecord({
    required this.id,
    required this.title,
    required this.route,
    this.hostKey,
    this.agentTitle,
    this.protocol = BackendProtocol.acp,
    this.executable,
    this.cwd,
    this.args = const ['acp'],
    this.remoteSessionId,
    this.modelId,
    this.effortId,
    this.modeId,
    int? updatedAtMs,
    this.draft = '',
    List<ChatMessage>? entries,
  }) : updatedAtMs = updatedAtMs ?? DateTime.now().millisecondsSinceEpoch,
       entries = entries ?? [];

  AgentProfile? get agentProfile {
    if (executable == null || cwd == null) return null;
    return AgentProfile(
      agentTitle ?? title,
      executable!,
      cwd!,
      args,
      protocol,
    );
  }

  Map<String, dynamic> toJson() => {
    'title': title,
    'route': route,
    if (hostKey != null) 'hostKey': hostKey,
    if (agentTitle != null) 'agentTitle': agentTitle,
    'protocol': protocol.wireName,
    if (executable != null) 'executable': executable,
    if (cwd != null) 'cwd': cwd,
    'args': args,
    if (remoteSessionId != null) 'remoteSessionId': remoteSessionId,
    if (modelId != null) 'modelId': modelId,
    if (effortId != null) 'effortId': effortId,
    if (modeId != null) 'modeId': modeId,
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
    return ConversationRecord(
      id: id,
      title: data['title'] as String,
      route: data['route'] as String,
      hostKey: data['hostKey'] as String?,
      agentTitle: data['agentTitle'] as String?,
      protocol: BackendProtocol.parse(data['protocol'] as String?),
      executable: data['executable'] as String?,
      cwd: data['cwd'] as String?,
      args:
          (data['args'] as List?)?.map((e) => e.toString()).toList() ??
          const ['acp'],
      remoteSessionId: data['remoteSessionId'] as String?,
      modelId: data['modelId'] as String?,
      effortId: data['effortId'] as String?,
      modeId: data['modeId'] as String?,
      updatedAtMs: data['updatedAt'] as int?,
      draft: data['draft'] as String? ?? '',
      entries: (data['entries'] as List? ?? const [])
          .map((m) => ChatMessage.fromJson(m as Map<String, dynamic>))
          .toList(),
    );
  }
}

import '../core/errors.dart';
import 'agent_profile.dart';

class ChatMessage {
  final bool isUser;
  String body;
  final int timestampMs;

  ChatMessage(this.isUser, this.body, {int? timestampMs})
    : timestampMs = timestampMs ?? DateTime.now().millisecondsSinceEpoch;

  Map<String, dynamic> toJson() => {
    'user': isUser,
    'body': body,
    'ts': timestampMs,
  };

  factory ChatMessage.fromJson(Map<String, dynamic> data) => ChatMessage(
    data['user'] as bool,
    data['body'] as String,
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
    'updatedAt': updatedAtMs,
    'draft': draft,
    'entries': entries
        .where((m) => m.body.isNotEmpty)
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
      updatedAtMs: data['updatedAt'] as int?,
      draft: data['draft'] as String? ?? '',
      entries: (data['entries'] as List? ?? const [])
          .map((m) => ChatMessage.fromJson(m as Map<String, dynamic>))
          .toList(),
    );
  }
}

sealed class AgentStreamEvent {
  const AgentStreamEvent();
}

class TextDeltaEvent extends AgentStreamEvent {
  final String text;
  const TextDeltaEvent(this.text);
}

class SessionBoundEvent extends AgentStreamEvent {
  final String remoteSessionId;
  const SessionBoundEvent(this.remoteSessionId);
}

class CompletedEvent extends AgentStreamEvent {
  final String stopReason;
  const CompletedEvent(this.stopReason);
}

class FailedEvent extends AgentStreamEvent {
  final LinkIssue issue;
  const FailedEvent(this.issue);
}

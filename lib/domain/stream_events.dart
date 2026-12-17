import '../core/errors.dart';
import 'agent_capabilities.dart';

enum ToolCallStatus { running, completed, failed, cancelled }

class ToolCallState {
  final String id;
  final String verb;
  final String summary;
  final ToolCallStatus status;
  final String? output;
  final int? addedLines;
  final int? removedLines;

  const ToolCallState({
    required this.id,
    required this.verb,
    required this.summary,
    this.status = ToolCallStatus.running,
    this.output,
    this.addedLines,
    this.removedLines,
  });

  ToolCallState copyWith({
    String? verb,
    String? summary,
    ToolCallStatus? status,
    String? output,
    int? addedLines,
    int? removedLines,
  }) => ToolCallState(
    id: id,
    verb: verb ?? this.verb,
    summary: summary ?? this.summary,
    status: status ?? this.status,
    output: output ?? this.output,
    addedLines: addedLines ?? this.addedLines,
    removedLines: removedLines ?? this.removedLines,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'verb': verb,
    'summary': summary,
    'status': status.name,
    if (output != null && output!.isNotEmpty)
      'output': output!.length > 2000 ? output!.substring(0, 2000) : output,
    if (addedLines != null) 'added': addedLines,
    if (removedLines != null) 'removed': removedLines,
  };

  factory ToolCallState.fromJson(Map<String, dynamic> json) => ToolCallState(
    id: json['id'] as String? ?? '',
    verb: json['verb'] as String? ?? 'Tool',
    summary: json['summary'] as String? ?? '',
    status: ToolCallStatus.values.firstWhere(
      (v) => v.name == json['status'],
      orElse: () => ToolCallStatus.completed,
    ),
    output: json['output'] as String?,
    addedLines: json['added'] as int?,
    removedLines: json['removed'] as int?,
  );
}

enum PermissionDecision { deny, allowOnce, allowForChat }

class PendingPermission {
  final String requestId;
  final String title;
  final String commandOrPath;
  final String? reason;
  final String? allowOptionId;
  final String? denyOptionId;

  const PendingPermission({
    required this.requestId,
    required this.title,
    required this.commandOrPath,
    this.reason,
    this.allowOptionId,
    this.denyOptionId,
  });
}

class QuestionChoice {
  final String id;
  final String label;
  final String? description;

  const QuestionChoice({
    required this.id,
    required this.label,
    this.description,
  });
}

class PendingQuestion {
  final String requestId;
  final String prompt;
  final List<QuestionChoice> options;
  final bool multiSelect;

  const PendingQuestion({
    required this.requestId,
    required this.prompt,
    this.options = const [],
    this.multiSelect = false,
  });
}

class PendingPlanReview {
  final String requestId;
  final String title;
  final String planMarkdown;

  const PendingPlanReview({
    required this.requestId,
    required this.title,
    required this.planMarkdown,
  });
}

class FileDiffSummary {
  final String path;
  final int addedLines;
  final int removedLines;
  final String unifiedDiff;
  final bool isNew;

  const FileDiffSummary({
    required this.path,
    required this.addedLines,
    required this.removedLines,
    required this.unifiedDiff,
    this.isNew = false,
  });

  Map<String, dynamic> toJson() => {
    'path': path,
    'added': addedLines,
    'removed': removedLines,
    'diff': unifiedDiff.length > 16000
        ? unifiedDiff.substring(0, 16000)
        : unifiedDiff,
    if (isNew) 'isNew': true,
  };

  factory FileDiffSummary.fromJson(Map<String, dynamic> json) =>
      FileDiffSummary(
        path: json['path'] as String? ?? '',
        addedLines: json['added'] as int? ?? 0,
        removedLines: json['removed'] as int? ?? 0,
        unifiedDiff: json['diff'] as String? ?? '',
        isNew: json['isNew'] == true,
      );
}

sealed class AgentStreamEvent {
  const AgentStreamEvent();
}

class TextDeltaEvent extends AgentStreamEvent {
  final String text;
  const TextDeltaEvent(this.text);
}

class ThinkingDeltaEvent extends AgentStreamEvent {
  final String text;
  const ThinkingDeltaEvent(this.text);
}

class ToolCallUpdateEvent extends AgentStreamEvent {
  final ToolCallState toolCall;
  const ToolCallUpdateEvent(this.toolCall);
}

class PermissionRequestEvent extends AgentStreamEvent {
  final PendingPermission request;
  const PermissionRequestEvent(this.request);
}

class QuestionPromptEvent extends AgentStreamEvent {
  final PendingQuestion question;
  const QuestionPromptEvent(this.question);
}

class PlanReviewEvent extends AgentStreamEvent {
  final PendingPlanReview plan;
  const PlanReviewEvent(this.plan);
}

class CapabilitiesChangedEvent extends AgentStreamEvent {
  final AgentCapabilities capabilities;
  const CapabilitiesChangedEvent(this.capabilities);
}

class TurnDiffSummaryEvent extends AgentStreamEvent {
  final List<FileDiffSummary> diffs;
  const TurnDiffSummaryEvent(this.diffs);
}

class SessionBoundEvent extends AgentStreamEvent {
  final String remoteSessionId;
  const SessionBoundEvent(this.remoteSessionId);
}

class CompletedEvent extends AgentStreamEvent {
  final String stopReason;
  final int? elapsedMs;
  const CompletedEvent(this.stopReason, {this.elapsedMs});
}

class FailedEvent extends AgentStreamEvent {
  final LinkIssue issue;
  final String? detail;
  const FailedEvent(this.issue, {this.detail});
}

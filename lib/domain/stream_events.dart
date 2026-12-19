import 'quota_models.dart';
import 'persistent_session.dart';
import '../core/errors.dart';
import 'agent_capabilities.dart';

enum ToolCallStatus { running, completed, failed, cancelled }

class ToolCallState {
  final String id;
  final String verb;
  final String summary;
  final ToolCallStatus status;
  final String? argsJson;
  final String? output;
  final int? exitCode;
  final int? durationMs;
  final int? addedLines;
  final int? removedLines;

  const ToolCallState({
    required this.id,
    required this.verb,
    required this.summary,
    this.status = ToolCallStatus.running,
    this.argsJson,
    this.output,
    this.exitCode,
    this.durationMs,
    this.addedLines,
    this.removedLines,
  });

  ToolCallState copyWith({
    String? verb,
    String? summary,
    ToolCallStatus? status,
    String? argsJson,
    String? output,
    int? exitCode,
    int? durationMs,
    int? addedLines,
    int? removedLines,
  }) => ToolCallState(
    id: id,
    verb: verb ?? this.verb,
    summary: summary ?? this.summary,
    status: status ?? this.status,
    argsJson: argsJson ?? this.argsJson,
    output: output ?? this.output,
    exitCode: exitCode ?? this.exitCode,
    durationMs: durationMs ?? this.durationMs,
    addedLines: addedLines ?? this.addedLines,
    removedLines: removedLines ?? this.removedLines,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'verb': verb,
    'summary': summary,
    'status': status.name,
    if (argsJson != null && argsJson!.isNotEmpty)
      'args': argsJson!.length > 4000 ? argsJson!.substring(0, 4000) : argsJson,
    if (output != null && output!.isNotEmpty) 'output': output,
    if (exitCode != null) 'exitCode': exitCode,
    if (durationMs != null) 'durationMs': durationMs,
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
    argsJson: json['args'] as String?,
    output: json['output'] as String?,
    exitCode: json['exitCode'] as int?,
    durationMs: json['durationMs'] as int?,
    addedLines: json['added'] as int?,
    removedLines: json['removed'] as int?,
  );
}

class TokenUsageSnapshot {
  final int inputTokens;
  final int outputTokens;
  final int cachedTokens;
  final int? cacheWrite;
  final bool cacheReported, estimated;
  final Map<String, int> breakdown;
  bool get hasCache => cacheReported || cachedTokens > 0;
  String get hitRate =>
      hasCache && inputTokens > 0 && cachedTokens <= inputTokens
      ? '${(cachedTokens * 100 / inputTokens).toStringAsFixed(1)}%'
      : '—';

  final int? contextUsed;
  final int? contextWindow;
  final double? costUsd;

  const TokenUsageSnapshot({
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.cachedTokens = 0,
    this.cacheWrite,
    this.cacheReported = false,
    this.estimated = false,
    this.breakdown = const {},
    this.contextUsed,
    this.contextWindow,
    this.costUsd,
  });

  int get totalTokens => inputTokens + outputTokens;

  double? get contextFraction {
    final used = contextUsed;
    final window = contextWindow;
    if (used == null || window == null || window <= 0) return null;
    return (used / window).clamp(0.0, 1.0);
  }

  static String formatCount(int count) {
    if (count >= 1000000) {
      return '${(count / 1000000).toStringAsFixed(1)}M';
    }
    if (count >= 1000) {
      return '${(count / 1000).toStringAsFixed(1)}K';
    }
    return '$count';
  }

  Map<String, dynamic> toJson() => {
    'in': inputTokens,
    if (costUsd != null) 'usd': costUsd,
    'out': outputTokens,
    if (hasCache) 'cached': cachedTokens,
    if (cacheWrite != null) 'cacheWrite': cacheWrite,
    if (estimated) 'estimated': true,
    if (breakdown.isNotEmpty) 'breakdown': breakdown,
    if (contextUsed != null) 'ctxUsed': contextUsed,
    if (contextWindow != null) 'ctxWindow': contextWindow,
  };

  factory TokenUsageSnapshot.fromJson(Map<String, dynamic> json) =>
      TokenUsageSnapshot(
        inputTokens: (json['in'] as num?)?.toInt() ?? 0,
        outputTokens: (json['out'] as num?)?.toInt() ?? 0,
        cacheReported: json['cached'] != null,
        cacheWrite: json['cacheWrite'] as int?,
        estimated: json['estimated'] == true,
        breakdown: Map<String, int>.from(json['breakdown'] ?? {}),
        cachedTokens: (json['cached'] as num?)?.toInt() ?? 0,
        contextUsed: (json['ctxUsed'] as num?)?.toInt(),
        contextWindow: (json['ctxWindow'] as num?)?.toInt(),
        costUsd: (json['usd'] as num?)?.toDouble(),
      );
}

class AnsweredQuestionRecord {
  final String prompt;
  final List<String> answers;
  final int timestampMs;

  AnsweredQuestionRecord({
    required this.prompt,
    required this.answers,
    int? timestampMs,
  }) : timestampMs = timestampMs ?? DateTime.now().millisecondsSinceEpoch;

  Map<String, dynamic> toJson() => {
    'prompt': prompt,
    'answers': answers,
    'ts': timestampMs,
  };

  factory AnsweredQuestionRecord.fromJson(Map<String, dynamic> json) =>
      AnsweredQuestionRecord(
        prompt: json['prompt'] as String? ?? '',
        answers: (json['answers'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(),
        timestampMs: json['ts'] as int?,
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
  final bool requiresHumanDecision;

  const PendingPermission({
    required this.requestId,
    required this.title,
    required this.commandOrPath,
    this.reason,
    this.allowOptionId,
    this.denyOptionId,
    this.requiresHumanDecision = false,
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
    'diff': unifiedDiff,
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

class AgentQuotaEvent extends AgentStreamEvent {
  final AgentQuotaSnapshot? snapshot;
  const AgentQuotaEvent(this.snapshot);
}

class UsageUpdateEvent extends AgentStreamEvent {
  final TokenUsageSnapshot usage;
  final bool turnTotals;
  const UsageUpdateEvent(this.usage, {this.turnTotals = false});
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

class RemoteSnapshotEvent extends AgentStreamEvent {
  final RemoteSessionSnapshot snapshot;
  const RemoteSnapshotEvent(this.snapshot);
}

class RemoteTurnAcceptedEvent extends AgentStreamEvent {
  final String turnId;
  const RemoteTurnAcceptedEvent(this.turnId);
}

class InteractionResolvedEvent extends AgentStreamEvent {
  final String requestId;
  const InteractionResolvedEvent(this.requestId);
}

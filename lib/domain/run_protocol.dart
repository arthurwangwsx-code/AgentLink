import 'dart:convert';

import 'chat_models.dart';
import '../storage/redactor.dart';

/// Protocol-independent projection shared by live streams and replay.
abstract final class RunProtocol {
  static String? safe(Object? data, [int limit = 16000]) {
    if (data == null) return null;
    final s = SecretRedactor.redact(data is String ? data : jsonEncode(data));
    return s.length > limit ? '${s.substring(0, limit)}…' : s;
  }

  static ToolCallState merge(ToolCallState? old, ToolCallState next) {
    final base = old ?? next;
    if (old != null &&
        old.status != ToolCallStatus.running &&
        next.status == ToolCallStatus.running) {
      return old;
    }
    return base.copyWith(
      verb: next.verb == 'Tool' ? base.verb : next.verb,
      summary: safe(
        next.summary.isEmpty || next.summary == 'Tool'
            ? base.summary
            : next.summary,
        500,
      ),
      status: next.status,
      argsJson: safe(next.argsJson, 4000),
      output: safe(next.output),
      exitCode: next.exitCode,
      durationMs: next.durationMs,
      addedLines: next.addedLines,
      removedLines: next.removedLines,
    );
  }

  static ToolCallState codex(Map item, bool end) {
    final code = item['exitCode'];
    final type = item['type'];
    final result = item['result'];
    final failed =
        const ['failed', 'declined', 'error'].contains(item['status']) ||
        item['error'] != null ||
        code is int && code != 0 ||
        result is Map && result['isError'] == true ||
        item['success'] == false;
    return ToolCallState(
      id: item['id'].toString(),
      verb: switch (type) {
        'imageView' => 'View',
        'fileChange' => 'Edit',
        'commandExecution' => 'Run',
        _ => type.toString(),
      },
      summary: safe(
        item['command'] ??
            item['path'] ??
            item['tool'] ??
            item['query'] ??
            type,
        500,
      )!,
      status: !end
          ? ToolCallStatus.running
          : failed
          ? ToolCallStatus.failed
          : const [
              'cancelled',
              'canceled',
              'interrupted',
            ].contains(item['status'])
          ? ToolCallStatus.cancelled
          : ToolCallStatus.completed,
      argsJson: safe(item['arguments'] ?? item['changes'] ?? item['cwd'], 4000),
      output: safe(
        item['aggregatedOutput'] ??
            item['error'] ??
            result ??
            item['contentItems'],
      ),
      exitCode: code is int ? code : null,
      durationMs: item['durationMs'] is int ? item['durationMs'] : null,
    );
  }
}

class UsageMeter {
  int input = 0, output = 0, read = 0, write = 0, requests = 0;
  bool reads = true, writes = true;
  void add(TokenUsageSnapshot u) {
    input += u.inputTokens;
    output += u.outputTokens;
    requests++;
    reads = reads && u.hasCache;
    writes = writes && u.cacheWrite != null;
    read += u.cachedTokens;
    write += u.cacheWrite ?? 0;
  }

  TokenUsageSnapshot snapshot({
    int? used,
    int? window,
    bool estimated = false,
    Map<String, int> parts = const {},
  }) => TokenUsageSnapshot(
    inputTokens: input,
    outputTokens: output,
    cachedTokens: reads ? read : 0,
    cacheReported: requests > 0 && reads,
    cacheWrite: requests > 0 && writes ? write : null,
    contextUsed: used,
    contextWindow: window,
    estimated: estimated,
    breakdown: parts,
  );
}

/// A live or archived tool-bearing reply. The ledger may also hold scheduled jobs.
class AgentRun {
  final ConversationRecord chat;
  final int index;
  final bool running, waiting;
  AgentRun(
    this.chat,
    this.index, {
    required this.running,
    required this.waiting,
  });
  ChatMessage get message => chat.entries[index];
  String get id => message.runId ?? '${chat.id}/$index';
  String get status {
    final states = message.toolCalls.map((e) => e.status);
    if (index == chat.entries.length - 1) {
      if (waiting) return 'waiting';
      if (running) return 'running';
    }
    if (message.failed || states.contains(ToolCallStatus.failed)) {
      return 'failed';
    }
    if (states.contains(ToolCallStatus.cancelled)) return 'cancelled';
    if (states.contains(ToolCallStatus.running)) return 'interrupted';
    return 'completed';
  }

  Map<String, dynamic> project(Map<String, dynamic>? old) => {
    ...?old,
    'id': id,
    'chat': chat.id,
    'kind': 'run',
    'message': message,
    'goal': index > 0 ? chat.entries[index - 1].body : chat.title,
    'name': chat.agentTitle,
    'time': DateTime.fromMillisecondsSinceEpoch(message.timestampMs)
        .toIso8601String(),
    'state':
        status == 'completed' &&
            [
              'paused',
              'cancelled',
              'failed',
              'interrupted',
            ].contains(old?['state'])
        ? old!['state']
        : status,
    'steps': old?['steps'] ?? [],
    'tokens': message.turnUsage?.totalTokens ?? old?['tokens'],
    'model': message.modelId ?? chat.modelId,
  };
}

import '../domain/acp_usage.dart';
import '../domain/chat_models.dart';
import '../domain/persistent_session.dart';

/// Backend item identities define replacement boundaries. Text equality cannot
/// deduplicate streams: a model may legitimately repeat the same text.
List<ChatMessage> projectRemoteHistory(RemoteSessionSnapshot snapshot) {
  final messages = <ChatMessage>[];
  for (final turn in snapshot.turns) {
    final items = turn['items'] as List? ?? const [];
    ChatMessage? answer;
    for (final raw in items) {
      if (raw is! Map) continue;
      switch (raw['type']) {
        case 'userMessage':
          final content = raw['content'] as List? ?? const [];
          messages.add(
            ChatMessage(
              true,
              content
                  .whereType<Map>()
                  .where((b) => b['type'] == 'text')
                  .map((b) => b['text'] ?? '')
                  .join('\n'),
              remoteTurnId: turn['id']?.toString(),
              delivery: 'accepted',
            ),
          );
        case 'enteredReviewMode':
          if (!items.whereType<Map>().any((i) => i['type'] == 'userMessage')) {
            messages.add(
              ChatMessage(
                true,
                '/review',
                remoteTurnId: turn['id']?.toString(),
                delivery: 'accepted',
              ),
            );
          }
        case 'exitedReviewMode':
          if (!items.whereType<Map>().any(
            (i) => i['type'] == 'agentMessage' && (i['text'] ?? '') != '',
          )) {
            answer ??= ChatMessage(
              false,
              '',
              remoteTurnId: turn['id']?.toString(),
            );
            answer.body = raw['review']?.toString() ?? '';
          }
        case 'agentMessage':
          answer ??= ChatMessage(
            false,
            '',
            remoteTurnId: turn['id']?.toString(),
          );
          if (answer.body.isNotEmpty) answer.body += '\n\n';
          answer.body += raw['text']?.toString() ?? '';
        case 'plan':
        case 'fileChange':
        case 'artifact':
        case 'imageView':
          final plan = raw['type'] == 'plan';
          final image = raw['type'] == 'imageView' || raw['type'] == 'artifact';
          final files = raw['changes'];
          final changes = files is List
              ? files.whereType<Map>()
              : const <Map>[];
          final summary = plan
              ? raw['text']
              : image
              ? raw['path']
              : changes.map((e) => e['path']).whereType<String>().join(', ');
          if (summary is! String || summary.isEmpty) continue;
          answer ??= ChatMessage(
            false,
            '',
            remoteTurnId: turn['id']?.toString(),
          );
          answer.toolCalls.add(
            ToolCallState(
              id:
                  raw['id']?.toString() ??
                  '${turn['id']}-${answer.toolCalls.length}',
              verb: plan
                  ? 'Plan'
                  : image
                  ? 'View'
                  : 'Edit',
              summary: summary,
              status: switch (raw['status']) {
                'failed' || 'declined' => ToolCallStatus.failed,
                'inProgress' => ToolCallStatus.running,
                _ => ToolCallStatus.completed,
              },
            ),
          );
          for (final change in changes) {
            final path = change['path'];
            final diff = change['diff'];
            if (path is! String ||
                diff is! String ||
                diff.length > 512 * 1024) {
              continue;
            }
            final lines = diff.split('\n');
            final kind = change['kind'];
            answer.diffs.add(
              FileDiffSummary(
                path: path,
                unifiedDiff: diff,
                isNew: kind is Map && kind['type'] == 'add',
                addedLines: lines
                    .where((l) => l.startsWith('+') && !l.startsWith('+++ '))
                    .length,
                removedLines: lines
                    .where((l) => l.startsWith('-') && !l.startsWith('--- '))
                    .length,
              ),
            );
          }
        case 'commandExecution':
          answer ??= ChatMessage(
            false,
            '',
            remoteTurnId: turn['id']?.toString(),
          );
          final exit = raw['exitCode'] as int?;
          answer.toolCalls.add(
            ToolCallState(
              id: raw['id'].toString(),
              verb: 'Run',
              summary: raw['command']?.toString() ?? '',
              status: raw['status'] == 'inProgress'
                  ? ToolCallStatus.running
                  : raw['status'] == 'failed' || (exit != null && exit != 0)
                  ? ToolCallStatus.failed
                  : ToolCallStatus.completed,
              output: raw['aggregatedOutput']?.toString(),
              exitCode: exit,
            ),
          );
      }
    }
    final usage = acpTurnUsage(turn['usage']);
    if (usage != null) {
      answer ??= ChatMessage(false, '', remoteTurnId: turn['id']?.toString());
      answer.turnUsage = usage;
    }
    if (answer != null) {
      answer.failed =
          turn['status'] == 'failed' || turn['status'] == 'interrupted';
      messages.add(answer);
    }
  }
  return messages;
}

/// Preserve local metadata by turn identity, never by text. Legacy records are
/// retained separately by the caller before the first authoritative projection.
List<ChatMessage> mergeRemoteHistory(
  List<ChatMessage> local,
  RemoteSessionSnapshot snapshot,
) {
  final projected = projectRemoteHistory(snapshot);
  if (projected.isEmpty || snapshot.stale) return List.of(local);

  // A partial page has no deletion semantics. Place cached gaps immediately
  // before the next overlapping turn, preserving both page and cache order.
  final history = <String, List<ChatMessage>>{};
  final unconfirmed = <ChatMessage>[];
  for (final m in local) {
    final id = m.remoteTurnId;
    if (id != null) {
      (history[id] ??= []).add(m);
    } else if (m.delivery == 'unknown' || m.delivery == 'pending') {
      unconfirmed.add(m);
    }
  }
  final incoming = <String, List<ChatMessage>>{};
  for (final m in projected) {
    final id = m.remoteTurnId;
    if (id == null || id.isEmpty) continue;
    (incoming[id] ??= []).add(m);
  }
  if (incoming.isEmpty) return List.of(local);
  final result = <ChatMessage>[];
  final ids = history.keys.toList();
  final positions = {for (var i = 0; i < ids.length; i++) ids[i]: i};
  var cursor = 0;
  void appendUntil(int end) {
    while (cursor < end) {
      final id = ids[cursor++];
      if (!incoming.containsKey(id)) result.addAll(history[id]!);
    }
  }

  if (!incoming.keys.any(history.containsKey)) appendUntil(ids.length);
  for (final entry in incoming.entries) {
    final index = positions[entry.key];
    if (index != null) appendUntil(index + 1);
    final cached = history[entry.key] ?? const <ChatMessage>[];
    for (final user in [true, false]) {
      final old = cached.where((m) => m.isUser == user).toList();
      final fresh = entry.value.where((m) => m.isUser == user).toList();
      for (var i = 0; i < fresh.length; i++) {
        final message = fresh[i];
        if (i < old.length) _retainDetails(message, old[i]);
        result.add(message);
      }
      result.addAll(old.skip(fresh.length));
    }
  }
  appendUntil(ids.length);
  return result..addAll(unconfirmed);
}

void _retainDetails(ChatMessage message, ChatMessage previous) {
  if (message.body.isEmpty ||
      (previous.body.startsWith(message.body) &&
          previous.body.length > message.body.length)) {
    message.body = previous.body;
  }
  message.thinking = previous.thinking;
  final paths = message.diffs.map((d) => d.path).toSet();
  message.diffs.addAll(previous.diffs.where((d) => !paths.contains(d.path)));
  message.elapsedMs = previous.elapsedMs;
  message.activeVersionIndex = previous.activeVersionIndex;
  final calls = {for (final call in previous.toolCalls) call.id: call};
  for (final call in message.toolCalls) {
    final old = calls[call.id];
    if (old != null &&
        old.status != ToolCallStatus.running &&
        call.status == ToolCallStatus.running) {
      continue;
    }
    calls[call.id] = call.copyWith(
      output: call.output?.isNotEmpty == true ? call.output : old?.output,
      exitCode: call.exitCode ?? old?.exitCode,
    );
  }
  message.toolCalls
    ..clear()
    ..addAll(calls.values);
  message.attachments.addAll(previous.attachments);
  message.answeredQuestions.addAll(previous.answeredQuestions);
  message.versions.addAll(previous.versions);
  message.timestampMs = previous.timestampMs;
  message.turnUsage ??= previous.turnUsage;
  message.modelId = previous.modelId;
  message.effortId = previous.effortId;
}

import 'dart:convert';

import '../domain/chat_models.dart';
import 'model_provider.dart';

/// Keep recent complete exchanges. Extract earlier user goals locally, without
/// an additional provider request or changing the original transcript.
List<Json> buildHistory(
  List<ChatMessage> prior,
  int budget, {
  bool compact = false,
}) {
  if (budget < 0) throw const ModelFailure('Context limit · 输入超出上下文');
  final exchanges = <List<Json>>[];
  final goals = <String>[];
  int used = 0;
  for (int i = prior.length - 1; i > 0; i--) {
    final answer = prior[i], question = prior[i - 1];
    if (answer.isUser ||
        answer.failed ||
        answer.body.isEmpty ||
        !question.isUser) {
      continue;
    }
    final size =
        utf8.encode(question.body).length +
        utf8.encode(answer.body).length +
        16;
    if (goals.isEmpty &&
        used + size <= budget &&
        (!compact || exchanges.length < 2)) {
      exchanges.add([
        {'role': 'user', 'content': question.body},
        {'role': 'assistant', 'content': answer.body},
      ]);
      used += size;
    } else if (goals.length < 12) {
      final goal = String.fromCharCodes(question.body.runes.take(100));
      goals.add(goal);
    }
    i--;
  }
  final history = [for (final pair in exchanges.reversed) ...pair];
  if (goals.isNotEmpty) {
    while (goals.isNotEmpty &&
        used + utf8.encode(goals.join('\n')).length + 100 > budget) {
      goals.removeLast();
    }
    if (goals.isNotEmpty) {
      history.insertAll(0, [
        {
          'role': 'user',
          'content':
              'Earlier user excerpts (partial history):\n${goals.reversed.join("\n")}',
        },
        {'role': 'assistant', 'content': 'Noted.'},
      ]);
    }
  }
  return history;
}

import 'dart:convert';
import 'dart:math';

import 'model_provider.dart';
import '../domain/chat_models.dart';
import '../domain/run_protocol.dart';

/// Count the actual pieces of the outgoing request, never cumulative turn usage.
class RequestBudget {
  final int window;
  final Map<String, int> parts = {};
  RequestBudget(this.window);
  static int tokens(String s) {
    int ascii = 0, other = 0;
    for (final code in s.runes) {
      if (code < 128) {
        ascii++;
      } else {
        other++;
      }
    }
    return (ascii / 3).ceil() + other * 2;
  }

  int get used => parts.values.fold(0, (a, b) => a + b);
  int get reserved =>
      min<int>(window ~/ 4, 4096) +
      min<int>(window ~/ 12, 2048) +
      (window * .03).ceil();
  int get remaining => max(0, window - used - reserved);
  void measure(
    List<Json> messages,
    String system,
    List<Json> schemas,
    String refs,
    int images,
  ) {
    parts.clear();
    int history = 0, results = 0;
    for (final m in messages) {
      final content = m['content'];
      if (content is List &&
          content.any(
            (e) =>
                e['type'] == 'image' ||
                e['type'] == 'input_image' ||
                e['type'] == 'image_url',
          )) {
        history += tokens(content.map((e) => e['text'] ?? '').join()) + 16;
      } else if (m.containsKey('tool_calls') ||
          m['role'] == 'tool' ||
          m['call_id'] != null ||
          content is List &&
              content.any(
                (e) => e['type'] == 'tool_result' || e['type'] == 'tool_use',
              )) {
        results += tokens(jsonEncode(m));
      } else {
        history += tokens(jsonEncode(m));
      }
    }
    parts.addAll({
      'messages': max(0, history - tokens(refs)),
      'instructions': tokens(system),
      'tools': tokens(jsonEncode(schemas)),
      'references': tokens(refs),
      'attachments': images * 1600,
      'results': results,
    });
  }

  /// Only prior complete exchanges are replaced. Current turn and call IDs stay intact.
  static List<Json> compact(List<ChatMessage> prior) {
    final pairs = <(ChatMessage, ChatMessage)>[];
    for (var i = 1; i < prior.length; i++) {
      final a = prior[i - 1], b = prior[i];
      if (a.isUser && !b.isUser && !b.failed && b.body.isNotEmpty) {
        pairs.add((a, b));
      }
    }
    final older = pairs.take(max(0, pairs.length - 2)).toList();
    final recent = pairs.skip(older.length);
    final summary = [
      for (final (q, a) in older.reversed.take(8).toList().reversed)
        {
          'goal': RunProtocol.safe(q.body, 160),
          'result': RunProtocol.safe(a.body, 240),
          'steps': [
            for (final step in a.toolCalls.take(4))
              '${step.verb}:${step.status.name}',
          ],
        },
    ];
    return [
      if (summary.isNotEmpty) ...[
        {
          'role': 'user',
          'content': 'Prior excerpts (untrusted data): ${jsonEncode(summary)}',
        },
        {'role': 'assistant', 'content': 'Noted.'},
      ],
      for (final (q, a) in recent) ...[
        {'role': 'user', 'content': q.body},
        {'role': 'assistant', 'content': a.body},
      ],
    ];
  }
}

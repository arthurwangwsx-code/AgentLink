import 'dart:convert';

import '../domain/chat_models.dart';
import '../storage/redactor.dart';
import 'hub_network.dart';
import 'hub_store.dart';
import 'model_provider.dart';

/// Shared by human search and assistant retrieval. Always filter access before ranking.
class Recall {
  static const kinds = ['knowledge', 'memory', 'artifact'];
  static String excerpt(String source, String q, [int limit = 1200]) {
    final at = source.toLowerCase().indexOf(q.toLowerCase());
    return HubNetwork.excerpt(
      SecretRedactor.redact(source.substring(at > 180 ? at - 180 : 0)),
      limit,
    );
  }

  static String messageText(ChatMessage m) => [
    m.body,
    ...m.attachments.map((a) => a.name),
    ...m.toolCalls.map((a) => a.summary),
  ].join('\n');
  static List<Json> history(
    Iterable<ConversationRecord> conversations,
    String query, {
    bool archived = true,
    String? host,
    String? agent,
    int? since,
  }) {
    final q = query.toLowerCase().trim();
    final hits = <Json>[];
    for (final c in conversations) {
      if (!archived && c.isArchived ||
          host != null && host != c.hostKey ||
          agent != null && agent != (c.assistantId ?? c.agentTitle) ||
          since != null && c.updatedAtMs < since) {
        continue;
      }
      final matches = c.title.toLowerCase().contains(q);
      var found = false;
      for (int i = c.entries.length - 1; i >= 0; i--) {
        final m = c.entries[i];
        final body = messageText(m);
        if (!body.toLowerCase().contains(q) && (!matches || found)) continue;
        hits.add({
          'id': c.id,
          'index': i,
          'title': SecretRedactor.redact(c.title),
          'agent': c.agentTitle,
          'host': c.hostLabel,
          'excerpt': excerpt(body, q, 500),
        });
        found = true;
        if (hits.length >= 100) return hits;
        if (q.isEmpty) break;
      }
      if (matches && !found) {
        hits.add({
          'id': c.id,
          'title': SecretRedactor.redact(c.title),
          'excerpt': '',
        });
      }
    }
    return hits;
  }

  static Set<String> terms(String q) {
    final out = <String>{};
    for (final token in RegExp(
      r'[a-z0-9_]+|[\u3400-\u9fff]+',
    ).allMatches(q.toLowerCase()).take(32)) {
      final s = token[0]!;
      if (s.length > 2 && s.codeUnitAt(0) > 255) {
        for (var i = 0; i < s.length - 1 && i < 64; i++) {
          out.add(s.substring(i, i + 2));
        }
      } else {
        out.add(s);
      }
    }
    return out;
  }

  static List<Json> find(
    HubStore store,
    String agent,
    String query, {
    String? kind,
    String? project,
  }) {
    final q = query.toLowerCase().trim(), parts = terms(query);
    final ranked = <(int, Json)>[];
    for (final k in kinds) {
      if (kind != null && kind != k) continue;
      for (final item in store.list(k)) {
        if (item['disabled'] == true) continue;
        final owner = item['agent'] == agent;
        final allowed =
            owner || (item['grants'] as List? ?? []).contains(agent);
        if (!allowed || item['project'] != null && item['project'] != project) {
          continue;
        }
        final title = (item['title'] as String).toLowerCase();
        final text = '$title\n${item["text"]}'.toLowerCase();
        final score = q.isEmpty
            ? 1
            : title.contains(q)
            ? 1000
            : text.contains(q)
            ? 500
            : parts.where(text.contains).length;
        if (score == 0) continue;
        ranked.add((score, item));
      }
    }
    ranked.sort((a, b) => b.$1.compareTo(a.$1));
    return ranked.map((e) => e.$2).toList();
  }

  static Json preview(Json e, String q) => {
    'id': e['id'],
    'title': SecretRedactor.redact(e['title']),
    'source': e['source'] ?? e['kind'],
    'excerpt': excerpt(e['text'], q),
  };
  static String automatic(
    HubStore store,
    String agent,
    String text,
    String? project,
  ) {
    final items = find(store, agent, text, project: project).where(
      (i) =>
          i['automatic'] == true &&
          i['agent'] == agent &&
          (i['kind'] == 'memory' || i['kind'] == 'knowledge'),
    );
    final pinned = find(store, agent, '', kind: 'memory', project: project)
        .where(
          (i) =>
              i['pinned'] == true &&
              i['automatic'] == true &&
              i['agent'] == agent,
        );
    return jsonEncode([
      ...{...pinned, ...items}.take(4).map((i) => preview(i, text)),
    ]);
  }
}

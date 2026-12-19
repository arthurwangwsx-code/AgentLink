import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../transport/http_ws/gateway_transport.dart';
import '../domain/stream_events.dart';

typedef Json = Map<String, dynamic>;

class ModelFailure implements Exception {
  final String message;
  const ModelFailure(this.message);
}

class FunctionCall {
  String id = '', name = '', arguments = '';
  Json? initial;
  Json get args =>
      arguments.isEmpty ? initial ?? {} : jsonDecode(arguments) as Json;
  Json get openAI => {
    'id': id,
    'type': 'function',
    'function': {'name': name, 'arguments': jsonEncode(args)},
  };
}

class ModelProvider {
  final http.Client client;
  final ModelChannelProfile channel;
  final String key;
  bool get claude => channel.protocol == GatewayProtocol.anthropicMessages;
  bool get responses => channel.protocol == GatewayProtocol.responses;
  ModelProvider(this.channel, this.key, this.client);
  Future<List<FunctionCall>> complete(
    List<Json> history,
    String system,
    String model,
    List<Json> tools,
    void Function(String) text,
    void Function(AgentStreamEvent) event,
  ) async {
    final endpoint = channel.endpoint(
      claude
          ? 'messages'
          : responses
          ? 'responses'
          : 'chat/completions',
      key,
    );
    final req = http.Request('POST', endpoint)
      ..followRedirects = false
      ..headers.addAll({
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
        ...channel.headers(key),
      })
      ..body = jsonEncode({
        'model': model,
        'stream': true,
        if (!responses && !claude && endpoint.host == 'api.openai.com')
          'stream_options': {'include_usage': true},
        if (claude) ...{
          'max_tokens': 4096,
          'system': channel.explicitCache
              ? [
                  {
                    'type': 'text',
                    'text': system,
                    'cache_control': {'type': 'ephemeral'},
                  },
                ]
              : system,
          'messages': history,
        } else if (responses) ...{
          'store': false,
          if (channel.explicitCache) 'prompt_cache_retention': '24h',
          'instructions': system,
          'input': history,
        } else
          'messages': [
            {'role': 'system', 'content': system},
            ...history,
          ],
        if (tools.isNotEmpty)
          'tools': [
            for (final t in tools)
              if (claude)
                {
                  'name': t['name'],
                  'description': t['description'],
                  'input_schema': t['parameters'],
                }
              else if (responses)
                {'type': 'function', ...t}
              else
                {'type': 'function', 'function': t},
          ],
      });
    final response = await client
        .send(req)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw ModelFailure('HTTP ${response.statusCode}');
    }
    final calls = <int, FunctionCall>{};
    final output = StringBuffer();
    bool done = false;
    int bytes = 0, input = 0, generated = 0;
    int? cached, written;
    void emit(String? s) {
      if (s != null && s.isNotEmpty) {
        output.write(s);
        text(s);
      }
    }

    await for (final line
        in response.stream
            .timeout(const Duration(seconds: 90))
            .map((chunk) {
              bytes += chunk.length;
              if (bytes > 8 << 20) throw const FormatException();
              return chunk;
            })
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      if (data.isEmpty) continue;
      if (data == '[DONE]') {
        done = true;
        break;
      }
      final o = jsonDecode(data) as Json;
      final type = o['type'];
      if (o['error'] != null ||
          type == 'response.failed' ||
          type == 'response.incomplete') {
        throw const ModelFailure('Model request failed');
      }
      final usage =
          o['usage'] ?? o['message']?['usage'] ?? o['response']?['usage'];
      if (usage is Map) {
        final details =
            usage['input_tokens_details'] ?? usage['prompt_tokens_details'];
        final read = claude
            ? usage['cache_read_input_tokens']
            : details is Map
            ? details['cached_tokens']
            : null;
        final write = claude
            ? usage['cache_creation_input_tokens']
            : details is Map
            ? details['cache_write_tokens']
            : null;
        if (read is int && read >= 0) cached = read;
        if (write is int && write >= 0) written = write;
        input = usage['input_tokens'] ?? usage['prompt_tokens'] ?? input;
        generated =
            usage['output_tokens'] ?? usage['completion_tokens'] ?? generated;
      }
      if (claude) {
        final idx = o['index'] as int? ?? 0;
        final block = o['content_block'];
        if (block?['type'] == 'tool_use') {
          calls[idx] = FunctionCall()
            ..name = block['name']
            ..id = block['id']
            ..initial = block['input'];
        }
        final d = o['delta'];
        if (d?['type'] == 'input_json_delta') {
          calls[idx]!.arguments += d['partial_json'] as String;
        }
        if (d?['type'] == 'text_delta') emit(d['text']);
        if (d?['type'] == 'thinking_delta') {
          event(ThinkingDeltaEvent(d['thinking']));
        }
        if (type == 'message_stop') {
          done = true;
          break;
        }
      } else if (responses) {
        if (type == 'response.output_text.delta') emit(o['delta']);
        if (type == 'response.completed') {
          for (final item in o['response']['output'] as List) {
            if (item['type'] == 'function_call') {
              calls[calls.length] = FunctionCall()
                ..id = item['call_id']
                ..name = item['name']
                ..arguments = item['arguments'];
            }
            history.add(item as Json);
          }
          done = true;
          break;
        }
      } else {
        for (final choice in o['choices'] ?? []) {
          if ((choice['index'] ?? 0) != 0) continue;
          final d = choice['delta'];
          emit(d?['content']);
          if (d?['reasoning_content'] case final String reasoning) {
            event(ThinkingDeltaEvent(reasoning));
          }
          for (final t in d?['tool_calls'] ?? []) {
            final c = calls.putIfAbsent(t['index'] ?? 0, FunctionCall.new);
            c.id += t['id'] as String? ?? '';
            c.name += t['function']?['name'] as String? ?? '';
            c.arguments += t['function']?['arguments'] as String? ?? '';
          }
        }
      }
    }
    if (!done || output.isEmpty && calls.isEmpty) {
      throw const ModelFailure('Incomplete model response');
    }
    if (claude) input += (cached ?? 0) + (written ?? 0);
    if (input + generated > 0) {
      event(
        UsageUpdateEvent(
          TokenUsageSnapshot(
            inputTokens: input,
            cacheReported: cached != null && cached <= input,
            cachedTokens: cached != null && cached <= input ? cached : 0,
            cacheWrite: written,
            outputTokens: generated,
            contextWindow: channel.contextWindow,
          ),
        ),
      );
    }
    final result = calls.values.toList();
    if (result.any((c) => c.id.isEmpty || c.name.isEmpty) ||
        result.map((c) => c.id).toSet().length != result.length) {
      throw const FormatException();
    }
    if (result.isNotEmpty && !responses) {
      history.add({
        'role': 'assistant',
        if (claude)
          'content': [
            if (output.isNotEmpty) {'type': 'text', 'text': output.toString()},
            for (final c in result)
              {'type': 'tool_use', 'id': c.id, 'name': c.name, 'input': c.args},
          ]
        else ...{
          'content': output.toString(),
          'tool_calls': [for (final c in result) c.openAI],
        },
      });
    }
    return result;
  }

  void results(List<Json> history, Map<FunctionCall, String> values) {
    if (claude) {
      history.add({
        'role': 'user',
        'content': [
          for (final e in values.entries)
            {
              'type': 'tool_result',
              'tool_use_id': e.key.id,
              'content': e.value,
            },
        ],
      });
      return;
    }
    for (final e in values.entries) {
      history.add(
        responses
            ? {
                'type': 'function_call_output',
                'call_id': e.key.id,
                'output': e.value,
              }
            : {'role': 'tool', 'tool_call_id': e.key.id, 'content': e.value},
      );
    }
  }
}

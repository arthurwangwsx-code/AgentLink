import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

enum GatewayProtocol {
  responses('responses'),
  openAiChat('openai_chat'),
  anthropicMessages('anthropic_messages'),
  openClawWs('openclaw_ws');

  final String wireName;
  const GatewayProtocol(this.wireName);

  static GatewayProtocol parse(String? raw) {
    for (final v in values) {
      if (v.wireName == raw) return v;
    }
    throw const FormatException('Unknown protocol');
  }
}

class ModelChannelProfile {
  final String id;
  final String name;
  final GatewayProtocol protocol;
  final String baseUrl;
  final List<String> modelIds;
  final int contextWindow;
  final bool explicitCache;
  final bool supportsVision;
  final bool supportsReasoning;
  final bool bearer;
  final int revision;

  const ModelChannelProfile({
    required this.id,
    required this.name,
    required this.protocol,
    required this.baseUrl,
    this.modelIds = const [],
    this.contextWindow = 128000,
    this.explicitCache = false,
    this.supportsVision = true,
    this.supportsReasoning = false,
    this.bearer = false,
    this.revision = 0,
  });

  Uri endpoint(String path, String key) {
    final uri = Uri.parse('$normalizedBaseUrl/$path');
    final h = uri.host;
    final local =
        RegExp(r'^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|127\.)')
                .hasMatch(h) &&
            RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(h) ||
        h == 'localhost' ||
        h == '::1' ||
        h.endsWith('.local');
    if (protocol == GatewayProtocol.openClawWs ||
        h.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !(uri.scheme == 'https' ||
            uri.scheme == 'http' && local && key.isEmpty)) {
      throw const FormatException(
        'Use HTTPS or a private LAN URL without credentials',
      );
    }
    return uri;
  }

  Map<String, String> headers(String key) => {
    if (protocol == GatewayProtocol.anthropicMessages) ...{
      'anthropic-version': '2023-06-01',
      if (key.isNotEmpty && bearer)
        'Authorization': 'Bearer $key'
      else if (key.isNotEmpty)
        'x-api-key': key,
    } else if (key.isNotEmpty)
      'Authorization': 'Bearer $key',
  };

  String get normalizedBaseUrl => baseUrl.trim().replaceAll(RegExp(r'/+$'), '');

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'protocol': protocol.wireName,
    'baseUrl': baseUrl,
    'models': modelIds,
    'contextWindow': contextWindow,
    if (explicitCache) 'explicitCache': true,
    'vision': supportsVision,
    'reasoning': supportsReasoning,
    if (bearer) 'bearer': true,
    if (revision != 0) 'revision': revision,
  };

  factory ModelChannelProfile.fromJson(Map<String, dynamic> json) =>
      ModelChannelProfile(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        protocol: GatewayProtocol.parse(json['protocol'] as String?),
        baseUrl: json['baseUrl'] as String? ?? '',
        modelIds: (json['models'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(),
        contextWindow: (json['contextWindow'] as num?)?.toInt() ?? 128000,
        explicitCache: json['explicitCache'] == true,
        supportsVision: json['vision'] != false,
        supportsReasoning: json['reasoning'] == true,
        bearer: json['bearer'] == true,
        revision: json['revision'] as int? ?? 0,
      );
}

/// Non-SSH direct HTTP SSE client supporting OpenAI Chat Completions and
/// Anthropic Messages APIs, plus live `/models` discovery.
class DirectGatewayClient {
  final http.Client _http;

  DirectGatewayClient({http.Client? client}) : _http = client ?? http.Client();

  Future<List<String>> fetchModels({
    required ModelChannelProfile channel,
    required String apiKey,
  }) async {
    final req = http.Request('GET', channel.endpoint('models', apiKey))
      ..followRedirects = false
      ..headers.addAll(channel.headers(apiKey));
    final resp = await _http
        .send(req)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException('HTTP ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body);
    if (decoded is Map<String, dynamic> && decoded['data'] is List) {
      return (decoded['data'] as List)
          .whereType<Map<String, dynamic>>()
          .map((m) => m['id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toList();
    }
    return const [];
  }

  /// Parses a single OpenAI or Anthropic SSE `data: ...` payload line into
  /// `(textDelta, thinkingDelta)`.
  static ({String text, String thinking}) parseSseEventLine(
    String line, {
    required GatewayProtocol protocol,
  }) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('data:')) return (text: '', thinking: '');
    final payload = trimmed.substring(5).trim();
    if (payload.isEmpty || payload == '[DONE]') {
      return (text: '', thinking: '');
    }
    try {
      final obj = jsonDecode(payload);
      if (obj is! Map<String, dynamic>) return (text: '', thinking: '');
      if (protocol == GatewayProtocol.anthropicMessages) {
        final delta = obj['delta'];
        if (delta is Map<String, dynamic>) {
          final type = delta['type']?.toString() ?? '';
          if (type == 'thinking_delta') {
            return (text: '', thinking: delta['thinking']?.toString() ?? '');
          }
          if (type == 'text_delta') {
            return (text: delta['text']?.toString() ?? '', thinking: '');
          }
        }
        return (text: '', thinking: '');
      }
      final choices = obj['choices'];
      if (choices is List && choices.isNotEmpty) {
        final first = choices.first;
        if (first is Map<String, dynamic>) {
          final delta = first['delta'];
          if (delta is Map<String, dynamic>) {
            return (
              text: delta['content']?.toString() ?? '',
              thinking: delta['reasoning_content']?.toString() ?? '',
            );
          }
        }
      }
    } catch (_) {}
    return (text: '', thinking: '');
  }

  Future<void> streamChat({
    required ModelChannelProfile channel,
    required String apiKey,
    required String modelId,
    required List<Map<String, String>> messages,
    required void Function(String delta) onTextDelta,
    void Function(String thinking)? onThinkingDelta,
  }) async {
    final isAnthropic = channel.protocol == GatewayProtocol.anthropicMessages;
    final req =
        http.Request(
            'POST',
            channel.endpoint(
              isAnthropic ? 'messages' : 'chat/completions',
              apiKey,
            ),
          )
          ..followRedirects = false
          ..headers['Content-Type'] = 'application/json'
          ..headers['Accept'] = 'text/event-stream';
    if (isAnthropic) {
      req.headers['x-api-key'] = apiKey;
      req.headers['anthropic-version'] = '2023-06-01';
      req.body = jsonEncode({
        'model': modelId,
        'max_tokens': 8192,
        'stream': true,
        'messages': messages,
      });
    } else {
      req.headers['Authorization'] = 'Bearer $apiKey';
      req.body = jsonEncode({
        'model': modelId,
        'stream': true,
        'messages': messages,
      });
    }

    final response = await _http.send(req);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    await for (final line
        in response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      final parsed = parseSseEventLine(line, protocol: channel.protocol);
      if (parsed.thinking.isNotEmpty) onThinkingDelta?.call(parsed.thinking);
      if (parsed.text.isNotEmpty) onTextDelta(parsed.text);
    }
  }

  void dispose() => _http.close();
}

class HttpException implements Exception {
  final String message;
  const HttpException(this.message);
  @override
  String toString() => 'HttpException: $message';
}

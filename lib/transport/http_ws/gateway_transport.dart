import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

enum GatewayProtocol {
  openAiChat('openai_chat'),
  anthropicMessages('anthropic_messages'),
  openClawWs('openclaw_ws');

  final String wireName;
  const GatewayProtocol(this.wireName);

  static GatewayProtocol parse(String? raw) {
    for (final v in values) {
      if (v.wireName == raw) return v;
    }
    return GatewayProtocol.openAiChat;
  }
}

class ModelChannelProfile {
  final String id;
  final String name;
  final GatewayProtocol protocol;
  final String baseUrl;
  final List<String> modelIds;
  final int contextWindow;
  final bool supportsVision;
  final bool supportsReasoning;

  const ModelChannelProfile({
    required this.id,
    required this.name,
    required this.protocol,
    required this.baseUrl,
    this.modelIds = const [],
    this.contextWindow = 128000,
    this.supportsVision = true,
    this.supportsReasoning = false,
  });

  String get normalizedBaseUrl => baseUrl.trim().replaceAll(RegExp(r'/+$'), '');

  static bool isValidBaseUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'protocol': protocol.wireName,
    'baseUrl': baseUrl,
    'models': modelIds,
    'contextWindow': contextWindow,
    'vision': supportsVision,
    'reasoning': supportsReasoning,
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
        supportsVision: json['vision'] != false,
        supportsReasoning: json['reasoning'] == true,
      );
}

/// Non-SSH direct HTTP SSE client supporting OpenAI Chat Completions and
/// Anthropic Messages APIs, plus live `/models` discovery.
class DirectGatewayClient {
  final http.Client _http;

  DirectGatewayClient({http.Client? client}) : _http = client ?? http.Client();

  Uri _endpoint(ModelChannelProfile channel, String path) {
    if (!ModelChannelProfile.isValidBaseUrl(channel.baseUrl)) {
      throw const FormatException('Expected an HTTPS API base URL');
    }
    return Uri.parse('${channel.normalizedBaseUrl}/$path');
  }

  Future<List<String>> fetchModels({
    required ModelChannelProfile channel,
    required String apiKey,
  }) async {
    final request = http.Request('GET', _endpoint(channel, 'models'))
      ..followRedirects = false;
    final headers = <String, String>{
      'Accept': 'application/json',
      if (channel.protocol == GatewayProtocol.anthropicMessages) ...{
        'x-api-key': apiKey,
        'anthropic-version': '2023-06-01',
      } else
        'Authorization': 'Bearer $apiKey',
    };
    request.headers.addAll(headers);
    final resp = await _http
        .send(request)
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
            _endpoint(channel, isAnthropic ? 'messages' : 'chat/completions'),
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
      await response.stream.listen((_) {}).cancel();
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

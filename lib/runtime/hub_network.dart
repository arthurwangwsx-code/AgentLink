import 'dart:convert';
import 'dart:io';

import 'package:html/parser.dart' as html;
import 'package:mcp_dart/mcp_dart.dart' as mcp;

import 'model_provider.dart';

/// Resolve once, then pin the TCP peer. Never follow redirects or inherit proxy credentials.
class HubNetwork {
  final _clients = <HttpClient>{};
  void close() {
    for (final c in _clients) {
      c.close(force: true);
    }
  }

  static bool public(InternetAddress address) {
    final b = address.rawAddress;
    if (b.length != 4) return false;
    return ![0, 10, 127].contains(b[0]) &&
        b[0] < 224 &&
        !(b[0] == 169 && b[1] == 254) &&
        !(b[0] == 172 && b[1] >= 16 && b[1] <= 31) &&
        !(b[0] == 192 && [0, 168].contains(b[1])) &&
        !(b[0] == 100 && b[1] >= 64 && b[1] <= 127) &&
        !(b[0] == 198 && [18, 19].contains(b[1]));
  }

  static Uri endpoint(String url) {
    final u = Uri.parse(url);
    if (u.scheme != 'https' ||
        u.host.isEmpty ||
        u.userInfo.isNotEmpty ||
        u.hasFragment ||
        u.port != 443) {
      throw const FormatException();
    }
    return u;
  }

  Future<(String, String?)> request(
    Uri uri, {
    String? body,
    Map<String, String> headers = const {},
    int? rpc,
  }) async {
    endpoint(uri.toString());
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = const Duration(seconds: 10);
    _clients.add(client);
    client.connectionFactory = (url, _, _) async {
      final addresses = await InternetAddress.lookup(
        url.host,
        type: InternetAddressType.IPv4,
      );
      if (addresses.isEmpty || !addresses.every(public)) {
        throw const FormatException();
      }
      return Socket.startConnect(addresses.first, url.port);
    };
    try {
      Future<(String, String?)> send() async {
        final req = await client.openUrl(body == null ? 'GET' : 'POST', uri);
        req.followRedirects = false;
        headers.forEach(req.headers.set);
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.add(utf8.encode(body));
        }
        final response = await req.close();
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw ModelFailure('HTTP ${response.statusCode}');
        }
        final sid = response.headers.value('mcp-session-id');
        if (rpc == 0) return ('', sid);
        var size = 0;
        final bytes = response.map((b) {
          size += b.length;
          if (size > 2000000) throw const ModelFailure('Response too large');
          return b;
        });
        final text = bytes.transform(utf8.decoder);
        if (rpc != null &&
            response.headers.contentType?.mimeType == 'text/event-stream') {
          await for (final line in text.transform(const LineSplitter())) {
            if (line.startsWith('data:')) {
              final s = line.substring(5).trim();
              if (s.isNotEmpty && jsonDecode(s)['id'] == rpc) return (s, sid);
            }
          }
          throw const FormatException();
        }
        return (await text.join(), sid);
      }

      return await send().timeout(const Duration(seconds: 30));
    } finally {
      _clients.remove(client);
      client.close(force: true);
    }
  }

  static String excerpt(String s, [int max = 10000]) =>
      String.fromCharCodes(s.runes.take(max));
  Future<String> read(String url) async {
    final page = html.parse((await request(endpoint(url))).$1);
    for (final e in page.querySelectorAll(
      'script,style,noscript,svg,nav,footer',
    )) {
      e.remove();
    }
    return '$url\n${excerpt((page.body?.text ?? "").replaceAll(RegExp(r"\s+"), " "))}';
  }

  Future<String> search(String query, String key) async {
    final result = await request(
      Uri.https('api.search.brave.com', '/res/v1/web/search', {
        'q': query,
        'count': '6',
      }),
      headers: {'X-Subscription-Token': key, 'Accept': 'application/json'},
    );
    return jsonEncode([
      for (final row in jsonDecode(result.$1)['web']?['results'] ?? [])
        {
          'title': row['title'],
          'source': row['url'],
          'excerpt': excerpt(row['description'] ?? '', 500),
        },
    ]);
  }

  Future<String> mcpCall(
    Uri url,
    String key,
    String method,
    Json params,
  ) async {
    final headers = {
      'Accept': 'application/json, text/event-stream',
      if (key.isNotEmpty) 'Authorization': 'Bearer $key',
    };
    Future<Json> rpc(int id, String method, Json params) async {
      final (text, sid) = await request(
        url,
        headers: headers,
        rpc: id,
        body: jsonEncode({
          'jsonrpc': '2.0',
          if (id != 0) 'id': id,
          'method': method,
          'params': params,
        }),
      );
      if (id == 0) return {};
      if (id == 1 && sid != null) headers['Mcp-Session-Id'] = sid;
      final obj = jsonDecode(text);
      if (obj['id'] != id || obj['error'] != null) {
        throw const ModelFailure('MCP request failed');
      }
      return obj['result'] as Json;
    }

    final hello = await rpc(1, 'initialize', {
      'protocolVersion': '2025-11-25',
      'capabilities': {},
      'clientInfo': {'name': 'AgentLink', 'version': '1'},
    });
    if (![
      '2025-11-25',
      '2025-06-18',
      '2025-03-26',
    ].contains(hello['protocolVersion'])) {
      throw const ModelFailure('Unsupported MCP version');
    }
    headers['MCP-Protocol-Version'] = hello['protocolVersion'];
    await rpc(0, 'notifications/initialized', {});
    final result = await rpc(2, method, params);
    if (method == 'tools/list') {
      return jsonEncode([
        for (final t in result['tools']) mcp.Tool.fromJson(t).toJson(),
      ]);
    }
    final output = mcp.CallToolResult.fromJson(result);
    if (output.isError == true) throw const ModelFailure('MCP tool failed');
    return jsonEncode(output.toJson());
  }
}

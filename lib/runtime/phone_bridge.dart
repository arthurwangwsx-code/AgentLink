import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dartssh2/dartssh2.dart';

typedef ReferenceReview = Future<String?> Function(
  String collection,
  String query,
  bool Function() valid,
);

/// This grant cannot be serialized. Installing a tool definition never grants data access.
class PhoneBridge {
  static final Object _zoneKey = Object();
  static PhoneBridge? get opening => Zone.current[_zoneKey] as PhoneBridge?;
  Future<T> open<T>(Future<T> Function() connect) =>
      runZoned(connect, zoneValues: {_zoneKey: this});
  final ReferenceReview review;
  final bool Function(Object session) allowed;
  final Future<SSHClient> Function() ssh;
  final void Function() onClose;
  PhoneBridge(this.review, this.allowed, this.ssh, this.onClose);
  Object? _session;
  String? _activeRequest;
  bool get busy => _activeRequest != null;
  bool closed = false;
  HttpServer? _server;
  SSHPortForward? _forward;
  Timer? _expiry;
  final _used = <String>{};
  static const name = 'phone_references';
  static const spec = {
    'name': name,
    'description': 'Request user-selected excerpts from phone. Requires a fresh on-device review for every search.',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'collection': {
          'type': 'string',
          'enum': ['library', 'history', 'context'],
        },
        'query': {'type': 'string'},
      },
      'required': ['collection', 'query'],
      'additionalProperties': false,
    },
  };
  void bind(Object session) {
    if (_session != null || closed) throw StateError('Expired');
    _session = session;
    _expiry = Timer(const Duration(minutes: 30), close);
  }

  bool boundTo(Object? session) =>
      session != null && identical(session, _session) && !closed;
  bool get valid => !closed && _session != null && allowed(_session!);
  Future<String?> request(String id, Object? args) async {
    if (!valid ||
        busy ||
        args is! Map ||
        args.length != 2 ||
        id.isEmpty ||
        id.length > 256 ||
        _used.length >= 100 ||
        !_used.add(id)) {
      return null;
    }
    final source = args['collection'], q = args['query'];
    if (!const ['history', 'library', 'context'].contains(source) ||
        q is! String ||
        q.length > 180 ||
        q.trim().isEmpty) {
      return null;
    }
    _activeRequest = id;
    try {
      final text = await review(
        source,
        q,
        () => valid && _activeRequest == id,
      ).timeout(const Duration(seconds: 90), onTimeout: () => null);
      return valid && text != null && text.length <= 12000 ? text : null;
    } catch (_) {
      return null;
    } finally {
      _activeRequest = null;
    }
  }

  Future<Map<String, dynamic>> startMcp(Object session) async {
    bind(session);
    try {
      final client = await ssh();
      if (closed) throw StateError('Expired');
      final secret = base64UrlEncode(
        List<int>.generate(32, (_) => Random.secure().nextInt(256)),
      );
      final server = _server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      if (closed) throw StateError('Expired');
      final forward = _forward = await client.forwardRemotePort(
        '127.0.0.1',
        server.port,
        bindHost: '127.0.0.1',
      );
      if (closed || forward.host != '127.0.0.1') {
        throw StateError('Unavailable');
      }
      unawaited(
        forward.done.then((_) => close(), onError: (Object _) => close()),
      );
      server.listen((r) => _serve(r, secret), onError: (Object _) => close());
      return {
        'type': 'http',
        'name': 'AgentLinkPhone',
        'url': 'http://127.0.0.1:${forward.port}/mcp',
        'headers': [
          {'name': 'Authorization', 'value': 'Bearer $secret'},
        ],
      };
    } catch (_) {
      await close();
      throw StateError('Private forwarding unavailable');
    }
  }

  Future<void> _serve(HttpRequest r, String secret) async {
    final out = r.response;
    try {
      if (closed ||
          r.headers.value('authorization') != 'Bearer $secret' ||
          r.headers.value('origin') != null) {
        out.statusCode = 403;
        return;
      }
      if (r.method != 'POST' || r.uri.path != '/mcp') {
        out.statusCode = 405;
        return;
      }
      if (r.contentLength > 8192) {
        out.statusCode = 413;
        return;
      }
      final msg = jsonDecode(
        utf8.decode(
          await r
              .fold<List<int>>([], (bytes, chunk) {
                if (bytes.length + chunk.length > 8192) {
                  throw const FormatException();
                }
                return bytes..addAll(chunk);
              })
              .timeout(const Duration(seconds: 5)),
        ),
      );
      if (msg is! Map || msg['jsonrpc'] != '2.0') throw const FormatException();
      if (msg['id'] == null) {
        out.statusCode = 202;
        return;
      }
      final p = msg['params'], id = msg['id'];
      Object? result;
      switch (msg['method']) {
        case 'initialize':
          result = {
            'protocolVersion': '2025-06-18',
            'capabilities': {'tools': {}},
            'serverInfo': {'name': 'AgentLink', 'version': '1'},
          };
        case 'ping':
          result = {};
        case 'tools/list':
          result = {
            'tools': [spec],
          };
        case 'tools/call':
          final value = p is Map && p['name'] == name
              ? await request('mcp-$id', p['arguments'])
              : null;
          result = {
            'isError': value == null,
            'content': [
              {'type': 'text', 'text': value ?? 'Unavailable'},
            ],
          };
      }
      out.headers.contentType = ContentType.json;
      out.write(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': id,
          if (result == null)
            'error': {'code': -32601, 'message': 'Unknown method'}
          else
            'result': result,
        }),
      );
    } catch (_) {
      if (!closed) out.statusCode = 400;
    } finally {
      await out.close().catchError((Object _) {});
    }
  }

  Future<void> close() async {
    if (!closed) {
      closed = true;
      _expiry?.cancel();
      onClose();
    }
    final server = _server, forward = _forward;
    _server = null;
    _forward = null;
    await server?.close(force: true);
    await forward?.close();
  }
}

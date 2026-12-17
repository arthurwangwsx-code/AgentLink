import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

class HostTarget {
  final String host, user, fingerprint;
  final int port;
  const HostTarget(this.host, this.port, this.user, [this.fingerprint = '']);
  Map<String, Object> toJson() => {
    'host': host,
    'user': user,
    'port': port,
    'fingerprint': fingerprint,
  };
  factory HostTarget.fromJson(Map<String, dynamic> json) => HostTarget(
    json['host'] as String,
    json['port'] as int,
    json['user'] as String,
    json['fingerprint'] as String,
  );
  HostTarget pinned(String value) => HostTarget(host, port, user, value);
}

class AgentTarget {
  final String title, executable, cwd;
  final List<String> args;
  const AgentTarget(
    this.title,
    this.executable,
    this.cwd, [
    this.args = const ['acp'],
  ]);
  String get command {
    bool path(String value) =>
        value.startsWith('/') &&
        value.length < 1024 &&
        !_control.hasMatch(value);
    if (!path(executable) ||
        !path(cwd) ||
        args.any((arg) => arg.length > 1024 || _control.hasMatch(arg))) {
      throw const LinkIssue('invalidAgent');
    }
    return 'cd ${quote(cwd)} && exec ${[executable, ...args].map(quote).join(' ')}';
  }
}

final _control = RegExp(r'[\x00-\x1f\x7f]');
String quote(String value) => "'${value.replaceAll("'", "'\\''")}'";

class LinkIssue implements Exception {
  final String stage;
  final String? observed;
  const LinkIssue(this.stage, [this.observed]);
}

bool fingerprintMatches(String expected, String offered) =>
    expected.isNotEmpty &&
    RegExp(r'^SHA256:[A-Za-z0-9+/]{43}$').hasMatch(offered) &&
    expected.trim() == offered;

class SshLink {
  static const _timeout = Duration(seconds: 12);
  static Future<SSHClient> _open(HostTarget target, String? password) async {
    SSHSocket socket;
    try {
      socket = await SSHSocket.connect(
        target.host,
        target.port,
        timeout: _timeout,
      );
    } catch (_) {
      throw const LinkIssue('network');
    }
    String? offered;
    var verified = false;
    final client = SSHClient(
      socket,
      username: target.user,
      keepAliveInterval: null,
      handshakeTimeout: _timeout,
      authTimeout: _timeout,
      onVerifyHostKey: (_, bytes) {
        offered = ascii.decode(bytes, allowInvalid: true);
        verified = fingerprintMatches(target.fingerprint, offered!);
        return verified;
      },
      onPasswordRequest: () => verified && password != null ? password : null,
    );
    unawaited(client.done.then<void>((_) {}, onError: (Object _) {}));
    try {
      await client.authenticated.timeout(_timeout);
      if (!verified) throw const LinkIssue('pin');
      return client;
    } catch (_) {
      client.close();
      if (target.fingerprint.isEmpty && offered != null) {
        throw LinkIssue('unverified', offered);
      }
      if (!verified && offered != null) throw const LinkIssue('mismatch');
      throw LinkIssue(verified ? 'authentication' : 'handshake');
    }
  }

  static Future<void> check(HostTarget host, String? password) async {
    final client = await _open(host, password);
    client.close();
  }

  static Future<List<AgentTarget>> discover(
    HostTarget host,
    String password,
  ) async {
    final client = await _open(host, password);
    try {
      final session = await client.execute(discoverCommand).timeout(_timeout);
      final stderr = session.stderr.listen((_) {}, onError: (Object _) {});
      final output = BytesBuilder(copy: false);
      try {
        await for (final packet in session.stdout.timeout(_timeout)) {
          if (output.length + packet.length > 8192) {
            throw const LinkIssue('discovery');
          }
          output.add(packet);
        }
        return parseDiscovery(utf8.decode(output.takeBytes()));
      } finally {
        await stderr.cancel();
        session.close();
      }
    } catch (_) {
      throw const LinkIssue('discovery');
    } finally {
      client.close();
    }
  }

  static Future<AcpChat> openAgent(
    HostTarget host,
    String password,
    AgentTarget agent,
  ) async {
    final cmd = agent.command;
    final ssh = await _open(host, password);
    final AcpChat chat;
    try {
      chat = AcpChat(ssh, await ssh.execute(cmd).timeout(_timeout));
    } catch (_) {
      ssh.close();
      throw const LinkIssue('agent');
    }
    try {
      await chat.start(agent.cwd);
      return chat;
    } catch (_) {
      chat.close();
      throw const LinkIssue('agent');
    }
  }
}

const discoverCommand = r"""
/bin/sh -c '
[ -n "$HOME" ] && [ -d "$HOME" ] || exit 1
printf "home\t%s\n" "$HOME"
for entry in Antigravity:agy Hermes:hermes OpenClaw:openclaw; do
  label=${entry%%:*}; name=${entry#*:}
  for p in "$HOME/.local/bin/$name" "$HOME/.npm-global/bin/$name" "/opt/homebrew/bin/$name" "/usr/local/bin/$name" "/usr/bin/$name" "$(command -v "$name" 2>/dev/null)"; do
    case "$p" in /*) if [ -f "$p" ] && [ -x "$p" ]; then printf "%s\t%s\n" "$label" "$p"; break; fi ;; esac
  done
done'
""";

List<AgentTarget> parseDiscovery(String text) {
  final found = <String, String>{};
  for (final line in const LineSplitter().convert(text)) {
    final columns = line.split('\t');
    if (columns.length != 2 ||
        !columns[1].startsWith('/') ||
        _control.hasMatch(columns[1])) {
      continue;
    }
    found.putIfAbsent(columns[0], () => columns[1]);
  }
  final home = found['home'];
  if (home == null) return const [];
  return ['Antigravity', 'Hermes', 'OpenClaw']
      .where(found.containsKey)
      .map((name) => AgentTarget(name, found[name]!, home))
      .toList();
}

Stream<Map<String, dynamic>> acpFrames(Stream<Uint8List> packets) async* {
  final buffer = BytesBuilder(copy: false);
  await for (final packet in packets) {
    var start = 0;
    for (var i = 0; i <= packet.length; i++) {
      if (i < packet.length && packet[i] != 10) continue;
      if (buffer.length + i - start > 2 * 1024 * 1024) {
        throw const FormatException('oversized ACP frame');
      }
      if (i > start) buffer.add(Uint8List.sublistView(packet, start, i));
      if (i == packet.length) break;
      final value = jsonDecode(utf8.decode(buffer.takeBytes()));
      if (value is! Map<String, dynamic> || value['jsonrpc'] != '2.0') {
        throw const FormatException('invalid ACP frame');
      }
      yield value;
      start = i + 1;
    }
  }
  if (buffer.isNotEmpty) throw const FormatException('incomplete ACP frame');
}

class AcpChat {
  final SSHClient _ssh;
  final SSHSession _session;
  final _pending = <int, Completer<Map<String, dynamic>>>{};
  late final StreamSubscription<Map<String, dynamic>> _receive;
  late final StreamSubscription<Uint8List> _errors;
  var _next = 1, _turnBytes = 0;
  String? _id;
  bool _closed = false, _truncated = false;
  void Function(String)? _delta;
  Future<Map<String, dynamic>>? _turn;

  AcpChat(this._ssh, this._session) {
    _errors = _session.stderr.listen((_) {}, onError: (Object _) {});
    _receive = acpFrames(_session.stdout)
        .listen(_message, onError: (Object _) => close(), onDone: close);
  }
  bool get closed => _closed;
  Future<void> start(String folder) async {
    final init = await _call('initialize', {
      'protocolVersion': 1,
      'clientCapabilities': {},
    });
    if (init['protocolVersion'] != 1) throw const LinkIssue('protocol');
    final result = await _call('session/new', {
      'cwd': folder,
      'mcpServers': [],
    });
    final id = result['sessionId'];
    if (id is! String || id.isEmpty || id.length > 1024) {
      throw const LinkIssue('protocol');
    }
    _id = id;
  }

  void _write(Map<String, dynamic> value) {
    if (_closed) throw const LinkIssue('closed');
    _session.write(
      Uint8List.fromList(
        utf8.encode('${jsonEncode({'jsonrpc': '2.0', ...value})}\n'),
      ),
    );
  }

  Future<Map<String, dynamic>> _call(
    String method,
    Map<String, dynamic> params, [
    Duration limit = const Duration(seconds: 18),
  ]) async {
    final number = _next++;
    final reply = Completer<Map<String, dynamic>>();
    _pending[number] = reply;
    try {
      _write({'method': method, 'id': number, 'params': params});
      return await reply.future.timeout(limit);
    } finally {
      _pending.remove(number);
    }
  }

  void _message(Map<String, dynamic> value) {
    try {
      if (value['method'] is String) {
        if (value.containsKey('id')) {
          _write(
            value['method'] == 'session/request_permission'
                ? {
                    'id': value['id'],
                    'result': {
                      'outcome': {'outcome': 'cancelled'},
                    },
                  }
                : {
                    'id': value['id'],
                    'error': {'code': -32601, 'message': 'Unsupported request'},
                  },
          );
        } else if (value['method'] == 'session/update') {
          final params = value['params'];
          if (params is! Map || params['sessionId'] != _id) return;
          final update = params['update'];
          if (update is! Map ||
              update['sessionUpdate'] != 'agent_message_chunk') {
            return;
          }
          final content = update['content'];
          if (content is! Map ||
              content['type'] != 'text' ||
              content['text'] is! String) {
            return;
          }
          final text = content['text'] as String;
          _turnBytes += utf8.encode(text).length;
          if (_turnBytes <= 1024 * 1024) {
            _delta?.call(text);
          } else if (!_truncated) {
            _truncated = true;
            _delta?.call('\n[Output limit reached / 已达显示上限]');
          }
        }
        return;
      }
      final waiting = _pending[value['id']];
      if (waiting == null || waiting.isCompleted) return;
      final body = value['result'];
      if (body is Map<String, dynamic> && !value.containsKey('error')) {
        waiting.complete(body);
      } else {
        waiting.completeError(const LinkIssue('protocol'));
      }
    } catch (_) {
      close();
    }
  }

  Future<String> send(String text, void Function(String) onDelta) async {
    if (_id == null ||
        _turn != null ||
        text.isEmpty ||
        utf8.encode(text).length > 48000) {
      throw const LinkIssue('prompt');
    }
    _delta = onDelta;
    _turnBytes = 0;
    _truncated = false;
    try {
      _turn = _call('session/prompt', {
        'sessionId': _id,
        'prompt': [
          {'type': 'text', 'text': text},
        ],
      }, const Duration(minutes: 5));
      return (await _turn!)['stopReason'] as String? ?? 'end_turn';
    } catch (_) {
      close();
      rethrow;
    } finally {
      _turn = null;
      _delta = null;
    }
  }

  Future<bool> cancel() async {
    final active = _turn;
    if (active == null) return false;
    try {
      _write({
        'method': 'session/cancel',
        'params': {'sessionId': _id},
      });
      return (await active.timeout(const Duration(seconds: 8)))['stopReason'] ==
          'cancelled';
    } catch (_) {
      close();
      return false;
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    for (final pending in _pending.values) {
      if (!pending.isCompleted) {
        pending.completeError(const LinkIssue('closed'));
      }
    }
    _pending.clear();
    unawaited(_receive.cancel());
    unawaited(_errors.cancel());
    _session.close();
    _ssh.close();
  }
}

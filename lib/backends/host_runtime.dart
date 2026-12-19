import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/errors.dart';
import '../core/shell_quote.dart';
import '../domain/agent_profile.dart';
import '../domain/host_profile.dart';
import '../transport/chat_transport.dart';

/// A digest selects an immutable deployment. Older clients keep their own
/// entry point until their last stream closes.
class HostRuntime {
  static final status = ValueNotifier<Map<String, String>>({});
  static void report(HostProfile host, String phase) {
    status.value = {...status.value, host.poolKey: phase};
  }

  static Future<String>? _identity;
  static Future<String> identity() => _identity ??= _readIdentity();
  static String nonce() => List.generate(
    16,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  static Future<String> _readIdentity() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString('runtime.device.v2');
    if (existing != null) return existing;
    final id = nonce();
    if (!await prefs.setString('runtime.device.v2', id)) {
      throw const LinkIssue('storage');
    }
    return id;
  }

  static String account(HostProfile host, AgentProfile agent) {
    final env = {...host.envVars, ...agent.envVars};
    return sha256
        .convert(
          utf8.encode(
            jsonEncode([
              agent.protocol.wireName,
              agent.executable,
              agent.args,
              host.extraPath,
              for (final key in env.keys.toList()..sort()) [key, env[key]],
            ]),
          ),
        )
        .toString();
  }

  static Future<String> source() =>
      rootBundle.loadString('assets/remote/runtime.py');
  static String prefix(String code) {
    final digest = sha256.convert(utf8.encode(code)).toString();
    return 'exec python3 -I -c ${shellQuote(_boot)} $digest';
  }

  static Future<dynamic> request(
    ChatTransport transport,
    HostProfile host,
    AuthCredential auth,
    String command, {
    String? data,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final ch = await transport.openCommand(host, auth, command);
    final err = ch.stderr.listen((_) {}, onError: (Object _) {});
    try {
      if (data != null) ch.write(Uint8List.fromList(utf8.encode(data)));
      await ch.closeStdin();
      final bytes = await ch.stdout
          .expand<int>((b) => b)
          .take(4194305)
          .toList()
          .timeout(timeout);
      if (bytes.length > 4194304) throw const LinkIssue('protocol');
      return jsonDecode(utf8.decode(bytes));
    } finally {
      await err.cancel();
      await ch.close();
    }
  }

  static Future<String> ensure(
    ChatTransport transport,
    HostProfile host,
    AuthCredential auth,
  ) async {
    report(host, 'checking');
    try {
      final code = await source();
      final base = prefix(code);
      dynamic res = await request(transport, host, auth, '$base health');
      if (res['install'] == true) {
        report(host, 'installing');
        res = await request(transport, host, auth, '$base install', data: code);
      }
      if (res['protocol'] != 2 ||
          !(res['capabilities'] as List).contains('subscribe')) {
        throw const LinkIssue('protocol');
      }
      report(host, 'ready');
      return base;
    } catch (_) {
      report(host, 'unavailable');
      rethrow;
    }
  }

  static const _boot = r'''
import os,sys,hashlib,tempfile,fcntl,json,subprocess
from pathlib import Path
os.umask(0o077)
root=Path.home()/".agentlink-acp"
root.mkdir(mode=0o700,exist_ok=True)
if root.is_symlink() or root.stat().st_uid!=os.getuid() or root.stat().st_mode&0o077:
    raise PermissionError()
digest,op=sys.argv[1:3]
target=root/(digest+".py")
def valid():
    return not target.is_symlink() and target.is_file() and hashlib.sha256(target.read_bytes()).hexdigest()==digest
if op=="install":
    data=sys.stdin.buffer.read(1048577)
    if len(data)>1048576 or hashlib.sha256(data).hexdigest()!=digest:
        sys.exit(2)
    with open(root/"install.lock","a") as lock:
        fcntl.flock(lock,fcntl.LOCK_EX)
        if not valid():
            with tempfile.NamedTemporaryFile(dir=root,delete=False) as f:
                f.write(data)
                f.flush()
                os.fsync(f.fileno())
            try:
                subprocess.run([sys.executable,"-I",f.name,"health"],check=True,stdout=subprocess.DEVNULL,timeout=10)
                os.replace(f.name,target)
            finally:
                if os.path.exists(f.name):os.unlink(f.name)
    op="health"
if not valid():
    print(json.dumps({"install":True}))
    sys.exit()
os.execv(sys.executable,[sys.executable,"-I",str(target),op]+sys.argv[3:])
''';
}

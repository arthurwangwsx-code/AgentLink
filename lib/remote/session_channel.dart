import 'dart:convert';

import '../core/shell_quote.dart';
import '../domain/host_profile.dart';
import '../domain/custom_agent_profile.dart';
import '../transport/chat_transport.dart';
import '../transport/ssh/ssh_transport.dart';

/// Memory-only, tied to one SSH identity and immutable CLI profile.
class SessionChannel extends SshTransport {
  final CustomAgentConfig config;
  final String poolKey;
  Map<String, dynamic>? _payload;
  SessionChannel(SshTransport ssh, this.config, this.poolKey, this._payload)
    : super(pool: ssh.pool);
  void revoke() => _payload = null;
  @override
  Future<TransportChannel> openCommand(
    HostProfile host,
    AuthCredential credential,
    String command,
  ) async {
    void check() {
      if (host.poolKey != poolKey ||
          host.hostKey != config.hostKey ||
          _payload == null ||
          !command.contains('&& exec ${shellQuote(config.commandLine)} ')) {
        throw StateError('Expired session');
      }
    }

    check();
    final (managed, _) = await pool.acquire(host, credential);
    check();
    final ch = await managed.execute(
      'exec python3 -I -c ${shellQuote(_bootstrap)} ${shellQuote(command)}',
      const Duration(seconds: 15),
    );
    try {
      check();
      ch.write(utf8.encode('${jsonEncode(_payload)}\n'));
      return ch;
    } catch (_) {
      await ch.close();
      rethrow;
    }
  }

  // Read exactly one frame before handing stdin to the native protocol.
  static const _bootstrap = r'''
import os,json,sys,pathlib
os.umask(0o077)
data=bytearray()
while len(data)<65536:
    b=os.read(0,1)
    if b==b"\n":break
    if not b:sys.exit(1)
    data.extend(b)
else:sys.exit(1)
q=json.loads(data)
p=pathlib.Path.home()/".agentlink"/q["id"]
for d in [p.parent,p]:
    d.mkdir(mode=0o700,exist_ok=True)
    if d.is_symlink() or d.stat().st_uid!=os.getuid() or d.stat().st_mode&0o077:sys.exit(1)
for k in ("ANTHROPIC_API_KEY","ANTHROPIC_AUTH_TOKEN","CLAUDE_CODE_OAUTH_TOKEN","OPENAI_API_KEY"):
    os.environ.pop(k,None)
if q["cli"]=="codex":
    c=p/"config.toml"
    content='model = '+json.dumps(q["model"])+'\nmodel_provider = "agentlink"\n[model_providers.agentlink]\nname = "AgentLink"\nwire_api = "responses"\nenv_key = "AGENTLINK_API_KEY"\nbase_url = '+json.dumps(q["url"])+'\n'
    if not c.exists():
        with c.open("x") as f:f.write(content)
    if c.is_symlink() or c.read_text()!=content:sys.exit(1)
    os.environ.update(CODEX_HOME=str(p),AGENTLINK_API_KEY=q["secret"])
else:
    os.environ.update(CLAUDE_CONFIG_DIR=str(p),ANTHROPIC_BASE_URL=q["url"][:-3],ANTHROPIC_MODEL=q["model"])
    os.environ["ANTHROPIC_AUTH_TOKEN" if q["bearer"] else "ANTHROPIC_API_KEY"]=q["secret"]
os.execv("/bin/sh",["sh","-c",sys.argv[1]])
''';
}

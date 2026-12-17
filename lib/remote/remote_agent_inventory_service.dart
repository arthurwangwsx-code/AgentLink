import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../domain/host_profile.dart';
import '../transport/chat_transport.dart';
import 'remote_fs_service.dart';

class AgentInventorySnapshot {
  final List<String> mcpServers;
  final List<String> skills;
  final List<String> workflowCommands;
  final Map<String, String> cliVersions;

  const AgentInventorySnapshot({
    this.mcpServers = const [],
    this.skills = const [],
    this.workflowCommands = const [],
    this.cliVersions = const {},
  });
}

/// Probes remote MCP server configs, workspace skills/commands, and Agent CLI
/// versions over the reused SSH connection.
class RemoteAgentInventoryService {
  const RemoteAgentInventoryService();

  Future<AgentInventorySnapshot> probe(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    String workspaceCwd,
  ) async {
    final q = posixShellQuote(workspaceCwd);
    final cmd = '''
python3 -c '
import glob, json, os, subprocess, sys
cwd = sys.argv[1]
home = os.path.expanduser("~")
mcps = []
for p in [os.path.join(cwd, ".mcp.json"), os.path.join(home, ".claude.json")]:
  if os.path.isfile(p):
    try:
      data = json.load(open(p))
      for k in (data.get("mcpServers") or {}).keys():
        if k not in mcps: mcps.append(k)
    except Exception:
      pass
skills = []
for base in [os.path.join(cwd, ".agents", "skills"), os.path.join(home, ".agents", "skills")]:
  if os.path.isdir(base):
    for name in sorted(os.listdir(base)):
      if not name.startswith(".") and name not in skills:
        skills.append(name)
commands = []
for base in [os.path.join(cwd, ".claude", "commands"), os.path.join(cwd, ".agents", "workflows")]:
  for p in sorted(glob.glob(os.path.join(base, "*.md"))):
    commands.append(os.path.splitext(os.path.basename(p))[0])
versions = {}
for cli in ["codex", "claude", "agy", "hermes", "openclaw"]:
  try:
    r = subprocess.run([cli, "--version"], capture_output=True, text=True, timeout=2)
    if r.returncode == 0 and r.stdout.strip():
      versions[cli] = r.stdout.strip().splitlines()[0][:60]
  except Exception:
    pass
print(json.dumps({"mcps": mcps, "skills": skills, "commands": commands, "versions": versions}))
' $q 2>/dev/null
''';

    final ch = await transport.openCommand(host, credential, cmd);
    final out = BytesBuilder(copy: false);
    final sub = ch.stdout.listen(out.add);
    try {
      await ch.done.timeout(const Duration(seconds: 15));
    } finally {
      await sub.cancel();
      await ch.close();
    }
    return parseInventoryJson(utf8.decode(out.takeBytes(), allowMalformed: true));
  }

  static AgentInventorySnapshot parseInventoryJson(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith('{')) return const AgentInventorySnapshot();
    try {
      final m = jsonDecode(trimmed) as Map<String, dynamic>;
      final versions = <String, String>{};
      if (m['versions'] is Map) {
        for (final e in (m['versions'] as Map).entries) {
          versions[e.key.toString()] = e.value.toString();
        }
      }
      return AgentInventorySnapshot(
        mcpServers: (m['mcps'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(),
        skills: (m['skills'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(),
        workflowCommands: (m['commands'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(),
        cliVersions: versions,
      );
    } catch (_) {
      return const AgentInventorySnapshot();
    }
  }
}

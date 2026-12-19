import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../core/errors.dart';
import '../core/shell_quote.dart';
import '../domain/agent_profile.dart';
import '../domain/host_profile.dart';
import '../transport/chat_transport.dart';
import 'remote_env_prefix.dart';

const discoverCommand = r"""
/bin/sh -c '
[ -n "$HOME" ] && [ -d "$HOME" ] || exit 1
printf "home\t%s\n" "$HOME"
for entry in Antigravity:agy:acp DSH:dsh:acp Codex:codex:codex_jsonl CodexACP:codex-acp:acp ClaudeCode:claude:claude_stream_json ClaudeCodeACP:claude-code-acp:acp Hermes:hermes:acp HermesACP:hermes-acp:acp OpenClaw:openclaw:acp OpenCode:opencode:acp Gemini:gemini:acp Qwen:qwen:acp Pi:pi-acp:acp; do
  label=${entry%%:*}
  rest=${entry#*:}
  name=${rest%%:*}
  proto=${rest#*:}
  for p in "$HOME/.local/bin/$name" "$HOME/.npm-global/bin/$name" "$HOME/.bun/bin/$name" "/opt/homebrew/bin/$name" "/usr/local/bin/$name" "/usr/bin/$name" "$(command -v "$name" 2>/dev/null)"; do
    case "$p" in /*) if [ -f "$p" ] && [ -x "$p" ]; then printf "%s\t%s\t%s\n" "$label" "$p" "$proto"; break; fi ;; esac
  done
  for n in 2 3 4 5 6 7 8 9; do
    vname="${name}${n}"
    for p in "$HOME/.local/bin/$vname" "$HOME/.npm-global/bin/$vname" "$HOME/.bun/bin/$vname" "/opt/homebrew/bin/$vname" "/usr/local/bin/$vname" "/usr/bin/$vname" "$(command -v "$vname" 2>/dev/null)"; do
      case "$p" in /*) if [ -f "$p" ] && [ -x "$p" ]; then printf "%s#%s\t%s\t%s\n" "$label" "$n" "$p" "$proto"; break; fi ;; esac
    done
  done
done'
""";

class _KnownAgentSpec {
  final String key;
  final String displayTitle;
  final BackendProtocol defaultProtocol;
  final List<String> defaultArgs;

  const _KnownAgentSpec(
    this.key,
    this.displayTitle,
    this.defaultProtocol,
    this.defaultArgs,
  );
}

const List<_KnownAgentSpec> _knownSpecs = [
  _KnownAgentSpec('Antigravity', 'Antigravity', BackendProtocol.acp, ['acp']),
  _KnownAgentSpec('DSH', 'DSH', BackendProtocol.acp, ['acp']),
  _KnownAgentSpec('CodexACP', 'Codex (ACP)', BackendProtocol.acp, ['acp']),
  _KnownAgentSpec('Codex', 'Codex', BackendProtocol.codexJsonl, []),
  _KnownAgentSpec(
    'ClaudeCodeACP',
    'Claude Code (ACP)',
    BackendProtocol.acp,
    ['acp'],
  ),
  _KnownAgentSpec(
    'ClaudeCode',
    'Claude Code',
    BackendProtocol.claudeStreamJson,
    [],
  ),
  _KnownAgentSpec('Hermes', 'Hermes', BackendProtocol.acp, ['acp']),
  _KnownAgentSpec('HermesACP', 'Hermes (ACP)', BackendProtocol.acp, []),
  _KnownAgentSpec('OpenClaw', 'OpenClaw', BackendProtocol.acp, ['acp']),
  _KnownAgentSpec('OpenCode', 'OpenCode', BackendProtocol.acp, ['acp']),
  _KnownAgentSpec('Gemini', 'Gemini', BackendProtocol.acp, ['--experimental-acp']),
  _KnownAgentSpec('Qwen', 'Qwen', BackendProtocol.acp, ['--experimental-acp']),
  _KnownAgentSpec('Pi', 'Pi', BackendProtocol.acp, []),
];

List<AgentProfile> parseDiscovery(String text) {
  final foundPaths = <String, String>{};
  final foundProtocols = <String, BackendProtocol>{};
  for (final line in const LineSplitter().convert(text)) {
    final columns = line.split('\t');
    if (columns.length < 2 || columns.length > 3) continue;
    final key = columns[0];
    final path = columns[1];
    if (!isValidAbsolutePosixPath(path)) continue;
    foundPaths.putIfAbsent(key, () => path);
    if (columns.length == 3) {
      foundProtocols.putIfAbsent(key, () => BackendProtocol.parse(columns[2]));
    }
  }
  final home = foundPaths['home'];
  if (home == null) return const [];

  final results = <AgentProfile>[];
  for (final spec in _knownSpecs) {
    final path = foundPaths[spec.key];
    if (path != null) {
      final proto = foundProtocols[spec.key] ?? spec.defaultProtocol;
      final args = proto == spec.defaultProtocol
          ? spec.defaultArgs
          : proto.defaultArgs;
      results.add(AgentProfile(spec.displayTitle, path, home, args, proto));
    }
    for (var n = 2; n <= 9; n++) {
      final vKey = '${spec.key}#$n';
      final vPath = foundPaths[vKey];
      if (vPath == null) continue;
      final proto = foundProtocols[vKey] ?? spec.defaultProtocol;
      final args = proto == spec.defaultProtocol
          ? spec.defaultArgs
          : proto.defaultArgs;
      results.add(
        AgentProfile('${spec.displayTitle} $n', vPath, home, args, proto),
      );
    }
  }
  return results;
}

class DiscoveryRegistry {
  static const Duration _timeout = Duration(seconds: 12);
  static const int _maxBytes = 16 * 1024;

  const DiscoveryRegistry();

  Future<List<AgentProfile>> discover(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
  ) async {
    final envPrefix = buildRemoteEnvPrefix(
      extraPath: host.extraPath,
      envVars: host.envVars,
    );
    final channel = await transport.openCommand(
      host,
      credential,
      '$envPrefix$discoverCommand',
    );
    final stderrSub = channel.stderr.listen((_) {}, onError: (Object _) {});
    final output = BytesBuilder(copy: false);
    try {
      await for (final packet in channel.stdout.timeout(_timeout)) {
        if (output.length + packet.length > _maxBytes) {
          throw const LinkIssue('discovery');
        }
        output.add(packet);
      }
      final parsed = parseDiscovery(utf8.decode(output.takeBytes()));
      final customCwd = host.defaultCwd.trim();
      if (customCwd.isEmpty || !isValidAbsolutePosixPath(customCwd)) {
        return parsed;
      }
      return parsed
          .map(
            (a) => AgentProfile(
              a.title,
              a.executable,
              customCwd,
              a.args,
              a.protocol,
            ),
          )
          .toList();
    } catch (_) {
      throw const LinkIssue('discovery');
    } finally {
      await stderrSub.cancel();
      await channel.close();
    }
  }
}

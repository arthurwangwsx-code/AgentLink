import '../backends/remote_env_prefix.dart';
import 'errors.dart';

final RegExp controlCharsPattern = RegExp(r'[\x00-\x1f\x7f]');
final RegExp bareCommandNamePattern = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}$');

/// Standard user-level bin directories often absent from non-interactive SSH
/// PATH (e.g. `~/.local/bin/codex2`, Homebrew, npm-global, bun).
const String defaultRemoteBinPathExpr =
    r'"$HOME/.local/bin:$HOME/.npm-global/bin:$HOME/.bun/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"';

String shellQuote(String value) => "'${value.replaceAll("'", "'\\''")}'";

bool isValidAbsolutePosixPath(String value) =>
    value.startsWith('/') &&
    value.length < 1024 &&
    !controlCharsPattern.hasMatch(value);

/// Accepts a bare command name (no slashes, spaces, quotes, or metachars),
/// such as `codex2`, `codex-work`, or `claude2`.
bool isValidBareCommandName(String value) =>
    bareCommandNamePattern.hasMatch(value);

/// Accepts either an absolute POSIX executable path or a safe bare CLI name.
bool isValidExecutableSpec(String value) =>
    isValidAbsolutePosixPath(value) || isValidBareCommandName(value);

void assertSafeShellArgs(List<String> args) {
  if (args.any((arg) => arg.length > 1024 || controlCharsPattern.hasMatch(arg))) {
    throw const LinkIssue('invalidAgent');
  }
}

/// Strict command builder requiring an absolute POSIX executable path.
String buildExecCommand(String cwd, String executable, List<String> args) {
  if (!isValidAbsolutePosixPath(executable) || !isValidAbsolutePosixPath(cwd)) {
    throw const LinkIssue('invalidAgent');
  }
  assertSafeShellArgs(args);
  final commandParts = [executable, ...args].map(shellQuote).join(' ');
  return 'cd ${shellQuote(cwd)} && exec $commandParts';
}

/// Builds a POSIX-safe SSH exec command for an Agent CLI, supporting:
/// - absolute POSIX paths (`/Users/demo/.local/bin/codex2`),
/// - safe bare wrapper command names (`codex2`, `claude2`) resolved via
///   standard user bin dirs + [extraPath],
/// - host- and agent-level environment variables (`CODEX_HOME`, etc.).
String buildAgentExecCommand({
  required String cwd,
  required String executable,
  required List<String> args,
  String extraPath = '',
  Map<String, String> envVars = const {},
}) {
  if (!isValidExecutableSpec(executable) || !isValidAbsolutePosixPath(cwd)) {
    throw const LinkIssue('invalidAgent');
  }
  assertSafeShellArgs(args);

  final prefixes = <String>[];
  if (!executable.startsWith('/')) {
    prefixes.add('export PATH=$defaultRemoteBinPathExpr');
  }
  final envPrefix = buildRemoteEnvPrefix(
    extraPath: extraPath,
    envVars: envVars,
  );
  if (envPrefix.isNotEmpty) {
    prefixes.add(envPrefix.trimRight());
  }

  final commandParts = [executable, ...args].map(shellQuote).join(' ');
  final execCmd = 'cd ${shellQuote(cwd)} && exec $commandParts';
  if (prefixes.isEmpty) return execCmd;
  final joined = prefixes
      .map((p) => p.endsWith(';') ? p : '$p;')
      .join(' ');
  return '$joined $execCmd';
}

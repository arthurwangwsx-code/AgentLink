import '../remote/remote_fs_service.dart';

final _validEnvName = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

/// Parses user-entered `KEY=VALUE` lines (ignoring blank lines and `#` comments)
/// into a validated environment variable map.
Map<String, String> parseEnvVarsBlock(String raw) {
  final out = <String, String>{};
  for (final line in raw.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final eq = trimmed.indexOf('=');
    if (eq <= 0) continue;
    final key = trimmed.substring(0, eq).trim();
    final value = trimmed.substring(eq + 1).trim();
    if (_validEnvName.hasMatch(key)) {
      out[key] = value;
    }
  }
  return out;
}

/// Formats an environment variable map back into `KEY=VALUE` lines for editing.
String formatEnvVarsBlock(Map<String, String> envVars) {
  if (envVars.isEmpty) return '';
  final keys = envVars.keys.toList()..sort();
  return keys.map((k) => '$k=${envVars[k]}').join('\n');
}

/// Builds a POSIX-safe `export ...;` command prefix for remote SSH commands.
/// Invalid variable names are dropped; every value is strictly single-quoted.
String buildRemoteEnvPrefix({
  String extraPath = '',
  Map<String, String> envVars = const {},
}) {
  final parts = <String>[];
  final cleanPath = extraPath.trim();
  if (cleanPath.isNotEmpty) {
    parts.add('export PATH=${posixShellQuote(cleanPath)}:"\$PATH"');
  }
  final keys = envVars.keys.where(_validEnvName.hasMatch).toList()..sort();
  for (final key in keys) {
    final val = envVars[key] ?? '';
    parts.add('export $key=${posixShellQuote(val)}');
  }
  if (parts.isEmpty) return '';
  return '${parts.join('; ')}; ';
}

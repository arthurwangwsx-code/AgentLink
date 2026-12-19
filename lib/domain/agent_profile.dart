import '../core/shell_quote.dart';

enum BackendProtocol {
  acp('acp'),
  codexJsonl('codex_jsonl'),
  claudeStreamJson('claude_stream_json');

  final String wireName;
  const BackendProtocol(this.wireName);

  static BackendProtocol parse(String? raw) {
    for (final value in values) {
      if (value.wireName == raw) return value;
    }
    return BackendProtocol.acp;
  }

  List<String> get defaultArgs => switch (this) {
    BackendProtocol.acp => const ['acp'],
    BackendProtocol.codexJsonl => const [],
    BackendProtocol.claudeStreamJson => const [],
  };
}

/// Strips redundant adapter-managed subcommands/flags that users may paste into
/// custom Codex or Claude command lines (e.g. `codex2 exec --json` or
/// `claude2 -p --output-format stream-json --verbose`), while preserving user
/// wrapper flags such as `--profile work` or `-c key=val`.
List<String> normalizeProtocolArgs(
  BackendProtocol protocol,
  List<String> rawArgs,
) {
  if (rawArgs.isEmpty) return const [];
  switch (protocol) {
    case BackendProtocol.acp:
      return List<String>.unmodifiable(rawArgs);
    case BackendProtocol.codexJsonl:
      final cleaned = <String>[];
      for (final arg in rawArgs) {
        if (arg == 'exec' ||
            arg == 'app-server' ||
            arg == '--json' ||
            arg == '--skip-git-repo-check' ||
            arg == '-') {
          continue;
        }
        cleaned.add(arg);
      }
      return List<String>.unmodifiable(cleaned);
    case BackendProtocol.claudeStreamJson:
      final cleaned = <String>[];
      for (var i = 0; i < rawArgs.length; i++) {
        final arg = rawArgs[i];
        if (arg == '-p' || arg == '--print' || arg == '--verbose') {
          continue;
        }
        if (arg == '--output-format') {
          if (i + 1 < rawArgs.length && rawArgs[i + 1] == 'stream-json') {
            i++;
            continue;
          }
        }
        if (arg == '--output-format=stream-json') {
          continue;
        }
        cleaned.add(arg);
      }
      return List<String>.unmodifiable(cleaned);
  }
}

class AgentProfile {
  final String title;
  final String executable;
  final String cwd;
  final List<String> args;
  final BackendProtocol protocol;
  final Map<String, String> envVars;
  final String configId;
  final bool persistentSessions;
  final String persistentScope;
  final bool foregroundOnly;

  const AgentProfile(
    this.title,
    this.executable,
    this.cwd, [
    this.args = const ['acp'],
    this.protocol = BackendProtocol.acp,
    this.envVars = const {},
    this.configId = '',
    this.persistentSessions = false,
    this.persistentScope = '',
    this.foregroundOnly = false,
  ]);

  String get command => buildExecCommand(cwd, executable, args);

  /// Validates [cwd], [executable] (absolute POSIX path or safe bare CLI name
  /// such as `codex2`), and [args] against injection / control chars.
  void validatePaths() {
    buildAgentExecCommand(
      cwd: cwd,
      executable: executable,
      args: args,
      envVars: envVars,
    );
  }

  AgentProfile copyWith({
    String? title,
    String? executable,
    String? cwd,
    List<String>? args,
    BackendProtocol? protocol,
    Map<String, String>? envVars,
    String? configId,
    bool? persistentSessions,
    String? persistentScope,
    bool? foregroundOnly,
  }) => AgentProfile(
    title ?? this.title,
    executable ?? this.executable,
    cwd ?? this.cwd,
    args ?? this.args,
    protocol ?? this.protocol,
    envVars ?? this.envVars,
    configId ?? this.configId,
    persistentSessions ?? this.persistentSessions,
    persistentScope ?? this.persistentScope,
    foregroundOnly ?? this.foregroundOnly,
  );

  Map<String, dynamic> toJson() => {
    'title': title,
    'executable': executable,
    'cwd': cwd,
    'args': args,
    'protocol': protocol.wireName,
    if (persistentSessions) 'persistentSessions': true,
    if (foregroundOnly) 'foregroundOnly': true,
    if (persistentScope.isNotEmpty) 'persistentScope': persistentScope,
    if (envVars.isNotEmpty) 'envVars': envVars,
    if (configId.isNotEmpty) 'configId': configId,
  };

  factory AgentProfile.fromJson(Map<String, dynamic> json) {
    final rawEnv = json['envVars'];
    final parsedEnv = <String, String>{};
    if (rawEnv is Map) {
      for (final e in rawEnv.entries) {
        final k = e.key.toString().trim();
        if (k.isNotEmpty) parsedEnv[k] = e.value.toString();
      }
    }
    return AgentProfile(
      json['title'] as String,
      json['executable'] as String,
      json['cwd'] as String,
      (json['args'] as List?)?.map((e) => e.toString()).toList() ??
          const ['acp'],
      BackendProtocol.parse(json['protocol'] as String?),
      parsedEnv,
      json['configId'] as String? ?? '',
      json['persistentSessions'] == true,
      json['persistentScope'] as String? ?? '',
      json['foregroundOnly'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AgentProfile &&
      other.title == title &&
      other.executable == executable &&
      other.cwd == cwd &&
      other.protocol == protocol &&
      other.configId == configId &&
      _listEquals(other.args, args) &&
      _mapEquals(other.envVars, envVars);

  @override
  int get hashCode => Object.hash(
    title,
    executable,
    cwd,
    protocol,
    configId,
    Object.hashAll(args),
    Object.hashAll(
      (envVars.keys.toList()..sort()).map((k) => Object.hash(k, envVars[k])),
    ),
  );

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _mapEquals(Map<String, String> a, Map<String, String> b) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (b[e.key] != e.value) return false;
    }
    return true;
  }
}

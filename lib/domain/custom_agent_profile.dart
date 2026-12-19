import 'agent_profile.dart';

enum DefaultModelPolicy {
  followLast('follow_last'),
  pinnedDefault('pinned_default');

  final String wireName;
  const DefaultModelPolicy(this.wireName);

  static DefaultModelPolicy parse(String? raw) {
    for (final value in values) {
      if (value.wireName == raw) return value;
    }
    return DefaultModelPolicy.followLast;
  }
}

/// Splits a shell-style command line into executable + args, respecting single
/// and double quotes (e.g. `goose acp --model "claude sonnet"`).
List<String> splitCommandLine(String line) {
  final words = <String>[];
  final word = StringBuffer();
  String? quote;
  var inWord = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (quote != null) {
      if (ch == quote) {
        quote = null;
      } else {
        word.write(ch);
      }
    } else if (ch == '"' || ch == "'") {
      quote = ch;
      inWord = true;
    } else if (ch.trim().isEmpty) {
      if (inWord) words.add(word.toString());
      word.clear();
      inWord = false;
    } else {
      word.write(ch);
      inWord = true;
    }
  }
  if (inWord) words.add(word.toString());
  return words;
}

/// Rejoins command words into a single display/editable command line.
String joinCommandLine(Iterable<String> words) => words
    .map(
      (w) => w.isNotEmpty && !w.contains(RegExp(r'''[\s'"]'''))
          ? w
          : (w.contains('"') ? "'$w'" : '"$w"'),
    )
    .join(' ');

class CustomAgentPreset {
  final String title;
  final BackendProtocol protocol;
  final String commandLine;

  const CustomAgentPreset({
    required this.title,
    required this.protocol,
    required this.commandLine,
  });
}

const List<CustomAgentPreset> builtInCustomAgentPresets = [
  CustomAgentPreset(
    title: 'AGY',
    protocol: BackendProtocol.acp,
    commandLine: 'agy acp',
  ),
  CustomAgentPreset(
    title: 'DSH',
    protocol: BackendProtocol.acp,
    commandLine: 'dsh acp',
  ),
  CustomAgentPreset(
    title: 'Codex CLI',
    protocol: BackendProtocol.codexJsonl,
    commandLine: 'codex',
  ),
  CustomAgentPreset(
    title: 'Codex 2',
    protocol: BackendProtocol.codexJsonl,
    commandLine: 'codex2',
  ),
  CustomAgentPreset(
    title: 'Claude Code',
    protocol: BackendProtocol.claudeStreamJson,
    commandLine: 'claude',
  ),
  CustomAgentPreset(
    title: 'Hermes',
    protocol: BackendProtocol.acp,
    commandLine: 'hermes acp',
  ),
  CustomAgentPreset(
    title: 'OpenClaw',
    protocol: BackendProtocol.acp,
    commandLine: 'openclaw acp',
  ),
  CustomAgentPreset(
    title: 'OpenCode',
    protocol: BackendProtocol.acp,
    commandLine: 'opencode acp',
  ),
  CustomAgentPreset(
    title: 'Goose',
    protocol: BackendProtocol.acp,
    commandLine: 'goose acp',
  ),
  CustomAgentPreset(
    title: 'Gemini CLI',
    protocol: BackendProtocol.acp,
    commandLine: 'gemini --experimental-acp',
  ),
  CustomAgentPreset(
    title: 'Qwen Code',
    protocol: BackendProtocol.acp,
    commandLine: 'qwen --experimental-acp',
  ),
  CustomAgentPreset(
    title: 'Pi',
    protocol: BackendProtocol.acp,
    commandLine: 'pi --acp',
  ),
];

/// User-defined Agent backend persisted per SSH host.
class CustomAgentConfig {
  final String id;
  final String hostKey;
  final String title;
  final BackendProtocol protocol;
  final String commandLine;
  final String cwd;
  final Map<String, String> envVars;

  const CustomAgentConfig({
    required this.id,
    required this.hostKey,
    required this.title,
    required this.protocol,
    required this.commandLine,
    this.cwd = '',
    this.envVars = const {},
  });

  AgentProfile toAgentProfile({String fallbackCwd = '/'}) {
    final parts = splitCommandLine(commandLine.trim());
    final exe = parts.isEmpty ? '' : parts.first;
    final rawArgs = parts.length > 1 ? parts.sublist(1) : protocol.defaultArgs;
    final args = normalizeProtocolArgs(protocol, rawArgs);
    final effectiveCwd = cwd.trim().isNotEmpty ? cwd.trim() : fallbackCwd;
    return AgentProfile(
      title.trim().isEmpty ? exe : title.trim(),
      exe,
      effectiveCwd,
      args,
      protocol,
      Map<String, String>.from(envVars),
      id,
    );
  }

  CustomAgentConfig copyWith({
    String? title,
    BackendProtocol? protocol,
    String? commandLine,
    String? cwd,
    Map<String, String>? envVars,
  }) => CustomAgentConfig(
    id: id,
    hostKey: hostKey,
    title: title ?? this.title,
    protocol: protocol ?? this.protocol,
    commandLine: commandLine ?? this.commandLine,
    cwd: cwd ?? this.cwd,
    envVars: envVars ?? this.envVars,
  );

  /// Creates a new unsaved draft cloned from an existing [CustomAgentConfig],
  /// assigning a fresh [id] so saving creates a sibling Agent entry.
  CustomAgentConfig cloneAsNew({String suffix = 'Copy', String? newId}) =>
      CustomAgentConfig(
        id: newId ?? 'ca_${DateTime.now().microsecondsSinceEpoch}',
        hostKey: hostKey,
        title: '$title ($suffix)',
        protocol: protocol,
        commandLine: commandLine,
        cwd: cwd,
        envVars: Map<String, String>.from(envVars),
      );

  /// Creates a new unsaved [CustomAgentConfig] draft cloned from a discovered
  /// [AgentProfile] on [hostKey] so users can quickly spin up another Agent
  /// variant (e.g. different repo directory, custom args, or env vars).
  static CustomAgentConfig cloneFromAgent({
    required String hostKey,
    required AgentProfile source,
    String suffix = 'Copy',
    String? newId,
  }) {
    final words = <String>[source.executable, ...source.args];
    return CustomAgentConfig(
      id: newId ?? 'ca_${DateTime.now().microsecondsSinceEpoch}',
      hostKey: hostKey,
      title: '${source.title} ($suffix)',
      protocol: source.protocol,
      commandLine: joinCommandLine(words),
      cwd: source.cwd,
      envVars: Map<String, String>.from(source.envVars),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'hostKey': hostKey,
    'title': title,
    'protocol': protocol.wireName,
    'commandLine': commandLine,
    if (cwd.isNotEmpty) 'cwd': cwd,
    if (envVars.isNotEmpty) 'envVars': envVars,
  };

  factory CustomAgentConfig.fromJson(Map<String, dynamic> json) {
    final rawEnv = json['envVars'];
    final env = <String, String>{};
    if (rawEnv is Map) {
      for (final e in rawEnv.entries) {
        final k = e.key.toString().trim();
        if (k.isNotEmpty) env[k] = e.value.toString();
      }
    }
    return CustomAgentConfig(
      id: json['id'] as String? ?? '',
      hostKey: json['hostKey'] as String? ?? '',
      title: json['title'] as String? ?? '',
      protocol: BackendProtocol.parse(json['protocol'] as String?),
      commandLine: json['commandLine'] as String? ?? '',
      cwd: json['cwd'] as String? ?? '',
      envVars: env,
    );
  }
}

/// Per-(hostKey, backendId) configuration overrides stored locally.
class AgentBackendConfig {
  final DefaultModelPolicy defaultPolicy;
  final String extraArgs;
  final bool? persistencePreference;
  final bool dedicatedCodex;
  bool get persistentSessions => persistencePreference == true;
  final Map<String, String> envVars;

  const AgentBackendConfig({
    this.defaultPolicy = DefaultModelPolicy.followLast,
    this.extraArgs = '',
    bool? persistentSessions,
    this.dedicatedCodex = false,
    this.envVars = const {},
  }) : persistencePreference = persistentSessions;

  AgentBackendConfig copyWith({
    DefaultModelPolicy? defaultPolicy,
    String? extraArgs,
    bool? persistentSessions,
    Map<String, String>? envVars,
  }) => AgentBackendConfig(
    defaultPolicy: defaultPolicy ?? this.defaultPolicy,
    extraArgs: extraArgs ?? this.extraArgs,
    persistentSessions: persistentSessions ?? persistencePreference,
    dedicatedCodex: dedicatedCodex,
    envVars: envVars ?? this.envVars,
  );

  Map<String, dynamic> toJson() => {
    'defaultPolicy': defaultPolicy.wireName,
    'persistentSessions': ?persistencePreference,
    if (dedicatedCodex) 'dedicatedCodex': true,
    if (extraArgs.isNotEmpty) 'extraArgs': extraArgs,
    if (envVars.isNotEmpty) 'envVars': envVars,
  };

  factory AgentBackendConfig.fromJson(Map<String, dynamic> json) {
    final rawEnv = json['envVars'];
    final env = <String, String>{};
    if (rawEnv is Map) {
      for (final e in rawEnv.entries) {
        final k = e.key.toString().trim();
        if (k.isNotEmpty) env[k] = e.value.toString();
      }
    }
    return AgentBackendConfig(
      defaultPolicy: DefaultModelPolicy.parse(json['defaultPolicy'] as String?),
      extraArgs: json['extraArgs'] as String? ?? '',
      dedicatedCodex: json['dedicatedCodex'] == true,
      persistentSessions: json['persistentSessions'] is bool
          ? json['persistentSessions'] as bool
          : null,
      envVars: env,
    );
  }
}

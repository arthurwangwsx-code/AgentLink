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

class AgentProfile {
  final String title;
  final String executable;
  final String cwd;
  final List<String> args;
  final BackendProtocol protocol;

  const AgentProfile(
    this.title,
    this.executable,
    this.cwd, [
    this.args = const ['acp'],
    this.protocol = BackendProtocol.acp,
  ]);

  String get command => buildExecCommand(cwd, executable, args);

  void validatePaths() {
    // Validates cwd, executable, and args against injection / control chars.
    buildExecCommand(cwd, executable, args);
  }

  Map<String, dynamic> toJson() => {
    'title': title,
    'executable': executable,
    'cwd': cwd,
    'args': args,
    'protocol': protocol.wireName,
  };

  factory AgentProfile.fromJson(Map<String, dynamic> json) => AgentProfile(
    json['title'] as String,
    json['executable'] as String,
    json['cwd'] as String,
    (json['args'] as List?)?.map((e) => e.toString()).toList() ?? const ['acp'],
    BackendProtocol.parse(json['protocol'] as String?),
  );

  @override
  bool operator ==(Object other) =>
      other is AgentProfile &&
      other.title == title &&
      other.executable == executable &&
      other.cwd == cwd &&
      other.protocol == protocol &&
      _listEquals(other.args, args);

  @override
  int get hashCode =>
      Object.hash(title, executable, cwd, protocol, Object.hashAll(args));

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

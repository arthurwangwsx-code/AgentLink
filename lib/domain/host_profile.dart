enum TransportKind {
  ssh('ssh');

  final String wireName;
  const TransportKind(this.wireName);

  static TransportKind parse(String? raw) {
    for (final value in values) {
      if (value.wireName == raw) return value;
    }
    return TransportKind.ssh;
  }
}

enum SshAuthMethod {
  password('password'),
  privateKey('private_key');

  final String wireName;
  const SshAuthMethod(this.wireName);

  static SshAuthMethod parse(String? raw) {
    for (final value in values) {
      if (value.wireName == raw) return value;
    }
    return SshAuthMethod.password;
  }
}

class HostEndpoint {
  final String host;
  final int port;
  final String label;

  const HostEndpoint({required this.host, this.port = 22, this.label = ''});

  bool get isValid =>
      RegExp(r'^[a-zA-Z0-9_.:-]{1,253}$').hasMatch(host) &&
      port > 0 &&
      port <= 65535;

  String get displayLabel =>
      label.trim().isNotEmpty ? label.trim() : '$host:$port';

  Map<String, dynamic> toJson() => {
    'host': host,
    'port': port,
    if (label.isNotEmpty) 'label': label,
  };

  factory HostEndpoint.fromJson(Map<String, dynamic> json) => HostEndpoint(
    host: json['host'] as String? ?? '',
    port: (json['port'] as num?)?.toInt() ?? 22,
    label: json['label'] as String? ?? '',
  );

  @override
  bool operator ==(Object other) =>
      other is HostEndpoint &&
      other.host == host &&
      other.port == port &&
      other.label == label;

  @override
  int get hashCode => Object.hash(host, port, label);
}

class HostProfile {
  final String host;
  final int port;
  final String user;
  final String fingerprint;
  final TransportKind transport;
  final String label;
  final SshAuthMethod authMethod;
  final bool rememberCredentials;
  final String defaultCwd;
  final String extraPath;
  final Map<String, String> envVars;
  final List<HostEndpoint> alternateEndpoints;
  final String? jumpHostKey;
  final String profileId;
  final String preferredAgentKey;
  final String group;
  final bool favorite;

  const HostProfile(
    this.host,
    this.port,
    this.user, [
    this.fingerprint = '',
    this.transport = TransportKind.ssh,
    this.label = '',
    this.authMethod = SshAuthMethod.password,
    this.rememberCredentials = false,
    this.defaultCwd = '',
    this.extraPath = '',
    this.envVars = const {},
    this.alternateEndpoints = const [],
    this.jumpHostKey,
    this.profileId = '',
    this.preferredAgentKey = '',
    this.group = '',
    this.favorite = false,
  ]);

  List<HostEndpoint> get allEndpoints => [
    HostEndpoint(host: host, port: port, label: 'Primary'),
    ...alternateEndpoints.where((e) => e.isValid),
  ];

  /// Stable unique key for this saved host profile.
  /// Legacy single-profile hosts keep `$host:$port/$user`; cloned/multi-profile
  /// hosts pointing to the same endpoint append `#$profileId` so they coexist.
  String get hostKey =>
      profileId.isEmpty ? '$host:$port/$user' : '$host:$port/$user#$profileId';

  String get endpointKey => '$host:$port/$user';

  String get poolKey => '$host:$port/$user/$fingerprint';

  String get displayLabel => label.trim().isNotEmpty ? label.trim() : host;

  bool get isValidEndpoint =>
      RegExp(r'^[a-zA-Z0-9_.:-]{1,253}$').hasMatch(host) &&
      RegExp(r'^[a-zA-Z0-9_.@-]{1,128}$').hasMatch(user) &&
      port > 0 &&
      port <= 65535;

  HostProfile copyWith({
    String? host,
    int? port,
    String? user,
    String? fingerprint,
    TransportKind? transport,
    String? label,
    SshAuthMethod? authMethod,
    bool? rememberCredentials,
    String? defaultCwd,
    String? extraPath,
    Map<String, String>? envVars,
    List<HostEndpoint>? alternateEndpoints,
    String? jumpHostKey,
    bool clearJumpHost = false,
    String? profileId,
    String? preferredAgentKey,
    String? group,
    bool? favorite,
  }) => HostProfile(
    host ?? this.host,
    port ?? this.port,
    user ?? this.user,
    fingerprint ?? this.fingerprint,
    transport ?? this.transport,
    label ?? this.label,
    authMethod ?? this.authMethod,
    rememberCredentials ?? this.rememberCredentials,
    defaultCwd ?? this.defaultCwd,
    extraPath ?? this.extraPath,
    envVars ?? this.envVars,
    alternateEndpoints ?? this.alternateEndpoints,
    clearJumpHost ? null : (jumpHostKey ?? this.jumpHostKey),
    profileId ?? this.profileId,
    preferredAgentKey ?? this.preferredAgentKey,
    group ?? this.group,
    favorite ?? this.favorite,
  );

  /// Creates a sibling host profile copy with a distinct [profileId] so it can
  /// be saved alongside the original host (even on the same IP/user/port).
  HostProfile cloneAsNew({required String copySuffix, String? newProfileId}) {
    final id = newProfileId ?? 'p_${DateTime.now().microsecondsSinceEpoch}';
    return copyWith(
      label: '$displayLabel ($copySuffix)',
      profileId: id,
      envVars: Map<String, String>.from(envVars),
      alternateEndpoints: List<HostEndpoint>.from(alternateEndpoints),
    );
  }

  HostProfile pinned(String value) => copyWith(fingerprint: value);

  HostProfile withLabel(String value) => copyWith(label: value.trim());

  Map<String, Object> toJson() => {
    'host': host,
    'user': user,
    'port': port,
    'fingerprint': fingerprint,
    'transport': transport.wireName,
    if (label.isNotEmpty) 'label': label,
    if (authMethod != SshAuthMethod.password) 'authMethod': authMethod.wireName,
    if (rememberCredentials) 'rememberCredentials': true,
    if (defaultCwd.isNotEmpty) 'defaultCwd': defaultCwd,
    if (extraPath.isNotEmpty) 'extraPath': extraPath,
    if (envVars.isNotEmpty) 'envVars': envVars,
    if (alternateEndpoints.isNotEmpty)
      'alternateEndpoints': alternateEndpoints.map((e) => e.toJson()).toList(),
    if (jumpHostKey != null && jumpHostKey!.isNotEmpty)
      'jumpHostKey': jumpHostKey!,
    if (profileId.isNotEmpty) 'profileId': profileId,
    if (group.isNotEmpty) 'group': group,
    if (favorite) 'favorite': true,
    if (preferredAgentKey.isNotEmpty) 'preferredAgentKey': preferredAgentKey,
  };

  factory HostProfile.fromJson(Map<String, dynamic> json) {
    final rawEnv = json['envVars'];
    final parsedEnv = <String, String>{};
    if (rawEnv is Map) {
      for (final entry in rawEnv.entries) {
        final k = entry.key.toString().trim();
        if (k.isNotEmpty) parsedEnv[k] = entry.value.toString();
      }
    }
    final rawAlt = (json['alternateEndpoints'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(HostEndpoint.fromJson)
        .where((e) => e.isValid)
        .toList();
    return HostProfile(
      json['host'] as String,
      json['port'] as int,
      json['user'] as String,
      json['fingerprint'] as String? ?? '',
      TransportKind.parse(json['transport'] as String?),
      json['label'] as String? ?? '',
      SshAuthMethod.parse(json['authMethod'] as String?),
      json['rememberCredentials'] == true,
      json['defaultCwd'] as String? ?? '',
      json['extraPath'] as String? ?? '',
      parsedEnv,
      rawAlt,
      json['jumpHostKey'] as String?,
      json['profileId'] as String? ?? '',
      json['preferredAgentKey'] as String? ?? '',
      json['group'] as String? ?? '',
      json['favorite'] == true,
    );
  }

  @override
  bool operator ==(Object other) {
    if (other is! HostProfile) return false;
    if (other.host != host ||
        other.port != port ||
        other.user != user ||
        other.fingerprint != fingerprint ||
        other.transport != transport ||
        other.label != label ||
        other.authMethod != authMethod ||
        other.rememberCredentials != rememberCredentials ||
        other.defaultCwd != defaultCwd ||
        other.extraPath != extraPath ||
        other.jumpHostKey != jumpHostKey ||
        other.group != group ||
        other.favorite != favorite ||
        other.profileId != profileId ||
        other.preferredAgentKey != preferredAgentKey ||
        other.envVars.length != envVars.length ||
        other.alternateEndpoints.length != alternateEndpoints.length) {
      return false;
    }
    for (final e in envVars.entries) {
      if (other.envVars[e.key] != e.value) return false;
    }
    for (var i = 0; i < alternateEndpoints.length; i++) {
      if (other.alternateEndpoints[i] != alternateEndpoints[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    host,
    port,
    user,
    fingerprint,
    transport,
    label,
    authMethod,
    rememberCredentials,
    defaultCwd,
    extraPath,
    jumpHostKey,
    profileId,
    preferredAgentKey,
    group,
    favorite,
    Object.hashAll(envVars.entries.map((e) => Object.hash(e.key, e.value))),
    Object.hashAll(alternateEndpoints),
  );
}

/// Authentication credential supporting SSH password or OpenSSH/PEM private key
/// (with optional passphrase).
class AuthCredential {
  final SshAuthMethod method;
  final String? password;
  final String? privateKeyPem;
  final String? passphrase;

  const AuthCredential.password(this.password)
    : method = SshAuthMethod.password,
      privateKeyPem = null,
      passphrase = null;

  const AuthCredential.privateKey(this.privateKeyPem, {this.passphrase})
    : method = SshAuthMethod.privateKey,
      password = null;

  const AuthCredential.none()
    : method = SshAuthMethod.password,
      password = null,
      privateKeyPem = null,
      passphrase = null;

  bool get hasSecret => switch (method) {
    SshAuthMethod.password => password != null && password!.isNotEmpty,
    SshAuthMethod.privateKey =>
      privateKeyPem != null && privateKeyPem!.trim().isNotEmpty,
  };
}

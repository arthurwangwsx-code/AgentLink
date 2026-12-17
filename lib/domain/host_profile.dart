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

class HostProfile {
  final String host;
  final int port;
  final String user;
  final String fingerprint;
  final TransportKind transport;

  const HostProfile(
    this.host,
    this.port,
    this.user, [
    this.fingerprint = '',
    this.transport = TransportKind.ssh,
  ]);

  String get hostKey => '$host:$port/$user';

  String get poolKey => '$host:$port/$user/$fingerprint';

  bool get isValidEndpoint =>
      RegExp(r'^[a-zA-Z0-9_.:-]{1,253}$').hasMatch(host) &&
      RegExp(r'^[a-zA-Z0-9_.@-]{1,128}$').hasMatch(user) &&
      port > 0 &&
      port <= 65535;

  HostProfile pinned(String value) =>
      HostProfile(host, port, user, value, transport);

  Map<String, Object> toJson() => {
    'host': host,
    'user': user,
    'port': port,
    'fingerprint': fingerprint,
    'transport': transport.wireName,
  };

  factory HostProfile.fromJson(Map<String, dynamic> json) => HostProfile(
    json['host'] as String,
    json['port'] as int,
    json['user'] as String,
    json['fingerprint'] as String? ?? '',
    TransportKind.parse(json['transport'] as String?),
  );

  @override
  bool operator ==(Object other) =>
      other is HostProfile &&
      other.host == host &&
      other.port == port &&
      other.user == user &&
      other.fingerprint == fingerprint &&
      other.transport == transport;

  @override
  int get hashCode => Object.hash(host, port, user, fingerprint, transport);
}

/// Memory-only authentication credential. Kept extensible for future key auth.
class AuthCredential {
  final String? password;
  const AuthCredential.password(this.password);
  const AuthCredential.none() : password = null;

  bool get hasSecret => password != null && password!.isNotEmpty;
}

export 'backends/acp_adapter.dart' show AcpAdapter, AcpSession, acpFrames;
export 'backends/discovery_registry.dart' show discoverCommand, parseDiscovery;
export 'core/errors.dart' show LinkIssue;
export 'core/shell_quote.dart' show shellQuote;
export 'domain/agent_profile.dart' show AgentProfile, BackendProtocol;
export 'domain/host_profile.dart' show AuthCredential, HostProfile, TransportKind;
export 'transport/ssh/fingerprint.dart' show fingerprintMatches;

import 'backends/acp_adapter.dart';
import 'backends/discovery_registry.dart';
import 'core/shell_quote.dart';
import 'domain/agent_profile.dart';
import 'domain/host_profile.dart';
import 'transport/ssh/ssh_connection_pool.dart';
import 'transport/ssh/ssh_transport.dart';

typedef HostTarget = HostProfile;
typedef AgentTarget = AgentProfile;

String quote(String value) => shellQuote(value);

class SshLink {
  static Future<void> check(HostTarget host, String? password) async {
    final pool = SshConnectionPool();
    try {
      if (password == null) {
        await pool.verifyOnly(host);
      } else {
        await pool.acquire(host, AuthCredential.password(password));
      }
    } finally {
      await pool.dispose();
    }
  }

  static Future<List<AgentTarget>> discover(
    HostTarget host,
    String password,
  ) async {
    final transport = SshTransport();
    try {
      return await const DiscoveryRegistry().discover(
        transport,
        host,
        AuthCredential.password(password),
      );
    } finally {
      await transport.disconnectAll();
    }
  }

  static Future<AcpSession> openAgent(
    HostTarget host,
    String password,
    AgentTarget agent,
  ) async {
    final transport = SshTransport();
    final session = await const AcpAdapter().open(
      transport: transport,
      host: host,
      credential: AuthCredential.password(password),
      agent: agent,
    );
    return session as AcpSession;
  }
}

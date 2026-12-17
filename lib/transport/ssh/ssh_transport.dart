import '../../domain/connection_metrics.dart';
import '../../domain/host_profile.dart';
import '../chat_transport.dart';
import 'ssh_connection_pool.dart';

class SshTransport implements ChatTransport, PtyCapableTransport {
  final SshConnectionPool pool;

  SshTransport({SshConnectionPool? pool}) : pool = pool ?? SshConnectionPool();

  @override
  TransportKind get kind => TransportKind.ssh;

  @override
  Stream<String> get onConnectionLost => pool.onConnectionLost;

  @override
  Future<void> verifyHost(HostProfile host) => pool.verifyOnly(host.pinned(''));

  @override
  Future<LatencySnapshot> ensureConnected(
    HostProfile host,
    AuthCredential credential,
  ) async {
    final (_, latency) = await pool.acquire(host, credential);
    return latency;
  }

  @override
  Future<TransportChannel> openCommand(
    HostProfile host,
    AuthCredential credential,
    String command,
  ) => pool.openCommand(host, credential, command);

  @override
  Future<PtyChannel> openShellPty(
    HostProfile host,
    AuthCredential credential, {
    required int cols,
    required int rows,
  }) => pool.openShellPty(host, credential, cols: cols, rows: rows);

  @override
  Future<LatencySnapshot?> ping(HostProfile host) => pool.ping(host);

  @override
  Future<void> probeAllNow() => pool.probeAllNow();

  @override
  LatencySnapshot? latestLatency(HostProfile host) => pool.latestLatency(host);

  @override
  Future<void> disconnect(String hostKey) => pool.evict(hostKey);

  @override
  Future<void> disconnectAll() => pool.closeAll();
}

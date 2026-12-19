import '../transport/catalog_reads.dart';
import '../domain/agent_quota_target.dart';
export '../domain/agent_quota_target.dart';
import '../backends/host_runtime.dart';
import '../backends/hosted_acp_runtime.dart';
import '../core/shell_quote.dart';

import 'package:flutter/foundation.dart';

import '../backends/codex_adapter.dart';
import '../domain/agent_profile.dart';
import '../domain/quota_models.dart';
import 'connection_controller.dart' hide HostRuntime;

class QuotaController extends ChangeNotifier {
  final _snapshots = <String, AgentQuotaSnapshot>{};
  final _refreshing = <String>{};
  final _failed = <String>{};
  final _revisions = <String, int>{};
  bool _disposed = false;

  AgentQuotaSnapshot? snapshot(AgentQuotaTarget target) =>
      _snapshots[target.key];
  bool refreshing(AgentQuotaTarget target) => _refreshing.contains(target.key);
  bool failed(AgentQuotaTarget target) => _failed.contains(target.key);

  void observe(AgentQuotaTarget target, AgentQuotaSnapshot? update) {
    if (_disposed) return;
    CatalogReads.shared.invalidate(
      target.host.poolKey,
      scope: target.key,
      kind: CatalogKind.quota,
    );
    _revisions.update(target.key, (value) => value + 1, ifAbsent: () => 1);
    if (update == null) {
      _snapshots.remove(target.key);
    } else {
      _snapshots[target.key] = _snapshots[target.key]?.merge(update) ?? update;
      _failed.remove(target.key);
    }
    notifyListeners();
  }

  static bool supported(AgentQuotaTarget target) =>
      target.agent.protocol == BackendProtocol.codexJsonl ||
      HostedAcpRuntime.supports(target.agent);

  Future<void> refresh(
    ConnectionController connection,
    AgentQuotaTarget target, {
    bool force = true,
  }) async {
    if (_disposed ||
        connection.isDemoMode ||
        !supported(target) ||
        target.host.fingerprint.isEmpty ||
        !_refreshing.add(target.key)) {
      return;
    }
    final revision = _revisions[target.key];
    _failed.remove(target.key);
    notifyListeners();
    try {
      final credential = await connection.credentialForHost(target.host);
      if (_disposed ||
          !credential.hasSecret ||
          connection.resolveHost(target.host.hostKey)?.poolKey !=
              target.host.poolKey) {
        throw StateError('Host unavailable');
      }
      final transport = connection.transports.resolve(target.host.transport);
      final agent = target.agent;
      final result = await CatalogReads.shared.read<AgentQuotaSnapshot?>(
        (host: target.host.poolKey, scope: target.key, kind: CatalogKind.quota),
        () async {
          if (_disposed ||
              connection.resolveHost(target.host.hostKey)?.poolKey !=
                  target.host.poolKey) {
            return null;
          }
          if (HostedAcpRuntime.supports(agent)) {
            final data = await HostRuntime.request(
              transport,
              target.host,
              credential,
              buildAgentExecCommand(
                cwd: agent.cwd,
                executable: agent.executable,
                args: ['usage', '--json'],
                extraPath: target.host.extraPath,
                envVars: {...target.host.envVars, ...agent.envVars},
              ),
            );
            return AgentQuotaSnapshot.antigravity(data as Map);
          }
          return const CodexAdapter().probeQuota(
            transport: connection.transports.resolve(target.host.transport),
            host: target.host,
            credential: credential,
            agent: target.agent,
          );
        },
        force: force,
      );
      if (!_disposed && revision == _revisions[target.key]) {
        if (result == null || result.windows.isEmpty) {
          _failed.add(target.key);
        } else {
          _snapshots[target.key] = result;
        }
      }
    } catch (_) {
      if (!_disposed && revision == _revisions[target.key]) {
        _failed.add(target.key);
      }
    } finally {
      _refreshing.remove(target.key);
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

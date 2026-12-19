import 'dart:async';

import '../domain/agent_capabilities.dart';
import '../domain/agent_profile.dart';
import '../domain/attachment_models.dart';
import '../domain/host_profile.dart';
import '../domain/stream_events.dart';
import '../domain/quota_models.dart';
import '../transport/chat_transport.dart';
import 'acp_adapter.dart';
import 'claude_code_adapter.dart';
import 'codex_adapter.dart';

abstract class AgentSession {
  String? get remoteSessionId;
  bool get isClosed;
  AgentCapabilities get capabilities;
  Stream<AgentStreamEvent> get events;

  Future<String> sendTurn(
    AgentTurnInput input, {
    void Function(String text)? onDelta,
    void Function(String sessionId)? onSessionBound,
  });

  /// Convenience text-only wrapper preserving backward compatibility.
  Future<String> send(
    String prompt,
    void Function(String text) onDelta, {
    void Function(String sessionId)? onSessionBound,
  }) => sendTurn(
    AgentTurnInput(text: prompt),
    onDelta: onDelta,
    onSessionBound: onSessionBound,
  );

  Future<AgentCapabilities> setModel(String modelId) async => capabilities;
  Future<AgentCapabilities> setEffort(String? effortId) async => capabilities;
  Future<AgentCapabilities> setMode(String modeId) async => capabilities;

  Future<void> respondPermission(
    String requestId,
    PermissionDecision decision,
  ) async {}

  Future<void> answerQuestion(String requestId, List<String> answers) async {}

  Future<AgentQuotaSnapshot?> refreshQuota() async => null;

  Future<bool> cancel();

  Future<void> close();
}

/// Selected-profile availability check. May deploy the bundled runtime, but never submit a turn.
abstract interface class RuntimeDiscovery {
  Future<bool> hasRunningService(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    AgentProfile agent,
  );
}

abstract class AgentBackendAdapter {
  BackendProtocol get protocol;

  Future<AgentSession> open({
    required ChatTransport transport,
    required HostProfile host,
    required AuthCredential credential,
    required AgentProfile agent,
    String? resumeSessionId,
    BackendDefaults? defaults,
    bool strictDenyPermissions = false,
  });
}

class BackendAdapterRegistry {
  final Map<BackendProtocol, AgentBackendAdapter> _adapters;

  BackendAdapterRegistry({Map<BackendProtocol, AgentBackendAdapter>? adapters})
    : _adapters =
          adapters ??
          {
            BackendProtocol.acp: const AcpAdapter(),
            BackendProtocol.codexJsonl: const CodexAdapter(),
            BackendProtocol.claudeStreamJson: const ClaudeCodeAdapter(),
          };

  AgentBackendAdapter resolve(BackendProtocol protocol) {
    final adapter = _adapters[protocol];
    if (adapter == null) {
      throw UnsupportedError('Adapter not registered: ${protocol.wireName}');
    }
    return adapter;
  }
}

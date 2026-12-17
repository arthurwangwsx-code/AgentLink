import '../domain/agent_profile.dart';
import '../domain/host_profile.dart';
import '../transport/chat_transport.dart';
import 'acp_adapter.dart';
import 'claude_code_adapter.dart';
import 'codex_adapter.dart';

abstract class AgentSession {
  String? get remoteSessionId;
  bool get isClosed;

  Future<String> send(
    String prompt,
    void Function(String text) onDelta, {
    void Function(String sessionId)? onSessionBound,
  });

  Future<bool> cancel();

  Future<void> close();
}

abstract class AgentBackendAdapter {
  BackendProtocol get protocol;

  Future<AgentSession> open({
    required ChatTransport transport,
    required HostProfile host,
    required AuthCredential credential,
    required AgentProfile agent,
    String? resumeSessionId,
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

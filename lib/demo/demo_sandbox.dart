import 'dart:async';

import '../backends/agent_adapter.dart';
import '../domain/agent_capabilities.dart';
import '../domain/agent_profile.dart';
import '../domain/attachment_models.dart';
import '../domain/chat_models.dart';
import '../domain/host_profile.dart';

/// Offline interactive sandbox for first-time users and App Store / Google Play
/// reviewers without requiring a live SSH server.
class DemoSandbox {
  static const String macHostProfileId = 'demo_mac_studio';
  static const String gpuHostProfileId = 'demo_gpu_server';

  static const HostProfile demoHostMac = HostProfile(
    '100.64.0.10',
    22,
    'demo',
    'SHA256:DEMO000000000000000000000000000000000000001',
    TransportKind.ssh,
    'Demo Mac Studio',
    SshAuthMethod.privateKey,
    false,
    '/Users/demo/workspace/agentlink',
    '',
    {},
    [],
    null,
    macHostProfileId,
  );

  static const HostProfile demoHostGpu = HostProfile(
    '100.64.0.22',
    22,
    'demo',
    'SHA256:DEMO000000000000000000000000000000000000002',
    TransportKind.ssh,
    'Demo GPU Server',
    SshAuthMethod.privateKey,
    false,
    '/srv/demo/inference',
    '',
    {},
    [],
    null,
    gpuHostProfileId,
  );

  static const List<HostProfile> demoHosts = [demoHostMac, demoHostGpu];

  static const AgentProfile codexDemo = AgentProfile(
    'Codex',
    '/usr/local/bin/codex',
    '/Users/demo/workspace/agentlink',
    ['exec', '--json'],
    BackendProtocol.codexJsonl,
  );

  static const AgentProfile claudeDemo = AgentProfile(
    'Claude Code',
    '/usr/local/bin/claude',
    '/Users/demo/workspace/agentlink',
    ['-p'],
    BackendProtocol.claudeStreamJson,
  );

  static const AgentProfile agyDemo = AgentProfile(
    'AGY',
    '/usr/local/bin/agy',
    '/Users/demo/workspace/agentlink',
    ['acp'],
    BackendProtocol.acp,
  );

  static const AgentProfile hermesDemo = AgentProfile(
    'Hermes',
    '/usr/local/bin/hermes',
    '/srv/demo/inference',
    ['acp'],
    BackendProtocol.acp,
  );

  static const AgentProfile openClawDemo = AgentProfile(
    'OpenClaw',
    '/usr/local/bin/openclaw',
    '/srv/demo/inference',
    ['acp'],
    BackendProtocol.acp,
  );

  static bool isDemoHostKey(String? hostKey) =>
      hostKey == demoHostMac.hostKey || hostKey == demoHostGpu.hostKey;

  static List<AgentProfile> agentsForHost(String hostKey) {
    if (hostKey == demoHostGpu.hostKey) {
      return const [hermesDemo, openClawDemo];
    }
    return const [codexDemo, claudeDemo, agyDemo];
  }

  static AgentCapabilities initialCapabilities() => const AgentCapabilities(
    models: [
      ModelOption(
        id: 'gpt-6-luna',
        label: 'GPT-6 Luna',
        supportedEfforts: [
          EffortOption(id: 'low', label: 'Low'),
          EffortOption(id: 'medium', label: 'Medium'),
          EffortOption(id: 'high', label: 'High'),
          EffortOption(id: 'xhigh', label: 'XHigh'),
        ],
        defaultEffortId: 'medium',
      ),
      ModelOption(
        id: 'claude-4-5-sonnet',
        label: 'Claude 4.5 Sonnet',
        supportedEfforts: [
          EffortOption(id: 'low', label: 'Low'),
          EffortOption(id: 'medium', label: 'Medium'),
          EffortOption(id: 'high', label: 'High'),
        ],
        defaultEffortId: 'high',
      ),
      ModelOption(
        id: 'gemini-3-pro',
        label: 'Gemini 3 Pro',
        supportedEfforts: [
          EffortOption(id: 'medium', label: 'Medium'),
          EffortOption(id: 'high', label: 'High'),
        ],
        defaultEffortId: 'high',
      ),
    ],
    efforts: [
      EffortOption(id: 'low', label: 'Low'),
      EffortOption(id: 'medium', label: 'Medium'),
      EffortOption(id: 'high', label: 'High'),
      EffortOption(id: 'xhigh', label: 'XHigh'),
    ],
    modes: [
      ModeOption(id: 'auto', label: 'Auto'),
      ModeOption(id: 'read-only', label: 'Read-only'),
      ModeOption(id: 'plan', label: 'Plan'),
      ModeOption(id: 'full-access', label: 'Full access', isRisky: true),
    ],
    currentModelId: 'gpt-6-luna',
    currentEffortId: 'medium',
    currentModeId: 'auto',
    images: ImageCapabilities(supported: true),
    supportsPlanMode: true,
  );
}

/// Deterministic offline [AgentSession] used in Demo Mode.
class DemoAgentSession extends AgentSession {
  final HostProfile host;
  final AgentProfile agent;
  final Duration stepDelay;
  final _events = StreamController<AgentStreamEvent>.broadcast();

  AgentCapabilities _capabilities;
  bool _closed = false;
  bool _cancelled = false;
  int _turnSeq = 0;

  DemoAgentSession({
    required this.host,
    required this.agent,
    this.stepDelay = const Duration(milliseconds: 35),
    AgentCapabilities? initialCapabilities,
  }) : _capabilities = initialCapabilities ?? DemoSandbox.initialCapabilities();

  @override
  String? get remoteSessionId => 'demo-session-${host.profileId}-${agent.title}';

  @override
  bool get isClosed => _closed;

  @override
  AgentCapabilities get capabilities => _capabilities;

  @override
  Stream<AgentStreamEvent> get events => _events.stream;

  @override
  Future<AgentCapabilities> setModel(String modelId) async {
    _capabilities = _capabilities.copyWith(currentModelId: modelId);
    if (!_events.isClosed) {
      _events.add(CapabilitiesChangedEvent(_capabilities));
    }
    return _capabilities;
  }

  @override
  Future<AgentCapabilities> setEffort(String? effortId) async {
    _capabilities = _capabilities.copyWith(
      currentEffortId: effortId,
      clearEffort: effortId == null,
    );
    if (!_events.isClosed) {
      _events.add(CapabilitiesChangedEvent(_capabilities));
    }
    return _capabilities;
  }

  @override
  Future<AgentCapabilities> setMode(String modeId) async {
    _capabilities = _capabilities.copyWith(currentModeId: modeId);
    if (!_events.isClosed) {
      _events.add(CapabilitiesChangedEvent(_capabilities));
    }
    return _capabilities;
  }

  @override
  Future<String> sendTurn(
    AgentTurnInput input, {
    void Function(String text)? onDelta,
    void Function(String sessionId)? onSessionBound,
  }) async {
    _cancelled = false;
    final turnId = ++_turnSeq;
    onSessionBound?.call(remoteSessionId!);

    if (!_events.isClosed) {
      _events.add(
        ThinkingDeltaEvent(
          'Inspecting `${agent.cwd}` on ${host.displayLabel} '
          'using ${_capabilities.currentModelLabel ?? "GPT-6 Luna"}…',
        ),
      );
      _events.add(
        ToolCallUpdateEvent(
          ToolCallState(
            id: 'demo_tool_$turnId',
            verb: 'Run',
            summary: 'Inspect workspace & check git status',
            status: ToolCallStatus.running,
            argsJson: 'git status --short && ls -la ${agent.cwd}',
          ),
        ),
      );
    }

    if (stepDelay > Duration.zero) {
      await Future<void>.delayed(stepDelay);
    }
    if (_closed || _cancelled) return 'cancelled';

    if (!_events.isClosed) {
      _events.add(
        ToolCallUpdateEvent(
          ToolCallState(
            id: 'demo_tool_$turnId',
            verb: 'Run',
            summary: 'Inspect workspace & check git status',
            status: ToolCallStatus.completed,
            argsJson: 'git status --short && ls -la ${agent.cwd}',
            output: 'M lib/main.dart\nAll checks clean (demo sandbox).',
          ),
        ),
      );
      _events.add(
        TurnDiffSummaryEvent(const [
          FileDiffSummary(
            path: 'lib/app_demo.dart',
            addedLines: 12,
            removedLines: 3,
            unifiedDiff:
                '@@ -1,5 +1,14 @@\n'
                '-// Offline placeholder\n'
                '+// Demo patch preview from AgentLink Sandbox\n'
                '+void main() {\n'
                '+  print("Connected via private SSH");\n'
                '+}\n',
          ),
        ]),
      );
    }

    final promptPreview = input.text.trim().isEmpty
        ? '(attachment)'
        : input.text.trim();
    final chunks = [
      '**[Demo · ${host.displayLabel} · ${agent.title}]**\n\n',
      'Received your request: _"$promptPreview"_\n\n',
      'Here is what you can try in this offline sandbox:\n',
      '- **Multi-Host Switch**: Swipe from the left edge to switch between `Demo Mac Studio` and `Demo GPU Server`.\n',
      '- **Model & Effort**: Tap `${_capabilities.currentModelLabel ?? "GPT-6 Luna"}` in the header to switch models.\n',
      '- **Code & Diff Cards**: Expand the tool step or diff chip above to inspect changes.\n\n',
      '```bash\n# Connect your own Mac/Linux host anytime:\nssh <user>@<tailscale-ip>\n```\n',
    ];

    for (final chunk in chunks) {
      if (_closed || _cancelled) return 'cancelled';
      onDelta?.call(chunk);
      if (stepDelay > Duration.zero) {
        await Future<void>.delayed(stepDelay);
      }
    }

    if (!_events.isClosed) {
      _events.add(
        UsageUpdateEvent(
          TokenUsageSnapshot(
            inputTokens: 420 + turnId * 30,
            outputTokens: 185,
            cachedTokens: 256,
            contextUsed: 605 + turnId * 30,
            contextWindow: 200000,
          ),
        ),
      );
    }
    // Allow broadcast stream listeners to drain before turn completion.
    await Future<void>.delayed(Duration.zero);
    return 'end_turn';
  }

  @override
  Future<bool> cancel() async {
    _cancelled = true;
    return true;
  }

  @override
  Future<void> close() async {
    _closed = true;
    if (!_events.isClosed) {
      await _events.close();
    }
  }
}

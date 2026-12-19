import 'package:agent_chat_flutter/backends/codex_runtime.dart';
import 'package:agent_chat_flutter/domain/agent_capabilities.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const a = HostProfile('a.invalid', 22, 'qa', 'pin-a');
  const b = HostProfile('b.invalid', 22, 'qa', 'pin-b');
  const agent = AgentProfile(
    'Codex',
    '/bin/codex',
    '/qa',
    [],
    BackendProtocol.codexJsonl,
  );
  const cached = AgentCapabilities(
    models: [ModelOption(id: 'old', label: 'old')],
    currentModelId: 'old',
  );
  const live = AgentCapabilities(
    models: [ModelOption(id: 'new', label: 'new')],
    currentModelId: 'new',
  );

  test(
    'cold cache is bound to SSH pin, account and host; live update wins',
    () async {
      SharedPreferences.setMockInitialValues({});
      final seed = ConnectionController()..verifiedHost = a;
      seed.selectAgent(agent);
      seed.onCapabilitiesUpdated(cached);
      await Future<void>.delayed(Duration.zero);
      seed.dispose();
      final c = ConnectionController();
      addTearDown(c.dispose);
      c.prepareCapabilities(
        a,
        agent.copyWith(
          persistentSessions: true,
          persistentScope: const NativeCodexRuntimeProvider().scopeIdentity(
            a,
            agent,
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(c.showingCachedCapabilities, isTrue);
      expect(c.currentCapabilities.currentModelId, 'old');
      for (final pair in [
        (a.pinned('rotated'), agent),
        (a.copyWith(envVars: const {'CODEX_HOME': 'other'}), agent),
        (b, agent),
        (a, agent.copyWith(configId: 'other')),
      ]) {
        c.prepareCapabilities(a, agent);
        c.prepareCapabilities(pair.$1, pair.$2);
        await Future<void>.delayed(Duration.zero);
        expect(c.currentCapabilities.currentModelId, isNull);
      }
      c.prepareCapabilities(a, agent);
      c.onCapabilitiesUpdated(live);
      await Future<void>.delayed(Duration.zero);
      expect(c.showingCachedCapabilities, isFalse);
      expect(c.currentCapabilities.currentModelId, 'new');
    },
  );
}

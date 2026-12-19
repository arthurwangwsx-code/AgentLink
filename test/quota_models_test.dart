import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/chat_models.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/domain/quota_models.dart';
import 'package:agent_chat_flutter/state/quota_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Codex quota parses all buckets and merges a scoped push update', () {
    final snapshot = AgentQuotaSnapshot.codex({
      'rateLimits': {
        'limitId': 'codex',
        'primary': {'usedPercent': 80},
      },
      'rateLimitsByLimitId': {
        'codex': {
          'primary': {'usedPercent': 25},
          'secondary': {'usedPercent': 70, 'windowDurationMins': 10080},
        },
        'extra': {
          'primary': {'usedPercent': 10},
        },
      },
      'account': {'email': 'do-not-display@example.test'},
    }, plan: 'plus');
    expect(snapshot.windows.map((window) => window.usedFraction), [
      .25,
      .7,
      .1,
    ]);
    expect(snapshot.windows[1].minutes, 10080);
    final update = AgentQuotaSnapshot.codex({
      'rateLimits': {
        'limitId': 'extra',
        'primary': {'usedPercent': 98},
      },
    });
    final merged = snapshot.merge(update);
    expect(merged.plan, 'plus');
    expect(merged.windows.map((window) => window.usedFraction), [.25, .7, .98]);
  });

  test('Claude limit warning expires without understating a rejection', () {
    final quota = AgentQuotaSnapshot.claude({
      'status': 'rejected',
      'resetsAt': 2000000000,
    });
    final window = quota.windows.single;
    expect(window.usedFraction, isNull);
    expect(window.isLow(DateTime.utc(2029)), isTrue);
    expect(window.isLow(DateTime.utc(2040)), isFalse);
  });

  test('quota observations cannot cross host or custom CLI account scope', () {
    const first = HostProfile('host-a.test', 22, 'test', 'SHA256:a');
    const second = HostProfile('host-b.test', 22, 'test', 'SHA256:b');
    const main = AgentProfile(
      'Codex',
      'codex',
      '/repo',
      [],
      BackendProtocol.codexJsonl,
    );
    final wrapper = main.copyWith(
      executable: 'codex2',
      envVars: {'CODEX_HOME': '/custom'},
    );
    final controller = QuotaController();
    addTearDown(controller.dispose);
    final target = AgentQuotaTarget(first, main);
    controller.observe(
      target,
      AgentQuotaSnapshot.codex({
        'rateLimits': {
          'primary': {'usedPercent': 65},
        },
      }),
    );
    expect(controller.snapshot(AgentQuotaTarget(first, main)), isNotNull);
    expect(controller.snapshot(AgentQuotaTarget(first, wrapper)), isNull);
    expect(controller.snapshot(AgentQuotaTarget(second, main)), isNull);
    controller.observe(target, null);
    expect(controller.snapshot(target), isNull);
  });

  test(
    'recorded usage survives local serialization and older archives still load',
    () {
      final message = ChatMessage(false, 'reply');
      expect(message.clone().turnUsage, isNull);
      message.turnUsage = const TokenUsageSnapshot(
        inputTokens: 10,
        outputTokens: 5,
        costUsd: .02,
      );
      expect(message.clone().turnUsage?.totalTokens, 15);
      expect(message.clone().turnUsage?.costUsd, .02);
    },
  );
}

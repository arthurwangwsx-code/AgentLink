part of 'chat_controller.dart';

enum CapabilitySource { phone, native, reported }

class AgentDescriptor {
  final String id, label, host;
  final CapabilitySource source;
  const AgentDescriptor(this.id, this.label, this.host, this.source);
}

class ContextSnapshot {
  final int? used, window;
  final bool estimated;
  const ContextSnapshot(this.used, this.window, this.estimated);
  double? get fraction => used == null || window == null || window! <= 0
      ? null
      : (used! / window!).clamp(0.0, 1.0);
}

class SessionControls {
  final AgentDescriptor agent;
  final AgentCapabilities capabilities;
  final AccessLevel level;
  final bool plan, canPlan, canElevate;
  final ContextSnapshot context;
  final List<ToolScope> workspaces;
  const SessionControls(
    this.agent,
    this.capabilities,
    this.level,
    this.plan,
    this.canPlan,
    this.canElevate,
    this.context,
    this.workspaces,
  );
}

extension UnifiedSession on ChatController {
  SessionControls get controlsSnapshot {
    final c = activeConversation;
    final session = _activeRuntime?.session;
    final caps = local
        ? AgentCapabilities(
            currentModelId: c?.modelId,
            images: const ImageCapabilities(supported: true),
            supportsPlanMode: true,
          )
        : session?.capabilities ?? connection.currentCapabilities;
    final usage = c?.latestUsage;
    final primary = toolScope;
    final strict = connection.permissionPolicy.isStrictDeny;
    final preset = activePermissionPreset;
    final eligible =
        local &&
        c?.modeId == "standard" &&
        !strict &&
        primary != null &&
        primary.modify &&
        primary.matches(connection.savedHosts[primary.host.hostKey]);
    final level = strict
        ? AccessLevel.read
        : _levels[activeId] ??
              (local
                  ? primary?.level ?? AccessLevel.ask
                  : preset == ChatPermissionPreset.readOnly
                  ? AccessLevel.read
                  : connection.permissionPolicy.isAutoApprove
                  ? AccessLevel.smart
                  : AccessLevel.ask);
    return SessionControls(
      AgentDescriptor(
        activeId,
        c?.agentTitle ?? connection.selectedAgent?.title ?? 'Agent',
        c?.hostLabel ?? '',
        local
            ? CapabilitySource.phone
            : session is WriteRestriction
            ? CapabilitySource.native
            : CapabilitySource.reported,
      ),
      caps,
      level == AccessLevel.full && !eligible ? AccessLevel.ask : level,
      local ? c?.modeId == 'plan' : caps.currentModeId == 'plan',
      caps.supportsPlanMode &&
          (local ||
              session != null &&
                  !session.isClosed &&
                  identical(connection.activeSession, session)),
      eligible,
      ContextSnapshot(
        usage?.contextUsed,
        usage?.contextWindow,
        usage?.estimated ?? false,
      ),
      [?primary, ...?primary?.additional],
    );
  }

  void changeAccess(AccessLevel level) {
    if (activeConversation == null ||
        running ||
        connection.permissionPolicy.isStrictDeny ||
        level == AccessLevel.full && !controlsSnapshot.canElevate) {
      return;
    }
    if (local) {
      final scope = toolScope;
      configureLocal(
        mode: activeConversation!.modeId ?? 'standard',
        scope: scope,
        level: level,
      );
    } else {
      setPermissionPreset(
        level == AccessLevel.read
            ? ChatPermissionPreset.readOnly
            : ChatPermissionPreset.workspaceEdit,
      );
      _levels[activeId] = level;
      _notify();
    }
  }

  Future<bool> planMode(bool enabled) async {
    if (running || readOnlyRemote || !controlsSnapshot.canPlan) return false;
    if (local) {
      configureLocal(
        mode: enabled ? 'plan' : 'standard',
        scope: toolScope,
        level: controlsSnapshot.level == AccessLevel.full
            ? AccessLevel.ask
            : controlsSnapshot.level,
      );
    } else {
      final modes = controlsSnapshot.capabilities.modes;
      final standard = modes
          .where((m) => ['auto', 'default', 'standard'].contains(m.id))
          .firstOrNull;
      final bound = _activeRuntime?.session;
      if (bound == null || !identical(connection.activeSession, bound)) {
        return false;
      }
      try {
        final next = await bound.setMode(
          enabled ? 'plan' : standard?.id ?? 'auto',
        );
        if (_disposed ||
            bound.isClosed ||
            !identical(_activeRuntime?.session, bound) ||
            !identical(connection.activeSession, bound)) {
          return false;
        }
        connection.onCapabilitiesUpdated(next);
        activeConversation?.modeId = next.currentModeId;
        _notify();
      } catch (_) {
        return false;
      }
    }
    return controlsSnapshot.plan == enabled;
  }
}

extension AgentActivity on ChatController {
  Iterable<AgentRun> get agentRuns sync* {
    for (final c in searchableConversations) {
      final running = isConversationRunning(c.id);
      final waiting = hasPendingApproval(c.id);
      for (final (i, m) in c.entries.indexed) {
        if (!m.isUser && m.toolCalls.isNotEmpty) {
          yield AgentRun(c, i, running: running, waiting: waiting);
        }
      }
    }
  }
}

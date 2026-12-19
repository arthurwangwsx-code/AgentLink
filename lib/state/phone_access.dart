part of 'chat_controller.dart';

extension PhoneAccess on ChatController {
  bool get canStartPhone {
    final host = connection.savedHosts[activeConversation?.hostKey];
    return !local &&
        !running &&
        !_openingPhone &&
        !connection.permissionPolicy.isStrictDeny &&
        host != null &&
        host.fingerprint.isNotEmpty &&
        host.transport == TransportKind.ssh &&
        connection.verifiedHost?.poolKey == host.poolKey &&
        const {
          BackendProtocol.acp,
          BackendProtocol.codexJsonl,
        }.contains(historyAgent?.protocol);
  }

  Future<bool> startPhone(
    ReferenceReview review,
    bool Function() foreground,
    void Function() done, {
    String? draft,
  }) async {
    final origin = activeId;
    final host = connection.savedHosts[activeConversation?.hostKey];
    final profile = historyAgent;
    if (!canStartPhone || host == null || profile == null) return false;
    _openingPhone = true;
    final scope = ToolScope(host, '/', false);
    bool trusted() =>
        !_disposed &&
        foreground() &&
        connection.isHostConnected(host.hostKey) &&
        connection.verifiedHost?.poolKey == host.poolKey &&
        scope.matches(connection.savedHosts[host.hostKey]) &&
        !connection.permissionPolicy.isStrictDeny;
    late final PhoneBridge bridge;
    void invalidate() {
      if (!trusted() ||
          _phoneChat != activeId ||
          !bridge.boundTo(_activeRuntime?.session)) {
        unawaited(bridge.close());
      }
    }

    bridge = PhoneBridge(
      review,
      (s) =>
          trusted() &&
          _phoneChat == activeId &&
          identical(_activeRuntime?.session, s) &&
          identical(connection.activeSession, s) &&
          running &&
          !readOnlyRemote,
      () async {
        final ssh =
            connection.transports.resolve(host.transport) as SshTransport;
        final (managed, _) = await ssh.pool.acquire(
          host,
          await connection.credentialForHost(host),
        );
        if (!trusted() || managed is! SshServiceProvider) {
          throw StateError('Unavailable');
        }
        return (managed as SshServiceProvider).services;
      },
      () {
        connection.removeListener(invalidate);
        connection.permissionPolicy.removeListener(invalidate);
        if (identical(phoneBridge, bridge)) {
          phoneBridge = null;
          _phoneChat = null;
          scheduleMicrotask(_notify);
        }
        done();
      },
    );
    try {
      final session = await bridge.open(
        () => connection.openIndependentSession(
          hostOverride: host,
          agentOverride: profile.copyWith(
            persistentSessions: false,
            foregroundOnly: true,
          ),
          updateForeground: false,
        ),
      );
      if (session == null) return false;
      if (!trusted() ||
          origin != activeId ||
          !bridge.boundTo(session) ||
          session.isClosed ||
          running) {
        await session.close();
        return false;
      }
      await phoneBridge?.close();
      if (origin != activeId || !trusted() || bridge.closed) {
        await session.close();
        return false;
      }
      newConversation(host, profile, currentDraft: draft);
      final conv = activeConversation!;
      final rt = runtimes.runtimeFor(conv.id);
      rt.bindSession(session, _sessionEventsFor(conv, rt, session));
      connection.focusSessionView(agent: profile, session: session);
      _phoneChat = conv.id;
      phoneBridge = bridge;
      connection.addListener(invalidate);
      connection.permissionPolicy.addListener(invalidate);
      _notify();
      return true;
    } finally {
      _openingPhone = false;
      if (!identical(phoneBridge, bridge)) await bridge.close();
    }
  }
}

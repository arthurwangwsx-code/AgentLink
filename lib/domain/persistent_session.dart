/// Execution facts and link freshness are separate: a lost connection cannot
/// tell us whether the remote turn has stopped.
enum RemoteExecutionState {
  unknown,
  idle,
  running,
  waitingApproval,
  waitingInput,
}

class PersistentSessionCapabilities {
  final bool survivesDisconnect;
  final bool readableHistory;
  final bool attachRunning;
  final bool pendingInteractions;
  const PersistentSessionCapabilities({
    this.survivesDisconnect = false,
    this.readableHistory = false,
    this.attachRunning = false,
    this.pendingInteractions = false,
  });
}

class RemoteSessionSnapshot {
  final String sessionId;
  final RemoteExecutionState state;
  final List<Map<String, dynamic>> turns;
  final DateTime observedAt;
  final bool stale;
  RemoteSessionSnapshot({
    required this.sessionId,
    required this.state,
    required this.turns,
    this.stale = false,
    DateTime? observedAt,
  }) : observedAt = observedAt ?? DateTime.now();
}

/// History returned by a direct CLI connection does not imply task survival.
abstract interface class ImportedTranscript {
  RemoteSessionSnapshot? get importedHistory;
}

abstract interface class ControlledSession {
  bool get canControl;
  Future<bool> takeControl();
}

/// Optional contract. Foreground-only backends need not pretend to support it.
abstract interface class PersistentAgentSession {
  PersistentSessionCapabilities get persistence;
  String get runtimeScope;
  RemoteSessionSnapshot? get remoteSnapshot;
  Future<void> refreshRemoteHistory();

  /// Check a live subscription without replacing an in-flight local draft.
  Future<void> syncAfterResume();
  void attachObserver();
  Future<void> detach();
}

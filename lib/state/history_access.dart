part of 'chat_controller.dart';

extension HistoryAccess on ChatController {
  Set<String>? _matches(
    String q, {
    bool archived = true,
    String? agent,
    String? host,
    int? since,
  }) {
    try {
      return _historyIndex.match(
        conversations.values,
        q,
        archived: archived,
        host: host,
        agent: agent,
        since: since,
      );
    } catch (_) {
      _historyIndex.close();
      return null;
    }
  }

  List<Json> historyHits(
    String q, {
    bool archived = true,
    String? agent,
    String? host,
    int? since,
  }) {
    final ids = q.trim().isEmpty
        ? null
        : _matches(
            q,
            archived: archived,
            host: host,
            agent: agent,
            since: since,
          );
    return Recall.history(
      searchableConversations.where((c) => ids == null || ids.contains(c.id)),
      q,
      archived: archived,
      host: host,
      agent: agent,
      since: since,
    );
  }

  // Scope excludes cwd because an external conversation can move directories.
  String historyScope(HostProfile h, AgentProfile a) =>
      sha256.convert(utf8.encode(routeKey(h, a.copyWith(cwd: '/')))).toString();

  /// Import into the app archive without switching foreground, sending a
  /// prompt, or joining a live task. A partial replay never deletes older turns.
  Future<String> loadTranscript(
    HostProfile h,
    AgentProfile a,
    RemoteEntry entry, {
    required bool Function() valid,
  }) async {
    final reader = NativeHistory.providers[a.protocol];
    final origin = historyScope(h, a);
    bool current() =>
        !_disposed &&
        valid() &&
        h.fingerprint.isNotEmpty &&
        connection.resolveHost(h.hostKey)?.poolKey == h.poolKey &&
        _archive != null &&
        !_archive!.readOnly;
    if (reader is! TranscriptReader ||
        !current() ||
        !await connection.ensureHostConnected(h.hostKey, focus: false) ||
        !current()) {
      throw StateError('Unavailable');
    }
    final credentials = connection.credentialForMatchingPool(h);
    if (credentials == null) throw StateError('Unavailable');
    final snapshot = await (reader as TranscriptReader).read(
      connection.transports.resolve(h.transport),
      h,
      credentials,
      connection.configuredAgent(h, a),
      entry,
    );
    if (!current() ||
        snapshot.stale ||
        snapshot.sessionId != entry.id ||
        projectRemoteHistory(snapshot).isEmpty) {
      throw StateError('No readable transcript');
    }
    final existing = conversations.values
        .where(
          (c) => c.remoteSessionId == entry.id && c.historyOrigin == origin,
        )
        .firstOrNull;
    if (existing != null &&
        (isConversationRunning(existing.id) ||
            runtimes.existing(existing.id)?.hasLiveSession == true ||
            existing.entries.any(
              (m) => m.remoteTurnId == null && m.delivery == null,
            ))) {
      throw StateError('Use existing session');
    }
    final messages = mergeRemoteHistory(existing?.entries ?? [], snapshot);
    if (messages.isEmpty) throw StateError('Empty');
    final profile = a.copyWith(
      cwd: entry.cwd,
      persistentSessions: entry.managed,
    );
    final id =
        existing?.id ?? _createConversation(h, profile, routeKey(h, profile));
    final c = conversations[id]!;
    final prior = List<ChatMessage>.of(c.entries);
    final previousTime = c.updatedAtMs;
    if (existing == null) {
      c.title = entry.title;
      c.remoteSessionId = entry.id;
      c.historyOrigin = origin;
      c.isArchived = true;
      c.archivedAtMs = DateTime.now().millisecondsSinceEpoch;
    }
    c.entries
      ..clear()
      ..addAll(messages);
    final importedAt = c.updatedAtMs = DateTime.now().millisecondsSinceEpoch;
    try {
      await _writeArchive();
    } catch (_) {
      if (identical(conversations[id], c) &&
          c.updatedAtMs == importedAt &&
          id != activeId &&
          !isConversationRunning(id)) {
        if (existing == null) {
          conversations.remove(id);
        } else {
          c.entries
            ..clear()
            ..addAll(prior);
          c.updatedAtMs = previousTime;
        }
      }
      archiveIssue = true;
      _notify();
      rethrow;
    }
    _notify();
    return id;
  }
}

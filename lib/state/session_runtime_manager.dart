import '../domain/persistent_session.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../backends/agent_adapter.dart';
import '../domain/attachment_models.dart';
import '../domain/chat_models.dart';
import 'interface_prefs_controller.dart';

class QueuedTurn {
  final String id;
  final String text;
  final List<ComposerAttachment> attachments;

  const QueuedTurn({
    required this.id,
    required this.text,
    this.attachments = const [],
  });
}

/// Per-conversation live execution state enabling true concurrent multi-session
/// operation: Conversation A can stream, queue turns, and request approvals in
/// the background while the user creates or chats in Conversation B.
class ConversationRuntime {
  final String conversationId;
  bool running = false;
  RemoteSessionSnapshot? remoteSnapshot;
  bool hasUnreadReply = false;
  bool interruptedByDisconnect = false;
  bool autoApproveForChat = false;
  ChatPermissionPreset permissionPreset = ChatPermissionPreset.workspaceEdit;
  ChatCollabMode chatMode = ChatCollabMode.standard;
  PendingPermission? pendingPermission;
  PendingQuestion? pendingQuestion;
  PendingPlanReview? pendingPlanReview;
  final List<QueuedTurn> queuedTurns = [];

  final ValueNotifier<String> streamingText = ValueNotifier<String>('');
  final ValueNotifier<String> streamingThinking = ValueNotifier<String>('');

  AgentSession? session;
  StreamSubscription<AgentStreamEvent>? eventsSub;
  ChatMessage? activeAnswer;
  VoidCallback? activeStreamTick;
  Timer? flushTimer;
  String pendingDelta = '';
  String pendingThinking = '';
  int deltaRateBytes = 0;

  ConversationRuntime(this.conversationId);

  bool get hasPendingApproval => pendingPermission != null;

  bool get hasLiveSession => session != null && !session!.isClosed;

  void bindSession(
    AgentSession nextSession,
    void Function(AgentStreamEvent event) onEvent,
  ) {
    if (identical(session, nextSession)) return;
    unawaited(eventsSub?.cancel());
    final old = session;
    session = nextSession;
    eventsSub = nextSession.events.listen(
      onEvent,
      onDone: () {
        if (!identical(session, nextSession) ||
            nextSession is! PersistentAgentSession) {
          return;
        }
        final persistent = nextSession as PersistentAgentSession;
        if (!persistent.persistence.survivesDisconnect) return;
        onEvent(
          RemoteSnapshotEvent(
            RemoteSessionSnapshot(
              sessionId: nextSession.remoteSessionId ?? '',
              state: RemoteExecutionState.unknown,
              turns: remoteSnapshot?.turns ?? const [],
              stale: true,
              observedAt: remoteSnapshot?.observedAt,
            ),
          ),
        );
      },
    );
    if (old != null && !identical(old, nextSession)) {
      unawaited(old.close());
    }
  }

  void detachSession({bool closeSession = false}) {
    unawaited(eventsSub?.cancel());
    eventsSub = null;
    final old = session;
    session = null;
    if (closeSession && old != null) {
      unawaited(old.close());
    }
  }

  void dispose() {
    flushTimer?.cancel();
    flushTimer = null;
    detachSession(closeSession: true);
    streamingText.dispose();
    streamingThinking.dispose();
  }
}

class SessionRuntimeManager {
  final Map<String, ConversationRuntime> _runtimes = {};

  ConversationRuntime runtimeFor(String conversationId) => _runtimes
      .putIfAbsent(conversationId, () => ConversationRuntime(conversationId));

  ConversationRuntime? existing(String conversationId) =>
      _runtimes[conversationId];

  Iterable<ConversationRuntime> get all => _runtimes.values;

  bool isRunning(String conversationId) =>
      _runtimes[conversationId]?.running ?? false;

  bool hasUnread(String conversationId) =>
      _runtimes[conversationId]?.hasUnreadReply ?? false;

  bool hasPendingApproval(String conversationId) =>
      _runtimes[conversationId]?.hasPendingApproval ?? false;

  bool isInterrupted(String conversationId) =>
      _runtimes[conversationId]?.interruptedByDisconnect ?? false;

  bool get anyRunning => _runtimes.values.any((r) => r.running);

  int get runningCount => _runtimes.values.where((r) => r.running).length;

  void markRead(String conversationId) {
    final rt = _runtimes[conversationId];
    if (rt != null) rt.hasUnreadReply = false;
  }

  void remove(String conversationId) {
    final rt = _runtimes.remove(conversationId);
    rt?.dispose();
  }

  void disposeAll() {
    for (final rt in _runtimes.values) {
      rt.dispose();
    }
    _runtimes.clear();
  }
}

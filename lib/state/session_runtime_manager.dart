import 'package:flutter/foundation.dart';

import '../domain/stream_events.dart';

/// Per-conversation live execution state enabling concurrent multi-session
/// operation (Conversation A can stream in the background while the user
/// browses or chats in Conversation B).
class ConversationRuntime {
  final String conversationId;
  bool running = false;
  bool hasUnreadReply = false;
  bool interruptedByDisconnect = false;
  bool autoApproveForChat = false;
  PendingPermission? pendingPermission;
  PendingQuestion? pendingQuestion;
  PendingPlanReview? pendingPlanReview;
  final ValueNotifier<String> streamingText = ValueNotifier<String>('');
  final ValueNotifier<String> streamingThinking = ValueNotifier<String>('');

  ConversationRuntime(this.conversationId);

  bool get hasPendingApproval => pendingPermission != null;

  void dispose() {
    streamingText.dispose();
    streamingThinking.dispose();
  }
}

class SessionRuntimeManager {
  final Map<String, ConversationRuntime> _runtimes = {};

  ConversationRuntime runtimeFor(String conversationId) =>
      _runtimes.putIfAbsent(
        conversationId,
        () => ConversationRuntime(conversationId),
      );

  ConversationRuntime? existing(String conversationId) =>
      _runtimes[conversationId];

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

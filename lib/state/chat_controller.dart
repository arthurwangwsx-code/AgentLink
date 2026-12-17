import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/agent_profile.dart';
import '../domain/chat_models.dart';
import '../domain/host_profile.dart';
import '../storage/archive_store.dart';
import 'connection_controller.dart';

class ArchiveStats {
  final int conversationCount;
  final int messageCount;
  final int archiveBytes;
  final int maxBytes;
  final bool readOnlyProtected;

  const ArchiveStats({
    required this.conversationCount,
    required this.messageCount,
    required this.archiveBytes,
    required this.maxBytes,
    required this.readOnlyProtected,
  });
}

class ChatController extends ChangeNotifier {
  final ConnectionController connection;
  final Map<String, ConversationRecord> conversations = {};

  /// Fine-grained notifier for the active streaming assistant reply so token
  /// deltas don't rebuild the full chat scaffold.
  final ValueNotifier<String> streamingText = ValueNotifier<String>('');

  String activeId = '';
  bool running = false;
  bool archiveIssue = false;

  ArchiveStore? _archive;
  Timer? _draftTimer;
  Timer? _flushTimer;
  String _pendingDelta = '';
  int _deltaRateBytes = 0;

  ChatController({required this.connection, ArchiveStore? archiveStore})
    : _archive = archiveStore;

  ConversationRecord? get activeConversation => conversations[activeId];

  List<ChatMessage> get entries => activeConversation?.entries ?? const [];

  List<ConversationRecord> get sortedConversations {
    final list = conversations.values.toList();
    list.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return list;
  }

  Future<void> loadArchive({bool skipForQa = false}) async {
    if (skipForQa) return;
    try {
      final store = _archive ?? await _defaultArchiveStore();
      _archive = store;
      final raw = await store.read();
      if (raw == null) return;
      final chats = raw['chats'] as Map<String, dynamic>;
      for (final entry in chats.entries) {
        final record = ConversationRecord.fromJson(
          entry.key,
          entry.value as Map<String, dynamic>,
        );
        conversations.putIfAbsent(entry.key, () => record);
      }
      final selected = raw['selected'];
      if (activeId.isEmpty &&
          selected is String &&
          conversations.containsKey(selected)) {
        activeId = selected;
      }
      _notify();
    } catch (_) {
      _archive?.preserveExisting();
      archiveIssue = true;
      _notify();
    }
  }

  Future<ArchiveStore> _defaultArchiveStore() async {
    final folder = await getApplicationSupportDirectory();
    return ArchiveStore(File('${folder.path}/agent-chat/history.json'));
  }

  String routeKey(HostProfile host, AgentProfile agent) => jsonEncode([
    host.hostKey,
    host.fingerprint,
    agent.protocol.wireName,
    agent.executable,
    agent.cwd,
    agent.args,
  ]);

  String openForAgent(
    HostProfile host,
    AgentProfile agent, {
    String? currentDraft,
  }) {
    if (currentDraft != null && activeConversation != null) {
      activeConversation!.draft = currentDraft;
    }
    final route = routeKey(host, agent);
    final matching = conversations.values
        .where((c) => c.route == route)
        .fold<ConversationRecord?>(
          null,
          (best, item) =>
              best == null || item.updatedAtMs >= best.updatedAtMs ? item : best,
        );
    if (matching != null) {
      activeId = matching.id;
    } else {
      activeId = _createConversation(host, agent, route);
    }
    persistNow();
    notifyListeners();
    return activeConversation!.draft;
  }

  String newConversation(
    HostProfile host,
    AgentProfile agent, {
    String? currentDraft,
  }) {
    if (currentDraft != null && activeConversation != null) {
      activeConversation!.draft = currentDraft;
    }
    connection.selectAgent(agent);
    final route = routeKey(host, agent);
    activeId = _createConversation(host, agent, route);
    persistNow();
    notifyListeners();
    return '';
  }

  String selectConversation(String id, {String? currentDraft}) {
    if (!conversations.containsKey(id)) return '';
    if (currentDraft != null && activeConversation != null) {
      activeConversation!.draft = currentDraft;
    }
    activeId = id;
    connection.clearSelectedAgent();
    persistNow();
    notifyListeners();
    return activeConversation!.draft;
  }

  void deleteConversation(String id) {
    conversations.remove(id);
    if (activeId == id) {
      activeId = '';
      connection.clearSelectedAgent();
    }
    persistNow();
    notifyListeners();
  }

  Future<ArchiveStats> readStorageStats() async {
    final msgCount = conversations.values.fold<int>(
      0,
      (sum, c) => sum + c.entries.length,
    );
    var bytes = 0;
    final store = _archive;
    if (store != null) {
      try {
        if (await store.file.exists()) {
          bytes = await store.file.length();
        }
      } catch (_) {}
    }
    return ArchiveStats(
      conversationCount: conversations.length,
      messageCount: msgCount,
      archiveBytes: bytes,
      maxBytes: ArchiveStore.maximumBytes,
      readOnlyProtected: store?.readOnly ?? false,
    );
  }

  /// Clears all local conversations on this device without touching saved hosts.
  /// Returns `false` if the local archive is in read-only protection mode.
  Future<bool> clearAllConversations() async {
    if (running) return false;
    final store = _archive;
    if (store != null && store.readOnly) {
      return false;
    }
    conversations.clear();
    activeId = '';
    streamingText.value = '';
    connection.clearSelectedAgent();
    notifyListeners();
    if (store != null) {
      try {
        await store.write(<String, dynamic>{
          'version': ArchiveStore.currentVersion,
          'selected': '',
          'chats': <String, dynamic>{},
        });
      } catch (_) {
        archiveIssue = true;
        notifyListeners();
        return false;
      }
    }
    return true;
  }

  void scheduleDraftSave(String draft) {
    final current = activeConversation;
    if (current != null) current.draft = draft;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 550), persistNow);
  }

  void persistNow({String? overrideDraft}) {
    final store = _archive;
    if (overrideDraft != null && activeConversation != null) {
      activeConversation!.draft = overrideDraft;
    }
    if (store == null || store.readOnly) return;
    final snapshot = <String, dynamic>{
      'version': ArchiveStore.currentVersion,
      'selected': activeId,
      'chats': conversations.map((id, c) => MapEntry(id, c.toJson())),
    };
    unawaited(
      store.write(snapshot).then<void>(
        (_) {},
        onError: (Object _) {
          archiveIssue = true;
          _notify();
        },
      ),
    );
  }

  Future<bool> connectActiveAgent() async {
    final resumeId = activeConversation?.remoteSessionId;
    return connection.connectAgent(resumeSessionId: resumeId);
  }

  Future<void> sendMessage(
    String rawText, {
    VoidCallback? onStreamTick,
  }) async {
    final session = connection.activeSession;
    final written = rawText.trim();
    final conversation = activeConversation;
    if (session == null ||
        session.isClosed ||
        written.isEmpty ||
        conversation == null ||
        running) {
      return;
    }

    final answer = ChatMessage(false, '');
    running = true;
    connection.clearError();
    conversation.draft = '';
    conversation.updatedAtMs = DateTime.now().millisecondsSinceEpoch;
    if (conversation.entries.isEmpty) {
      conversation.title = String.fromCharCodes(written.runes.take(40));
    }
    conversation.entries.addAll([ChatMessage(true, written), answer]);
    streamingText.value = '';
    _pendingDelta = '';
    _deltaRateBytes = 0;
    notifyListeners();
    persistNow();

    void flushPending() {
      if (_pendingDelta.isEmpty || _disposed) return;
      answer.body += _pendingDelta;
      _pendingDelta = '';
      streamingText.value = answer.body;
      onStreamTick?.call();
    }

    try {
      await session.send(
        written,
        (chunk) {
          _pendingDelta += chunk;
          _deltaRateBytes += chunk.length;
          // Adaptive frame batching: ~35ms normal, ~75ms under burst throughput.
          final delayMs = _deltaRateBytes > 4096 ? 75 : 35;
          _flushTimer ??= Timer(Duration(milliseconds: delayMs), () {
            _flushTimer = null;
            _deltaRateBytes = 0;
            flushPending();
          });
        },
        onSessionBound: (remoteId) {
          if (conversation.remoteSessionId != remoteId) {
            conversation.remoteSessionId = remoteId;
            persistNow();
          }
        },
      );
    } catch (_) {
      if (!_disposed) connection.markUnconfirmedDisconnect();
    } finally {
      _flushTimer?.cancel();
      _flushTimer = null;
      flushPending();
      running = false;
      conversation.updatedAtMs = DateTime.now().millisecondsSinceEpoch;
      _notify();
      if (!_disposed) persistNow();
    }
  }

  Future<void> stopGeneration() async {
    final session = connection.activeSession;
    final confirmed = await session?.cancel() ?? false;
    connection.markStopped(confirmed);
  }

  void handleAppPaused({String? currentDraft}) {
    persistNow(overrideDraft: currentDraft);
    connection.handleAppPaused();
  }

  String _createConversation(
    HostProfile host,
    AgentProfile agent,
    String route,
  ) {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    conversations[id] = ConversationRecord(
      id: id,
      title: agent.title,
      route: route,
      hostKey: host.hostKey,
      agentTitle: agent.title,
      protocol: agent.protocol,
      executable: agent.executable,
      cwd: agent.cwd,
      args: agent.args,
    );
    return id;
  }

  bool _disposed = false;

  void _notify() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void notifyListeners() {
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _flushTimer?.cancel();
    _draftTimer?.cancel();
    streamingText.dispose();
    super.dispose();
  }
}

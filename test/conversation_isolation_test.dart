import 'dart:async';
import 'dart:typed_data';

import 'package:agent_chat_flutter/backends/agent_adapter.dart';
import 'package:agent_chat_flutter/domain/agent_capabilities.dart';
import 'package:agent_chat_flutter/domain/agent_profile.dart';
import 'package:agent_chat_flutter/domain/attachment_models.dart';
import 'package:agent_chat_flutter/domain/chat_models.dart';
import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/state/chat_controller.dart';
import 'package:agent_chat_flutter/state/connection_controller.dart';
import 'package:agent_chat_flutter/state/interface_prefs_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const hostA = HostProfile('first.example.test', 22, 'test', 'SHA256:fixture-a');
const hostB = HostProfile(
  'second.example.test',
  22,
  'test',
  'SHA256:fixture-b',
);
const agent = AgentProfile('Example', '/bin/example', '/workspace');

class _RecordingConnection extends ConnectionController {
  final staged = <(String?, String?, String)>[];
  bool failUpload = false;

  @override
  Future<StagedRemoteFile> stageFile({
    required String fileName,
    required Uint8List bytes,
    bool isImage = false,
    String? localCachePath,
    HostProfile? hostOverride,
    String? cwdOverride,
  }) async {
    staged.add((hostOverride?.hostKey, cwdOverride, fileName));
    if (failUpload) throw StateError('synthetic upload error');
    return StagedRemoteFile(
      name: fileName,
      remotePath: '/workspace/attachments/$fileName',
      sizeBytes: bytes.length,
      isImage: isImage,
    );
  }
}

class _Session extends AgentSession {
  final _events = StreamController<AgentStreamEvent>.broadcast();
  final turns = <AgentTurnInput>[];
  final decisions = <(String, PermissionDecision)>[];
  final questions = <(String, List<String>)>[];
  final replies = <String>[];
  bool closed = false;
  int cancellations = 0;
  Completer<void>? barrier;

  @override
  String? get remoteSessionId => 'session-fixture';
  @override
  bool get isClosed => closed;
  @override
  AgentCapabilities capabilities = AgentCapabilities.empty;
  bool rejectMode = false;
  @override
  Future<AgentCapabilities> setMode(String modeId) async {
    if (rejectMode) throw StateError('not allowed');
    return capabilities = capabilities.copyWith(currentModeId: modeId);
  }

  @override
  Stream<AgentStreamEvent> get events => _events.stream;

  @override
  Future<String> sendTurn(
    AgentTurnInput input, {
    void Function(String)? onDelta,
    void Function(String)? onSessionBound,
  }) async {
    turns.add(input);
    final hold = barrier;
    barrier = null;
    if (hold != null) await hold.future;
    onSessionBound?.call(remoteSessionId!);
    onDelta?.call(replies.isEmpty ? 'reply' : replies.removeAt(0));
    return 'end_turn';
  }

  @override
  Future<void> respondPermission(
    String id,
    PermissionDecision decision,
  ) async => decisions.add((id, decision));

  @override
  Future<void> answerQuestion(String id, List<String> answers) async =>
      questions.add((id, List.of(answers)));

  @override
  Future<bool> cancel() async {
    cancellations++;
    return true;
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _events.close();
  }
}

ComposerAttachment file(String id) => ComposerAttachment(
  id: id,
  kind: AttachmentKind.file,
  name: '$id.txt',
  mimeType: 'text/plain',
  sizeBytes: 2,
  bytes: Uint8List.fromList([1, 2]),
);

void main() {
  late _RecordingConnection conn;
  late ChatController chat;
  late _Session session;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    conn = _RecordingConnection()..verifiedHost = hostA;
    chat = ChatController(connection: conn);
    chat.newConversation(hostA, agent);
    session = _Session();
    chat.runtimes.runtimeFor(chat.activeId).bindSession(session, (_) {});
  });

  tearDown(() {
    chat.dispose();
    conn.dispose();
  });

  test(
    'plan follows the bound session and cannot fall through to another host',
    () async {
      session.capabilities = const AgentCapabilities(
        supportsPlanMode: true,
        currentModeId: 'auto',
      );
      final unrelated = _Session();
      addTearDown(unrelated.close);
      conn.activeSession = unrelated;
      expect(await chat.planMode(true), isFalse);
      expect(unrelated.capabilities.currentModeId, isNull);
      expect(session.capabilities.currentModeId, 'auto');
      conn.activeSession = session;
      session.rejectMode = true;
      expect(await chat.planMode(true), isFalse);
      expect(chat.controlsSnapshot.plan, isFalse);
      session.rejectMode = false;
      expect(await chat.planMode(true), isTrue);
      expect(chat.activeChatMode, ChatCollabMode.plan);
      expect(await chat.planMode(false), isTrue);
      expect(chat.controlsSnapshot.plan, isFalse);
    },
  );

  test('sharing denial blocks attachment upload and a queued retry', () async {
    chat.dispose();
    var allow = false;
    final asked = <String>[];
    final denied = Completer<void>();
    chat = ChatController(
      connection: conn,
      requestSharing: (target, remote) async {
        expect(remote, isTrue);
        asked.add(target);
        if (asked.length == 3) denied.complete();
        return allow;
      },
    );
    chat.newConversation(hostA, agent);
    final testSession = _Session();
    chat.runtimes.runtimeFor(chat.activeId).bindSession(testSession, (_) {});
    final doc = file('private');
    chat.addAttachment(doc);
    await chat.sendMessage('no');
    expect(asked.single, contains(hostA.endpointKey));
    expect(conn.staged, isEmpty);
    expect(testSession.turns, isEmpty);
    expect(chat.pendingAttachments, [doc]);
    allow = true;
    final hold = Completer<void>();
    testSession.barrier = hold;
    final sending = chat.sendMessage(
      'yes',
      onAccepted: () {
        allow = false;
        chat.enqueueMessage('keep this queued');
        hold.complete();
      },
    );
    await sending.timeout(const Duration(seconds: 5));
    await denied.future.timeout(const Duration(seconds: 5));
    expect(testSession.turns, hasLength(1));
    expect(conn.staged, hasLength(1));
    expect(chat.queuedTurns.single.text, 'keep this queued');
  });

  test('attachment drafts stay local when switching hosts and returning', () {
    final id = chat.activeId;
    final original = file('original');
    chat.addAttachment(original);
    chat.openForAgent(hostB, agent);
    final other = chat.activeId;
    expect(chat.pendingAttachments, isEmpty);
    final next = file('other');
    chat.addAttachment(next);
    chat.selectConversation(id);
    expect(chat.pendingAttachments, [original]);
    chat.selectConversation(other);
    expect(chat.pendingAttachments, [next]);
  });

  test(
    'regenerate and edit use the bound session and keep message versions',
    () async {
      session.replies.addAll(['first', 'second', 'edited reply']);
      await chat.sendMessage('original prompt');
      await chat.regenerateReply(1);
      expect(session.turns.map((turn) => turn.text), [
        'original prompt',
        'original prompt',
      ]);
      expect(chat.entries.last.body, 'second');
      expect(chat.entries.last.versions.length, 2);
      chat.switchMessageVersion(1, 0);
      expect(chat.entries.last.body, 'first');
      await chat.editAndResend(0, '  improved prompt ');
      expect(chat.entries.map((entry) => entry.body), [
        'improved prompt',
        'edited reply',
      ]);
      expect(chat.entries.first.versions.length, 2);
      expect(chat.activeConversation?.remoteSessionId, 'session-fixture');
      expect(chat.running, isFalse);
    },
  );

  test(
    'resend while offline never edits or truncates the transcript',
    () async {
      await chat.sendMessage('original');
      chat.runtimes.runtimeFor(chat.activeId).detachSession(closeSession: true);
      await chat.editAndResend(0, 'changed');
      await chat.regenerateReply(1);
      expect(chat.entries.map((entry) => entry.body), ['original', 'reply']);
      expect(chat.entries.first.versions, isEmpty);
      expect(session.turns, hasLength(1));
    },
  );

  test(
    'failed staging keeps the attachment and never sends a partial turn',
    () async {
      final pending = file('notes');
      chat.addAttachment(pending);
      conn.failUpload = true;
      await chat.sendMessage('review');
      expect(chat.pendingAttachments, [pending]);
      expect(chat.entries, isEmpty);
      expect(session.turns, isEmpty);
      expect(conn.errorStage, 'fileUpload');
      expect(chat.uploadingAttachments, isFalse);
      conn.failUpload = false;
      await chat.sendMessage('review');
      expect(conn.staged, [
        (hostA.hostKey, '/workspace', 'notes.txt'),
        (hostA.hostKey, '/workspace', 'notes.txt'),
      ]);
      expect(chat.pendingAttachments, isEmpty);
      expect(
        session.turns.single.promptTextWithFileRefs,
        'review\n\nAttached file: /workspace/attachments/notes.txt',
      );
      expect(
        chat.entries.first.attachments.single.remotePath,
        '/workspace/attachments/notes.txt',
      );
      expect(
        chat.entries.first.attachments.single.toJson().keys,
        isNot(contains('bytes')),
      );
    },
  );

  test(
    'composer caps the tray and a queue entry owns its attachment snapshot',
    () {
      for (var i = 0; i < ChatController.maxAttachmentsPerMessage; i++) {
        expect(chat.addAttachment(file('doc$i')), isTrue);
      }
      expect(chat.addAttachment(file('overflow')), isFalse);
      chat.removeAttachment('doc2');
      chat.enqueueMessage('  read these  ');
      final queued = chat.queuedTurns.single;
      expect(
        queued.attachments,
        hasLength(ChatController.maxAttachmentsPerMessage - 1),
      );
      expect(queued.attachments.map((f) => f.id), isNot(contains('doc2')));
      expect(queued.text, 'read these');
      expect(chat.pendingAttachments, isEmpty);
      chat.addAttachment(file('new'));
      chat.clearAttachments();
      expect(queued.attachments.map((f) => f.id), isNot(contains('new')));
      chat.removeQueuedTurn(queued.id);
      expect(chat.queuedTurns, isEmpty);
    },
  );

  test('queued files drain only into their owner conversation while another draft stays open', () async {
    final owner = chat.activeId;
    final hold = Completer<void>();
    session.barrier = hold;
    session.replies.addAll(['first reply', 'queued reply']);
    final queuedComplete = Completer<String>();
    chat.onTurnCompleted = (conversation, reply) {
      if (reply == 'queued reply') queuedComplete.complete(conversation.id);
    };
    final first = chat.sendMessage('first prompt');
    chat.addAttachment(file('owner-notes'));
    chat.enqueueMessage('queued prompt');
    chat.newConversation(hostB, agent);
    final foreground = chat.activeId;
    final current = file('other-draft');
    chat.addAttachment(current);
    hold.complete();
    await first;
    expect(
      await queuedComplete.future.timeout(const Duration(seconds: 3)),
      owner,
    );
    expect(session.turns.map((turn) => turn.text), [
      'first prompt',
      'queued prompt',
    ]);
    expect(conn.staged, [(hostA.hostKey, '/workspace', 'owner-notes.txt')]);
    expect(chat.activeId, foreground);
    expect(chat.pendingAttachments, [current]);
    expect(chat.entries, isEmpty);
  });

  test(
    'permission, question and stop do not fall through to another host',
    () async {
      final originalId = chat.activeId;
      chat.newConversation(hostB, agent);
      final unrelated = _Session();
      addTearDown(unrelated.close);
      conn.activeSession = unrelated;
      chat.pendingPermission = const PendingPermission(
        requestId: 'collision',
        title: 'Confirmation',
        commandOrPath: 'fixture',
      );
      chat.pendingQuestion = const PendingQuestion(
        requestId: 'collision',
        prompt: 'Choose one',
      );
      await chat.respondPermission(PermissionDecision.allowForChat);
      await chat.answerQuestion(['private fixture']);
      await chat.stopGeneration();
      expect(unrelated.decisions, isEmpty);
      expect(unrelated.questions, isEmpty);
      expect(unrelated.cancellations, 0);
      expect(chat.autoApproveForChat, isFalse);
      expect(chat.activePermissionPreset, ChatPermissionPreset.workspaceEdit);
      chat.selectConversation(originalId);
      expect(chat.pendingQuestion, isNull);
      expect(chat.pendingPermission, isNull);
    },
  );

  test(
    'bound interaction keeps approval state local and records the answer',
    () async {
      chat.entries.add(ChatMessage(false, 'reply'));
      chat.pendingPermission = const PendingPermission(
        requestId: 'permission-test',
        title: 'Confirm',
        commandOrPath: 'fixture',
      );
      chat.pendingQuestion = const PendingQuestion(
        requestId: 'question-test',
        prompt: 'Choose one',
      );
      chat.pendingPlanReview = const PendingPlanReview(
        requestId: 'plan-test',
        title: 'Plan',
        planMarkdown: '## Steps',
      );
      await chat.respondPermission(PermissionDecision.allowForChat);
      await chat.answerQuestion(['Option A']);
      chat.dismissPlanReview();
      expect(session.decisions, [
        ('permission-test', PermissionDecision.allowOnce),
      ]);
      expect(session.questions.single.$1, 'question-test');
      expect(session.questions.single.$2, ['Option A']);
      expect(chat.entries.single.answeredQuestions.single.answers, [
        'Option A',
      ]);
      expect(chat.pendingPermission, isNull);
      expect(chat.pendingQuestion, isNull);
      expect(chat.pendingPlanReview, isNull);
      expect(chat.autoApproveForChat, isFalse);
      chat.disableAutoApproveForChat();
      expect(chat.autoApproveForChat, isFalse);
      expect(chat.activePermissionPreset, ChatPermissionPreset.workspaceEdit);
      await chat.stopGeneration();
      expect(session.cancellations, 1);
    },
  );
}

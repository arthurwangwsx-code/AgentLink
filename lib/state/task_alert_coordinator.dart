import 'dart:async';

import 'package:flutter/services.dart';

import '../domain/chat_models.dart';
import '../storage/redactor.dart';
import 'task_alert_prefs_controller.dart';

enum TaskAlertEventType {
  completed,
  approval,
  question,
  planReview,
  failure,
  test,
}

enum TaskLivePhase {
  running,
  thinking,
  tool,
  waitingApproval,
  waitingInput,
  completed,
  failed,
}

class LocalNotificationPayload {
  final String id;
  final String conversationId;
  final String threadId;
  final TaskAlertEventType eventType;
  final String title;
  final String body;
  final bool playSound;
  final String interruptionLevel;
  final bool presentInForeground;

  const LocalNotificationPayload({
    required this.id,
    required this.conversationId,
    required this.threadId,
    required this.eventType,
    required this.title,
    required this.body,
    required this.playSound,
    required this.interruptionLevel,
    required this.presentInForeground,
  });

  Map<String, Object?> toChannelArgs() => {
    'id': id,
    'conversationId': conversationId,
    'threadId': threadId,
    'eventType': eventType.name,
    'title': title,
    'body': body,
    'playSound': playSound,
    'interruptionLevel': interruptionLevel,
    'presentInForeground': presentInForeground,
  };
}

class LiveActivityPayload {
  final String conversationId;
  final String title;
  final TaskLivePhase phase;
  final String detail;
  final int startedAtMs;
  final int activeCount;
  final int attentionCount;
  final int updatedAtMs;

  const LiveActivityPayload({
    required this.conversationId,
    required this.title,
    required this.phase,
    required this.detail,
    required this.startedAtMs,
    required this.activeCount,
    required this.attentionCount,
    required this.updatedAtMs,
  });

  Map<String, Object?> toChannelArgs() => {
    'conversationId': conversationId,
    'title': title,
    'phase': phase.name,
    'detail': detail,
    'startedAtMs': startedAtMs,
    'activeCount': activeCount,
    'attentionCount': attentionCount,
    'updatedAtMs': updatedAtMs,
  };

  bool semanticallyEquals(LiveActivityPayload other) =>
      conversationId == other.conversationId &&
      title == other.title &&
      phase == other.phase &&
      detail == other.detail &&
      startedAtMs == other.startedAtMs &&
      activeCount == other.activeCount &&
      attentionCount == other.attentionCount;
}

class _TrackedTask {
  final String conversationId;
  String title;
  TaskLivePhase phase;
  String detail;
  final int startedAtMs;
  int updatedAtMs;
  bool failureNotified = false;

  _TrackedTask({
    required this.conversationId,
    required this.title,
    required this.phase,
    required this.detail,
    required this.startedAtMs,
    required this.updatedAtMs,
  });

  bool get needsAttention =>
      phase == TaskLivePhase.waitingApproval ||
      phase == TaskLivePhase.waitingInput;
}

typedef NotificationDispatcher =
    Future<void> Function(LocalNotificationPayload payload);
typedef NotificationCanceller = Future<void> Function(String conversationId);
typedef LiveActivityUpdater =
    Future<void> Function(LiveActivityPayload payload);
typedef LiveActivityEnder =
    Future<void> Function(
      LiveActivityPayload? finalPayload,
      int? dismissAfterSeconds,
    );
typedef LiveActivityReconciler = Future<void> Function(bool hasRunningTasks);

/// Coordinates local task notifications and iOS Live Activities / Dynamic
/// Island updates across concurrent conversations, enforcing user preferences,
/// redaction, anti-spam duration thresholds, focus prioritization, and
/// throttling.
class TaskAlertCoordinator {
  static const MethodChannel _notifyChannel = MethodChannel(
    'agent_chat/notifications',
  );
  static const MethodChannel _liveActivityChannel = MethodChannel(
    'agent_chat/live_activity',
  );

  static const Duration defaultThrottleInterval = Duration(milliseconds: 1000);

  final TaskAlertPrefsController prefs;
  final DateTime Function() clock;
  final Duration throttleInterval;
  final bool Function()? isZhLocale;
  final NotificationDispatcher? notifyOverride;
  final NotificationCanceller? cancelOverride;
  final LiveActivityUpdater? liveUpdateOverride;
  final LiveActivityEnder? liveEndOverride;
  final LiveActivityReconciler? liveReconcileOverride;
  final void Function(String conversationId)? onOpenConversation;

  final Map<String, _TrackedTask> _activeTasks = {};
  bool _appInBackground = false;
  String _activeConversationId = '';
  bool _channelBound = false;
  bool _disposed = false;
  bool _liveActivitySupported = false;
  int _lastLivePushMs = 0;
  LiveActivityPayload? _lastLivePayload;
  Timer? _throttleTimer;

  TaskAlertCoordinator({
    required this.prefs,
    DateTime Function()? clock,
    this.throttleInterval = defaultThrottleInterval,
    this.isZhLocale,
    this.notifyOverride,
    this.cancelOverride,
    this.liveUpdateOverride,
    this.liveEndOverride,
    this.liveReconcileOverride,
    this.onOpenConversation,
  }) : clock = clock ?? DateTime.now {
    prefs.addListener(_onPrefsChanged);
  }

  bool get appInBackground => _appInBackground;
  String get activeConversationId => _activeConversationId;
  bool get liveActivitySupported => _liveActivitySupported;
  int get activeTaskCount => _activeTasks.length;

  bool get _zh => isZhLocale?.call() ?? false;

  void _onPrefsChanged() {
    if (_disposed) return;
    if (!prefs.liveActivityEnabled) {
      _throttleTimer?.cancel();
      _throttleTimer = null;
      _lastLivePayload = null;
      unawaited(_endLiveActivity(null, 0));
    } else if (_activeTasks.isNotEmpty) {
      unawaited(_syncLiveActivity(immediate: true));
    }
  }

  /// Binds native callbacks (notification tap / deep-link open) and queries
  /// Live Activity support & initial route once Flutter is ready.
  Future<void> initialize() async {
    if (_disposed) return;
    if (!_channelBound && notifyOverride == null) {
      _channelBound = true;
      _notifyChannel.setMethodCallHandler((call) async {
        if (call.method == 'onOpenConversation') {
          final id = (call.arguments as Map?)?['conversationId']?.toString();
          if (id != null && id.isNotEmpty) {
            onOpenConversation?.call(id);
          }
        }
      });
    }
    await refreshLiveActivitySupport();
    await reconcileLiveActivities();
    final initialConvId = await consumeInitialConversationId();
    if (initialConvId != null && initialConvId.isNotEmpty) {
      onOpenConversation?.call(initialConvId);
    }
  }

  Future<bool> refreshLiveActivitySupport() async {
    if (liveUpdateOverride != null) {
      _liveActivitySupported = true;
      return true;
    }
    try {
      final supported = await _liveActivityChannel.invokeMethod<bool>(
        'isSupported',
      );
      _liveActivitySupported = supported ?? false;
    } catch (_) {
      _liveActivitySupported = false;
    }
    return _liveActivitySupported;
  }

  Future<String?> consumeInitialConversationId() async {
    if (notifyOverride != null) return null;
    try {
      final id = await _notifyChannel.invokeMethod<String>(
        'consumeInitialRoute',
      );
      return (id == null || id.isEmpty) ? null : id;
    } catch (_) {
      return null;
    }
  }

  void setAppInBackground(bool inBackground) {
    if (_appInBackground == inBackground) return;
    _appInBackground = inBackground;
    if (inBackground) {
      if (_activeTasks.isNotEmpty && prefs.liveActivityEnabled) {
        unawaited(_syncLiveActivity(immediate: true));
      }
    } else {
      if (_activeConversationId.isNotEmpty) {
        unawaited(cancelNotificationsForConversation(_activeConversationId));
      }
      unawaited(reconcileLiveActivities());
    }
  }

  void setActiveConversation(String conversationId) {
    _activeConversationId = conversationId;
    if (conversationId.isNotEmpty && !_appInBackground) {
      unawaited(cancelNotificationsForConversation(conversationId));
    }
    if (_activeTasks.isNotEmpty && prefs.liveActivityEnabled) {
      unawaited(_syncLiveActivity(immediate: false));
    }
  }

  void handleTurnStarted(ConversationRecord conv) {
    final now = clock().millisecondsSinceEpoch;
    _activeTasks[conv.id] = _TrackedTask(
      conversationId: conv.id,
      title: conv.title,
      phase: TaskLivePhase.running,
      detail: _zh ? '正在思考' : 'Thinking',
      startedAtMs: now,
      updatedAtMs: now,
    );
    unawaited(_syncLiveActivity(immediate: true));
  }

  void handleToolCallUpdated(ConversationRecord conv, ToolCallState toolCall) {
    final now = clock().millisecondsSinceEpoch;
    final task = _ensureTask(conv, now);
    task.title = conv.title;
    task.updatedAtMs = now;
    if (!task.needsAttention) {
      if (toolCall.status == ToolCallStatus.running) {
        task.phase = TaskLivePhase.tool;
        final verb = toolCall.verb.trim();
        task.detail = verb.isNotEmpty ? verb : (_zh ? '执行工具' : 'Running tool');
      } else {
        task.phase = TaskLivePhase.running;
        task.detail = _zh ? '整理结果' : 'Processing';
      }
    }
    unawaited(_syncLiveActivity(immediate: false));
  }

  Future<void> handlePermissionRequested(
    ConversationRecord conv,
    PendingPermission req,
  ) async {
    final now = clock().millisecondsSinceEpoch;
    final task = _ensureTask(conv, now);
    task.title = conv.title;
    task.phase = TaskLivePhase.waitingApproval;
    task.detail = req.title.trim().isNotEmpty
        ? req.title.trim()
        : (_zh ? '等待权限审批' : 'Approval needed');
    task.updatedAtMs = now;
    await _syncLiveActivity(immediate: true);

    if (!prefs.notifyOnApproval) return;
    await _dispatchNotificationIfEligible(
      conversationId: conv.id,
      eventType: TaskAlertEventType.approval,
      rawTitle: _zh ? '${conv.title} · 需要审批' : '${conv.title} · Approval needed',
      rawBody: req.title.trim().isNotEmpty
          ? req.title
          : (req.commandOrPath.isNotEmpty
                ? req.commandOrPath
                : (_zh ? 'Agent 正在等待你确认操作权限' : 'Agent is waiting for approval')),
      statusOnlyTitle: _zh ? 'AgentLink · 需要审批' : 'AgentLink · Approval needed',
      statusOnlyBody: _zh ? '有待确认的权限审批请求' : 'An approval request needs your action',
      interruptionLevel: 'timeSensitive',
    );
  }

  Future<void> handleQuestionRequested(
    ConversationRecord conv,
    PendingQuestion question,
  ) async {
    final now = clock().millisecondsSinceEpoch;
    final task = _ensureTask(conv, now);
    task.title = conv.title;
    task.phase = TaskLivePhase.waitingInput;
    task.detail = _zh ? '等待回答问题' : 'Waiting for answer';
    task.updatedAtMs = now;
    await _syncLiveActivity(immediate: true);

    if (!prefs.notifyOnQuestionAndPlan) return;
    await _dispatchNotificationIfEligible(
      conversationId: conv.id,
      eventType: TaskAlertEventType.question,
      rawTitle: _zh ? '${conv.title} · 等待回复' : '${conv.title} · Input needed',
      rawBody: question.prompt,
      statusOnlyTitle: _zh ? 'AgentLink · 等待回复' : 'AgentLink · Input needed',
      statusOnlyBody: _zh ? 'Agent 提出了一个问题等待你的回答' : 'Agent asked a question',
      interruptionLevel: 'timeSensitive',
    );
  }

  Future<void> handlePlanReviewRequested(
    ConversationRecord conv,
    PendingPlanReview plan,
  ) async {
    final now = clock().millisecondsSinceEpoch;
    final task = _ensureTask(conv, now);
    task.title = conv.title;
    task.phase = TaskLivePhase.waitingInput;
    task.detail = _zh ? '等待确认计划' : 'Plan review needed';
    task.updatedAtMs = now;
    await _syncLiveActivity(immediate: true);

    if (!prefs.notifyOnQuestionAndPlan) return;
    await _dispatchNotificationIfEligible(
      conversationId: conv.id,
      eventType: TaskAlertEventType.planReview,
      rawTitle: _zh ? '${conv.title} · 计划待确认' : '${conv.title} · Plan review',
      rawBody: plan.title.trim().isNotEmpty
          ? plan.title
          : (_zh ? 'Agent 生成了执行计划等待你的确认' : 'Agent generated a plan for review'),
      statusOnlyTitle: _zh ? 'AgentLink · 计划待确认' : 'AgentLink · Plan review',
      statusOnlyBody: _zh ? '有待确认的 Agent 执行计划' : 'An agent plan is ready for review',
      interruptionLevel: 'timeSensitive',
    );
  }

  Future<void> handleInteractionResolved(
    ConversationRecord conv,
    String requestId,
  ) async {
    final now = clock().millisecondsSinceEpoch;
    final task = _activeTasks[conv.id];
    if (task != null && task.needsAttention) {
      task.phase = TaskLivePhase.running;
      task.detail = _zh ? '继续执行' : 'Resuming';
      task.updatedAtMs = now;
      await _syncLiveActivity(immediate: true);
    }
    await cancelNotificationsForConversation(conv.id);
  }

  Future<void> handleTurnFinished(
    ConversationRecord conv,
    String summary,
    int elapsedMs,
  ) async {
    final now = clock().millisecondsSinceEpoch;
    final finished = _activeTasks.remove(conv.id);
    if (_activeTasks.isNotEmpty) {
      await _syncLiveActivity(immediate: true);
    } else if (finished != null && prefs.liveActivityEnabled) {
      final finalPayload = _buildLivePayload(
        conversationId: conv.id,
        rawTitle: conv.title,
        phase: TaskLivePhase.completed,
        rawDetail: _zh ? '任务已完成' : 'Completed',
        startedAtMs: finished.startedAtMs,
        activeCount: 0,
        attentionCount: 0,
        nowMs: now,
      );
      await _endLiveActivity(
        finalPayload,
        prefs.liveActivityDismissalPolicy.seconds,
      );
    }

    if (summary.trim().isEmpty) return;
    if (!prefs.notifyOnCompleted) return;
    final minMs = prefs.minCompletedDurationSec * 1000;
    if (elapsedMs < minMs) return;

    await _dispatchNotificationIfEligible(
      conversationId: conv.id,
      eventType: TaskAlertEventType.completed,
      rawTitle: conv.title,
      rawBody: summary,
      statusOnlyTitle: _zh ? 'AgentLink · 任务已完成' : 'AgentLink · Task completed',
      statusOnlyBody: _zh ? '一个 Agent 任务已执行完成' : 'An agent task has finished',
      interruptionLevel: 'active',
    );
  }

  Future<void> handleTurnFailed(ConversationRecord conv, String reason) async {
    final now = clock().millisecondsSinceEpoch;
    final failedTask = _activeTasks.remove(conv.id);
    if (failedTask != null && failedTask.failureNotified) return;
    if (failedTask != null) failedTask.failureNotified = true;

    if (_activeTasks.isNotEmpty) {
      await _syncLiveActivity(immediate: true);
    } else if (failedTask != null && prefs.liveActivityEnabled) {
      final finalPayload = _buildLivePayload(
        conversationId: conv.id,
        rawTitle: conv.title,
        phase: TaskLivePhase.failed,
        rawDetail: _zh ? '执行中断' : 'Interrupted',
        startedAtMs: failedTask.startedAtMs,
        activeCount: 0,
        attentionCount: 0,
        nowMs: now,
      );
      await _endLiveActivity(
        finalPayload,
        prefs.liveActivityDismissalPolicy.seconds,
      );
    }

    if (!prefs.notifyOnFailure) return;
    await _dispatchNotificationIfEligible(
      conversationId: conv.id,
      eventType: TaskAlertEventType.failure,
      rawTitle: _zh ? '${conv.title} · 任务中断' : '${conv.title} · Task failed',
      rawBody: reason.trim().isNotEmpty
          ? reason
          : (_zh ? '任务执行失败或连接意外断开' : 'Task failed or disconnected'),
      statusOnlyTitle: _zh ? 'AgentLink · 任务异常' : 'AgentLink · Task error',
      statusOnlyBody: _zh ? '一个 Agent 任务发生异常或中断' : 'An agent task encountered an error',
      interruptionLevel: 'timeSensitive',
    );
  }

  Future<void> sendTestNotification() async {
    final privacy = prefs.notificationPrivacyMode;
    final isStatusOnly = privacy == NotificationPrivacyMode.statusOnly;
    final title = isStatusOnly
        ? (_zh ? 'AgentLink · 测试通知' : 'AgentLink · Test notification')
        : (_zh ? 'AgentLink · 任务完成示例' : 'AgentLink · Sample task finished');
    final body = isStatusOnly
        ? (_zh ? '这是一条隐私模式测试通知' : 'Privacy mode test notification')
        : (_zh
              ? '通知通道已就绪，点击可返回 AgentLink'
              : 'Task notifications are active. Tap to return to AgentLink.');
    final payload = LocalNotificationPayload(
      id: 'agentlink-test-${clock().millisecondsSinceEpoch}',
      conversationId: _activeConversationId,
      threadId: 'agentlink-test',
      eventType: TaskAlertEventType.test,
      title: title,
      body: body,
      playSound: prefs.notificationSoundEnabled,
      interruptionLevel: 'active',
      presentInForeground: true,
    );
    await _dispatchRawNotification(payload);
  }

  Future<bool> previewLiveActivity() async {
    if (!prefs.liveActivityEnabled) return false;
    final now = clock().millisecondsSinceEpoch;
    final payload = _buildLivePayload(
      conversationId: _activeConversationId.isNotEmpty
          ? _activeConversationId
          : 'preview',
      rawTitle: _zh ? 'Agent 任务预览' : 'Agent Task Preview',
      phase: TaskLivePhase.tool,
      rawDetail: _zh ? '正在运行测试检查' : 'Running verification',
      startedAtMs: now,
      activeCount: 1,
      attentionCount: 0,
      nowMs: now,
    );
    if (liveUpdateOverride != null) {
      await liveUpdateOverride!(payload);
      return true;
    }
    try {
      final ok = await _liveActivityChannel.invokeMethod<bool>(
        'previewSample',
        {...payload.toChannelArgs(), 'durationSec': 10},
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> cancelNotificationsForConversation(String conversationId) async {
    if (conversationId.isEmpty) return;
    if (cancelOverride != null) {
      await cancelOverride!(conversationId);
      return;
    }
    try {
      await _notifyChannel.invokeMethod<void>('cancelByConversation', {
        'conversationId': conversationId,
      });
    } catch (_) {}
  }

  Future<void> reconcileLiveActivities() async {
    final hasRunning = _activeTasks.isNotEmpty && prefs.liveActivityEnabled;
    if (liveReconcileOverride != null) {
      await liveReconcileOverride!(hasRunning);
      return;
    }
    try {
      await _liveActivityChannel.invokeMethod<void>('reconcile', {
        'hasRunningTasks': hasRunning,
      });
    } catch (_) {}
    if (hasRunning) {
      await _syncLiveActivity(immediate: true);
    }
  }

  _TrackedTask _ensureTask(ConversationRecord conv, int nowMs) {
    return _activeTasks.putIfAbsent(
      conv.id,
      () => _TrackedTask(
        conversationId: conv.id,
        title: conv.title,
        phase: TaskLivePhase.running,
        detail: _zh ? '执行中' : 'Running',
        startedAtMs: nowMs,
        updatedAtMs: nowMs,
      ),
    );
  }

  Future<void> _dispatchNotificationIfEligible({
    required String conversationId,
    required TaskAlertEventType eventType,
    required String rawTitle,
    required String rawBody,
    required String statusOnlyTitle,
    required String statusOnlyBody,
    required String interruptionLevel,
  }) async {
    if (!prefs.notificationsEnabled) return;
    final otherChatActive =
        !_appInBackground &&
        prefs.notifyWhenOtherChatActive &&
        conversationId.isNotEmpty &&
        conversationId != _activeConversationId;
    if (!_appInBackground && !otherChatActive) return;

    final statusOnly =
        prefs.notificationPrivacyMode == NotificationPrivacyMode.statusOnly;
    final title = statusOnly ? statusOnlyTitle : _sanitizeText(rawTitle, 80);
    final body = statusOnly ? statusOnlyBody : _sanitizeText(rawBody, 140);

    final payload = LocalNotificationPayload(
      id: 'agentlink-${eventType.name}-$conversationId-${clock().millisecondsSinceEpoch}',
      conversationId: conversationId,
      threadId: conversationId.isEmpty ? 'agentlink-general' : conversationId,
      eventType: eventType,
      title: title.isEmpty ? 'AgentLink' : title,
      body: body,
      playSound: prefs.notificationSoundEnabled,
      interruptionLevel: interruptionLevel,
      presentInForeground: otherChatActive,
    );
    await _dispatchRawNotification(payload);
  }

  Future<void> _dispatchRawNotification(LocalNotificationPayload payload) async {
    if (notifyOverride != null) {
      await notifyOverride!(payload);
      return;
    }
    try {
      await _notifyChannel.invokeMethod<void>(
        'showNotification',
        payload.toChannelArgs(),
      );
    } catch (_) {}
  }

  Future<void> _syncLiveActivity({required bool immediate}) async {
    if (_disposed || !prefs.liveActivityEnabled) return;
    final primary = _selectPrimaryTask();
    if (primary == null) return;

    final nowMs = clock().millisecondsSinceEpoch;
    final attentionCount = _activeTasks.values
        .where((t) => t.needsAttention)
        .length;
    final payload = _buildLivePayload(
      conversationId: primary.conversationId,
      rawTitle: primary.title,
      phase: primary.phase,
      rawDetail: primary.detail,
      startedAtMs: primary.startedAtMs,
      activeCount: _activeTasks.length,
      attentionCount: attentionCount,
      nowMs: nowMs,
    );

    if (_lastLivePayload != null &&
        _lastLivePayload!.semanticallyEquals(payload)) {
      return;
    }

    final elapsedSincePush = nowMs - _lastLivePushMs;
    final minIntervalMs = throttleInterval.inMilliseconds;
    if (!immediate && _lastLivePushMs > 0 && elapsedSincePush < minIntervalMs) {
      _throttleTimer ??= Timer(
        Duration(milliseconds: minIntervalMs - elapsedSincePush),
        () {
          _throttleTimer = null;
          unawaited(_syncLiveActivity(immediate: true));
        },
      );
      return;
    }

    _throttleTimer?.cancel();
    _throttleTimer = null;
    _lastLivePushMs = nowMs;
    _lastLivePayload = payload;
    await _pushLiveUpdate(payload);
  }

  _TrackedTask? _selectPrimaryTask() {
    if (_activeTasks.isEmpty) return null;
    final attentionTasks = _activeTasks.values
        .where((t) => t.needsAttention)
        .toList();
    if (attentionTasks.isNotEmpty) {
      attentionTasks.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
      return attentionTasks.first;
    }
    final activeCurrent = _activeTasks[_activeConversationId];
    if (activeCurrent != null) return activeCurrent;
    final all = _activeTasks.values.toList()
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return all.first;
  }

  LiveActivityPayload _buildLivePayload({
    required String conversationId,
    required String rawTitle,
    required TaskLivePhase phase,
    required String rawDetail,
    required int startedAtMs,
    required int activeCount,
    required int attentionCount,
    required int nowMs,
  }) {
    final statusOnly =
        prefs.liveActivityDetailMode == LiveActivityDetailMode.statusOnly;
    final title = statusOnly
        ? (_zh ? 'Agent 任务' : 'Agent Task')
        : _sanitizeText(rawTitle, 48);
    final detail = statusOnly ? '' : _sanitizeText(rawDetail, 60);
    return LiveActivityPayload(
      conversationId: conversationId,
      title: title.isEmpty ? 'AgentLink' : title,
      phase: phase,
      detail: detail,
      startedAtMs: startedAtMs,
      activeCount: activeCount,
      attentionCount: attentionCount,
      updatedAtMs: nowMs,
    );
  }

  Future<void> _pushLiveUpdate(LiveActivityPayload payload) async {
    if (liveUpdateOverride != null) {
      await liveUpdateOverride!(payload);
      return;
    }
    try {
      await _liveActivityChannel.invokeMethod<void>(
        'startOrUpdate',
        payload.toChannelArgs(),
      );
    } catch (_) {}
  }

  Future<void> _endLiveActivity(
    LiveActivityPayload? finalPayload,
    int? dismissAfterSeconds,
  ) async {
    _throttleTimer?.cancel();
    _throttleTimer = null;
    _lastLivePayload = null;
    if (liveEndOverride != null) {
      await liveEndOverride!(finalPayload, dismissAfterSeconds);
      return;
    }
    try {
      await _liveActivityChannel.invokeMethod<void>('end', {
        'finalState': finalPayload?.toChannelArgs(),
        'dismissAfterSeconds': dismissAfterSeconds,
      });
    } catch (_) {}
  }

  static String _sanitizeText(String input, int maxLen) {
    final cleaned = SecretRedactor.redact(
      input,
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.length <= maxLen) return cleaned;
    return '${cleaned.substring(0, maxLen)}…';
  }

  void dispose() {
    _disposed = true;
    _throttleTimer?.cancel();
    _throttleTimer = null;
    prefs.removeListener(_onPrefsChanged);
    if (_channelBound) {
      _notifyChannel.setMethodCallHandler(null);
      _channelBound = false;
    }
  }
}

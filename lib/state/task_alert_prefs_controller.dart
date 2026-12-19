import 'package:flutter/foundation.dart';

import '../storage/preferences_store.dart';

enum NotificationPrivacyMode { summary, statusOnly }

enum LiveActivityDetailMode { stepDetail, statusOnly }

enum LiveActivityDismissalPolicy { immediate, after15s, after30s, manual }

extension LiveActivityDismissalPolicyExt on LiveActivityDismissalPolicy {
  int? get seconds => switch (this) {
    LiveActivityDismissalPolicy.immediate => 0,
    LiveActivityDismissalPolicy.after15s => 15,
    LiveActivityDismissalPolicy.after30s => 30,
    LiveActivityDismissalPolicy.manual => null,
  };
}

/// Persists fine-grained task notification and iOS Live Activity / Dynamic
/// Island preferences, migrating legacy `turnNotificationsEnabled` cleanly.
class TaskAlertPrefsController extends ChangeNotifier {
  static const List<int> completedDurationOptions = [0, 5, 15, 30];

  final PreferencesStore prefs;

  bool notificationsEnabled = true;
  bool notifyOnCompleted = true;
  bool notifyOnApproval = true;
  bool notifyOnQuestionAndPlan = true;
  bool notifyOnFailure = true;
  bool notifyWhenOtherChatActive = true;
  int minCompletedDurationSec = 5;
  bool notificationSoundEnabled = true;
  NotificationPrivacyMode notificationPrivacyMode =
      NotificationPrivacyMode.summary;

  bool liveActivityEnabled = true;
  LiveActivityDetailMode liveActivityDetailMode =
      LiveActivityDetailMode.stepDetail;
  LiveActivityDismissalPolicy liveActivityDismissalPolicy =
      LiveActivityDismissalPolicy.after30s;

  bool _loaded = false;
  bool _disposed = false;

  TaskAlertPrefsController({PreferencesStore? prefs})
    : prefs = prefs ?? PreferencesStore();

  bool get loaded => _loaded;

  Future<void> load() async {
    try {
      final saved = await prefs.loadTaskAlertPrefs();
      if (_disposed) return;
      if (saved != null) {
        notificationsEnabled = saved['notificationsEnabled'] as bool? ?? true;
        notifyOnCompleted = saved['notifyOnCompleted'] as bool? ?? true;
        notifyOnApproval = saved['notifyOnApproval'] as bool? ?? true;
        notifyOnQuestionAndPlan =
            saved['notifyOnQuestionAndPlan'] as bool? ?? true;
        notifyOnFailure = saved['notifyOnFailure'] as bool? ?? true;
        notifyWhenOtherChatActive =
            saved['notifyWhenOtherChatActive'] as bool? ?? true;
        final dur = (saved['minCompletedDurationSec'] as num?)?.toInt() ?? 5;
        minCompletedDurationSec = completedDurationOptions.contains(dur)
            ? dur
            : 5;
        notificationSoundEnabled =
            saved['notificationSoundEnabled'] as bool? ?? true;
        notificationPrivacyMode = _parseEnum(
          NotificationPrivacyMode.values,
          saved['notificationPrivacyMode'] as String?,
          NotificationPrivacyMode.summary,
        );
        liveActivityEnabled = saved['liveActivityEnabled'] as bool? ?? true;
        liveActivityDetailMode = _parseEnum(
          LiveActivityDetailMode.values,
          saved['liveActivityDetailMode'] as String?,
          LiveActivityDetailMode.stepDetail,
        );
        liveActivityDismissalPolicy = _parseEnum(
          LiveActivityDismissalPolicy.values,
          saved['liveActivityDismissalPolicy'] as String?,
          LiveActivityDismissalPolicy.after30s,
        );
      } else {
        // Migrate legacy boolean seamlessly on first load.
        notificationsEnabled = await prefs.loadNotificationsEnabled();
      }
    } catch (_) {}
    _loaded = true;
    _safeNotify();
  }

  T _parseEnum<T extends Enum>(List<T> values, String? raw, T fallback) =>
      (raw == null ? null : values.asNameMap()[raw]) ?? fallback;

  Future<void> setNotificationsEnabled(bool value) async {
    if (notificationsEnabled == value) return;
    notificationsEnabled = value;
    _safeNotify();
    await _persist();
  }

  Future<void> setNotifyOnCompleted(bool value) async {
    if (notifyOnCompleted == value) return;
    notifyOnCompleted = value;
    _safeNotify();
    await _persist();
  }

  Future<void> setNotifyOnApproval(bool value) async {
    if (notifyOnApproval == value) return;
    notifyOnApproval = value;
    _safeNotify();
    await _persist();
  }

  Future<void> setNotifyOnQuestionAndPlan(bool value) async {
    if (notifyOnQuestionAndPlan == value) return;
    notifyOnQuestionAndPlan = value;
    _safeNotify();
    await _persist();
  }

  Future<void> setNotifyOnFailure(bool value) async {
    if (notifyOnFailure == value) return;
    notifyOnFailure = value;
    _safeNotify();
    await _persist();
  }

  Future<void> setNotifyWhenOtherChatActive(bool value) async {
    if (notifyWhenOtherChatActive == value) return;
    notifyWhenOtherChatActive = value;
    _safeNotify();
    await _persist();
  }

  Future<void> setMinCompletedDurationSec(int seconds) async {
    final normalized = completedDurationOptions.contains(seconds) ? seconds : 5;
    if (minCompletedDurationSec == normalized) return;
    minCompletedDurationSec = normalized;
    _safeNotify();
    await _persist();
  }

  Future<void> setNotificationSoundEnabled(bool value) async {
    if (notificationSoundEnabled == value) return;
    notificationSoundEnabled = value;
    _safeNotify();
    await _persist();
  }

  Future<void> setNotificationPrivacyMode(NotificationPrivacyMode value) async {
    if (notificationPrivacyMode == value) return;
    notificationPrivacyMode = value;
    _safeNotify();
    await _persist();
  }

  Future<void> setLiveActivityEnabled(bool value) async {
    if (liveActivityEnabled == value) return;
    liveActivityEnabled = value;
    _safeNotify();
    await _persist();
  }

  Future<void> setLiveActivityDetailMode(LiveActivityDetailMode value) async {
    if (liveActivityDetailMode == value) return;
    liveActivityDetailMode = value;
    _safeNotify();
    await _persist();
  }

  Future<void> setLiveActivityDismissalPolicy(
    LiveActivityDismissalPolicy value,
  ) async {
    if (liveActivityDismissalPolicy == value) return;
    liveActivityDismissalPolicy = value;
    _safeNotify();
    await _persist();
  }

  Future<void> resetDefaults() async {
    notificationsEnabled = true;
    notifyOnCompleted = true;
    notifyOnApproval = true;
    notifyOnQuestionAndPlan = true;
    notifyOnFailure = true;
    notifyWhenOtherChatActive = true;
    minCompletedDurationSec = 5;
    notificationSoundEnabled = true;
    notificationPrivacyMode = NotificationPrivacyMode.summary;
    liveActivityEnabled = true;
    liveActivityDetailMode = LiveActivityDetailMode.stepDetail;
    liveActivityDismissalPolicy = LiveActivityDismissalPolicy.after30s;
    _safeNotify();
    await _persist();
  }

  Map<String, dynamic> toJson() => {
    'notificationsEnabled': notificationsEnabled,
    'notifyOnCompleted': notifyOnCompleted,
    'notifyOnApproval': notifyOnApproval,
    'notifyOnQuestionAndPlan': notifyOnQuestionAndPlan,
    'notifyOnFailure': notifyOnFailure,
    'notifyWhenOtherChatActive': notifyWhenOtherChatActive,
    'minCompletedDurationSec': minCompletedDurationSec,
    'notificationSoundEnabled': notificationSoundEnabled,
    'notificationPrivacyMode': notificationPrivacyMode.name,
    'liveActivityEnabled': liveActivityEnabled,
    'liveActivityDetailMode': liveActivityDetailMode.name,
    'liveActivityDismissalPolicy': liveActivityDismissalPolicy.name,
  };

  Future<void> _persist() async {
    try {
      await prefs.saveTaskAlertPrefs(toJson());
      await prefs.saveNotificationsEnabled(notificationsEnabled);
    } catch (_) {}
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

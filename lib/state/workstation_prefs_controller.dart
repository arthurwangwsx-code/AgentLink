import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../storage/preferences_store.dart';
import '../storage/redactor.dart';
import 'task_alert_prefs_controller.dart';

/// Persists hardware keyboard preferences and background turn notification
/// settings, and dispatches redacted local notifications when backgrounded.
class WorkstationPrefsController extends ChangeNotifier {
  static const MethodChannel _notifyChannel = MethodChannel(
    'agent_chat/notifications',
  );

  final PreferencesStore prefs;
  final TaskAlertPrefsController? alertPrefs;
  final Future<void> Function(String title, String body, String conversationId)?
  dispatchOverride;

  bool hardwareEnterSends = false;
  bool _notificationsEnabled = true;
  bool _appInBackground = false;
  bool _loaded = false;
  bool _disposed = false;

  WorkstationPrefsController({
    PreferencesStore? prefs,
    this.alertPrefs,
    this.dispatchOverride,
  }) : prefs = prefs ?? PreferencesStore() {
    alertPrefs?.addListener(_onAlertPrefsChanged);
  }

  bool get loaded => _loaded;
  bool get appInBackground => _appInBackground;
  bool get notificationsEnabled =>
      alertPrefs?.notificationsEnabled ?? _notificationsEnabled;
  set notificationsEnabled(bool value) {
    _notificationsEnabled = value;
    if (alertPrefs != null) {
      alertPrefs!.notificationsEnabled = value;
    }
  }

  void _onAlertPrefsChanged() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() async {
    try {
      hardwareEnterSends = await prefs.loadHardwareEnterSends();
      if (alertPrefs != null) {
        if (!alertPrefs!.loaded) {
          await alertPrefs!.load();
        }
        _notificationsEnabled = alertPrefs!.notificationsEnabled;
      } else {
        _notificationsEnabled = await prefs.loadNotificationsEnabled();
      }
    } catch (_) {}
    _loaded = true;
    if (!_disposed) notifyListeners();
  }

  Future<void> setHardwareEnterSends(bool value) async {
    if (hardwareEnterSends == value) return;
    hardwareEnterSends = value;
    if (!_disposed) notifyListeners();
    try {
      await prefs.saveHardwareEnterSends(value);
    } catch (_) {}
  }

  Future<void> setNotificationsEnabled(bool value) async {
    if (alertPrefs != null) {
      await alertPrefs!.setNotificationsEnabled(value);
      return;
    }
    if (_notificationsEnabled == value) return;
    _notificationsEnabled = value;
    if (!_disposed) notifyListeners();
    try {
      await prefs.saveNotificationsEnabled(value);
    } catch (_) {}
  }

  Future<void> resetDefaults() async {
    await setHardwareEnterSends(false);
    if (alertPrefs != null) {
      await alertPrefs!.resetDefaults();
    } else {
      await setNotificationsEnabled(true);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    alertPrefs?.removeListener(_onAlertPrefsChanged);
    super.dispose();
  }

  void setAppInBackground(bool value) {
    _appInBackground = value;
  }

  /// Dispatches a redacted local notification if the app is currently
  /// backgrounded and notifications are enabled.
  Future<void> notifyIfBackgrounded({
    required String title,
    required String body,
    required String conversationId,
  }) async {
    if (!_appInBackground || !notificationsEnabled) return;
    final safeTitle = SecretRedactor.redact(title).trim();
    final rawBody = SecretRedactor.redact(body).replaceAll('\n', ' ').trim();
    final safeBody = rawBody.length > 140
        ? '${rawBody.substring(0, 140)}…'
        : rawBody;
    if (dispatchOverride != null) {
      await dispatchOverride!(safeTitle, safeBody, conversationId);
      return;
    }
    try {
      await _notifyChannel.invokeMethod<void>('showNotification', {
        'title': safeTitle,
        'body': safeBody,
        'conversationId': conversationId,
      });
    } catch (_) {
      // Safe no-op when native channel is unavailable (tests / desktop).
    }
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum OsPermissionStatus {
  granted,
  denied,
  permanentlyDenied,
  unsupported,
  unknown,
}

/// Queries and requests OS-level permissions (Notifications, Live Activities,
/// Microphone) via `agent_chat/permissions` native bridges, with safe headless
/// fallbacks.
class SystemPermissionsController extends ChangeNotifier {
  static const MethodChannel _channel = MethodChannel('agent_chat/permissions');

  OsPermissionStatus notifications = OsPermissionStatus.unknown;
  OsPermissionStatus liveActivities = OsPermissionStatus.unknown;
  OsPermissionStatus microphone = OsPermissionStatus.unknown;
  bool loading = false;

  static OsPermissionStatus parseStatus(Object? raw) => switch (raw?.toString()) {
    'granted' => OsPermissionStatus.granted,
    'denied' => OsPermissionStatus.denied,
    'permanentlyDenied' => OsPermissionStatus.permanentlyDenied,
    'unsupported' => OsPermissionStatus.unsupported,
    _ => OsPermissionStatus.unknown,
  };

  Future<void> refresh() async {
    loading = true;
    notifyListeners();
    try {
      final result = await _channel.invokeMapMethod<String, Object?>('checkAll');
      if (result != null) {
        notifications = parseStatus(result['notifications']);
        liveActivities = parseStatus(result['liveActivities']);
        microphone = parseStatus(result['microphone']);
      }
    } catch (_) {
      // Headless/unit test environment without native channel.
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<OsPermissionStatus> request(String kind) async {
    try {
      final res = await _channel.invokeMethod<String>('requestPermission', {
        'kind': kind,
      });
      final parsed = parseStatus(res);
      if (kind == 'notifications') {
        notifications = parsed;
      } else if (kind == 'microphone') {
        microphone = parsed;
      }
      notifyListeners();
      return parsed;
    } catch (_) {
      return OsPermissionStatus.unknown;
    }
  }

  Future<void> openAppSettings() async {
    try {
      await _channel.invokeMethod<void>('openAppSettings');
    } catch (_) {}
  }
}

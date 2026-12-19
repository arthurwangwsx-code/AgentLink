import 'package:flutter/foundation.dart';

import '../storage/preferences_store.dart';

enum GlobalPermissionPolicy {
  /// Show interactive ApprovalCard in chat; user chooses Allow once / Allow for chat / Deny.
  ask('ask'),
  autoApprove('auto_approve'),

  /// Strictly deny all remote agent tool permission requests automatically.
  strictDeny('strict_deny');

  final String wireName;
  const GlobalPermissionPolicy(this.wireName);

  static GlobalPermissionPolicy parse(String? raw) {
    if (raw == autoApprove.wireName) return autoApprove;
    if (raw == strictDeny.wireName) return GlobalPermissionPolicy.strictDeny;
    return GlobalPermissionPolicy.ask;
  }
}

class PermissionPolicyController extends ChangeNotifier {
  final PreferencesStore _prefs;
  GlobalPermissionPolicy _policy;
  bool _disposed = false;

  PermissionPolicyController({
    PreferencesStore? prefs,
    GlobalPermissionPolicy initialPolicy = GlobalPermissionPolicy.ask,
  }) : _prefs = prefs ?? PreferencesStore(),
       _policy = initialPolicy;

  GlobalPermissionPolicy get policy => _policy;

  String get selectionCode => _policy.wireName;

  bool get isAutoApprove => _policy == GlobalPermissionPolicy.autoApprove;

  bool get isStrictDeny => _policy == GlobalPermissionPolicy.strictDeny;

  Future<void> load() async {
    try {
      final raw = await _prefs.loadPermissionPolicyCode();
      if (_disposed) return;
      final parsed = GlobalPermissionPolicy.parse(raw);
      if (parsed != _policy) {
        _policy = parsed;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> setPolicy(GlobalPermissionPolicy next) async {
    if (_policy == next || _disposed) return;
    _policy = next;
    notifyListeners();
    try {
      await _prefs.savePermissionPolicyCode(next.wireName);
    } catch (_) {}
  }

  Future<void> reset() => setPolicy(GlobalPermissionPolicy.ask);

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/agent_capabilities.dart';

class CachedBackendProfile {
  final AgentCapabilities capabilities;
  final BackendDefaults defaults;

  const CachedBackendProfile({
    required this.capabilities,
    required this.defaults,
  });

  Map<String, dynamic> toJson() => {
    'capabilities': capabilities.toJson(),
    'defaults': defaults.toJson(),
  };

  factory CachedBackendProfile.fromJson(Map<String, dynamic> json) =>
      CachedBackendProfile(
        capabilities: json['capabilities'] is Map<String, dynamic>
            ? AgentCapabilities.fromJson(
                json['capabilities'] as Map<String, dynamic>,
              )
            : AgentCapabilities.empty,
        defaults: json['defaults'] is Map<String, dynamic>
            ? BackendDefaults.fromJson(json['defaults'] as Map<String, dynamic>)
            : const BackendDefaults(),
      );
}

/// Caches last-seen capabilities and user default model/effort/mode per
/// `(hostKey, backendId)` so users can pick model & effort before turn 1.
class CapabilitiesCacheStore {
  static const _prefix = 'agent_caps_v1:';

  String _storageKey(String hostKey, String backendId) =>
      '$_prefix$hostKey|$backendId';

  Future<CachedBackendProfile?> load(String hostKey, String backendId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey(hostKey, backendId));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return CachedBackendProfile.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(
    String hostKey,
    String backendId,
    CachedBackendProfile profile,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _storageKey(hostKey, backendId),
        jsonEncode(profile.toJson()),
      );
    } catch (_) {}
  }

  Future<void> forgetHost(String hostKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().where(
        (k) => k.startsWith('$_prefix$hostKey|'),
      )) {
        await prefs.remove(key);
      }
    } catch (_) {}
  }

  Future<void> saveDefaults(
    String hostKey,
    String backendId,
    BackendDefaults defaults,
  ) async {
    final existing = await load(hostKey, backendId);
    await save(
      hostKey,
      backendId,
      CachedBackendProfile(
        capabilities: existing?.capabilities ?? AgentCapabilities.empty,
        defaults: defaults,
      ),
    );
  }
}

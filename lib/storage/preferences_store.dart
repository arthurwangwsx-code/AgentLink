import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/agent_profile.dart';
import '../domain/custom_agent_profile.dart';
import '../domain/host_profile.dart';
import '../domain/host_workspace_models.dart';

class PreferencesStore {
  static const _hostsKey = 'verifiedHosts';
  static const _lastHostKey = 'lastConnectedHostKey';
  static const _lastAgentHintKey = 'lastConnectedAgentHintV1';
  static const _autoReconnectKey = 'autoReconnectLastHost';
  static const _customAgentsKey = 'customAgentsV1';
  static const _backendConfigsKey = 'agentBackendConfigsV1';
  static const _workspacesKey = 'hostWorkspacesV1';
  static const _activeWorkspaceByHostKey = 'activeWorkspaceByHostV1';
  static const _foldersKey = 'chatFoldersV1';
  static const _localeKey = 'appLocale';
  static const _themeKey = 'themeMode';
  static const _permissionPolicyKey = 'permissionPolicy';
  static const _enterSendsKey = 'hardwareEnterSends';
  static const _notificationsEnabledKey = 'turnNotificationsEnabled';
  static const _taskAlertPrefsKey = 'taskAlertPrefsV1';
  static const _onboardingCompletedKey = 'onboardingCompletedV1';

  Future<Map<String, HostProfile>> loadHosts() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_hostsKey) ?? const [];
    final result = <String, HostProfile>{};
    for (final item in list) {
      try {
        final host = HostProfile.fromJson(
          jsonDecode(item) as Map<String, dynamic>,
        );
        result[host.hostKey] = host;
      } catch (_) {}
    }
    return result;
  }

  Future<void> saveHosts(Iterable<HostProfile> hosts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _hostsKey,
      hosts.map((h) => jsonEncode(h.toJson())).toList(),
    );
  }

  Future<String?> loadLocaleCode() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_localeKey);
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  Future<void> saveLocaleCode(String? code) async {
    final prefs = await SharedPreferences.getInstance();
    if (code == null || code.isEmpty) {
      await prefs.remove(_localeKey);
    } else {
      await prefs.setString(_localeKey, code);
    }
  }

  Future<String?> loadThemeModeCode() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_themeKey);
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  Future<void> saveThemeModeCode(String? code) async {
    final prefs = await SharedPreferences.getInstance();
    if (code == null || code.isEmpty || code == 'system') {
      await prefs.remove(_themeKey);
    } else {
      await prefs.setString(_themeKey, code);
    }
  }

  Future<String?> loadPermissionPolicyCode() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_permissionPolicyKey);
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  Future<void> savePermissionPolicyCode(String? code) async {
    final prefs = await SharedPreferences.getInstance();
    if (code == null || code.isEmpty || code == 'ask') {
      await prefs.remove(_permissionPolicyKey);
    } else {
      await prefs.setString(_permissionPolicyKey, code);
    }
  }

  Future<List<WorkspaceRecord>> loadWorkspaces() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_workspacesKey) ?? const [];
    final out = <WorkspaceRecord>[];
    for (final item in list) {
      try {
        final record = WorkspaceRecord.fromJson(
          jsonDecode(item) as Map<String, dynamic>,
        );
        if (record.id.isNotEmpty && record.hostKey.isNotEmpty) {
          out.add(record);
        }
      } catch (_) {}
    }
    return out;
  }

  Future<void> saveWorkspaces(Iterable<WorkspaceRecord> workspaces) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _workspacesKey,
      workspaces.map((w) => jsonEncode(w.toJson())).toList(),
    );
  }

  Future<Map<String, String>> loadActiveWorkspaces() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_activeWorkspaceByHostKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, v.toString()));
    } catch (_) {
      return {};
    }
  }

  Future<void> saveActiveWorkspaces(Map<String, String> activeByHost) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_activeWorkspaceByHostKey, jsonEncode(activeByHost));
  }

  Future<List<Map<String, dynamic>>> loadFolders() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_foldersKey) ?? const [];
    final out = <Map<String, dynamic>>[];
    for (final item in list) {
      try {
        final decoded = jsonDecode(item);
        if (decoded is Map<String, dynamic>) out.add(decoded);
      } catch (_) {}
    }
    return out;
  }

  Future<void> saveFolders(List<Map<String, dynamic>> folders) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_foldersKey, folders.map(jsonEncode).toList());
  }

  Future<bool> loadHardwareEnterSends() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_enterSendsKey) ?? false;
  }

  Future<void> saveHardwareEnterSends(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enterSendsKey, value);
  }

  Future<bool> loadNotificationsEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_notificationsEnabledKey) ?? true;
  }

  Future<void> saveNotificationsEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_notificationsEnabledKey, value);
  }

  Future<Map<String, dynamic>?> loadTaskAlertPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_taskAlertPrefsKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveTaskAlertPrefs(Map<String, dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_taskAlertPrefsKey, jsonEncode(data));
  }

  Future<bool> loadOnboardingCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_onboardingCompletedKey) ?? false;
  }

  Future<void> saveOnboardingCompleted(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onboardingCompletedKey, value);
  }

  Future<bool> loadAutoReconnectLastHost() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_autoReconnectKey) ?? true;
  }

  Future<void> saveAutoReconnectLastHost(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoReconnectKey, value);
  }

  Future<String?> loadLastHostKey() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_lastHostKey);
    return (raw == null || raw.isEmpty) ? null : raw;
  }

  Future<void> saveLastHostKey(String? hostKey) async {
    final prefs = await SharedPreferences.getInstance();
    if (hostKey == null || hostKey.isEmpty) {
      await prefs.remove(_lastHostKey);
    } else {
      await prefs.setString(_lastHostKey, hostKey);
    }
  }

  Future<Map<String, String>?> loadLastAgentHint() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_lastAgentHintKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, v.toString()));
    } catch (_) {
      return null;
    }
  }

  Future<void> saveLastAgentHint({
    required String hostKey,
    required AgentProfile agent,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _lastAgentHintKey,
      jsonEncode({
        'hostKey': hostKey,
        'protocol': agent.protocol.wireName,
        'executable': agent.executable,
        'cwd': agent.cwd,
        'title': agent.title,
        if (agent.configId.isNotEmpty) 'configId': agent.configId,
      }),
    );
  }

  Future<List<CustomAgentConfig>> loadCustomAgents() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_customAgentsKey) ?? const [];
    final out = <CustomAgentConfig>[];
    for (final item in list) {
      try {
        final cfg = CustomAgentConfig.fromJson(
          jsonDecode(item) as Map<String, dynamic>,
        );
        if (cfg.id.isNotEmpty && cfg.hostKey.isNotEmpty) out.add(cfg);
      } catch (_) {}
    }
    return out;
  }

  Future<void> saveCustomAgents(Iterable<CustomAgentConfig> agents) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _customAgentsKey,
      agents.map((a) => jsonEncode(a.toJson())).toList(),
    );
  }

  Future<Map<String, AgentBackendConfig>> loadBackendConfigs() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_backendConfigsKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map(
        (k, v) =>
            MapEntry(k, AgentBackendConfig.fromJson(v as Map<String, dynamic>)),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> saveBackendConfigs(
    Map<String, AgentBackendConfig> configs,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _backendConfigsKey,
      jsonEncode(configs.map((k, v) => MapEntry(k, v.toJson()))),
    );
  }
}

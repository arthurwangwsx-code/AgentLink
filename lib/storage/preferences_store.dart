import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/host_profile.dart';

class PreferencesStore {
  static const _hostsKey = 'verifiedHosts';
  static const _localeKey = 'appLocale';
  static const _themeKey = 'themeMode';
  static const _permissionPolicyKey = 'permissionPolicy';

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
}

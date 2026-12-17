import 'package:flutter/material.dart';

import '../storage/preferences_store.dart';

class ThemeController extends ChangeNotifier {
  final PreferencesStore _prefs;
  ThemeMode _mode;
  bool _disposed = false;

  ThemeController({
    PreferencesStore? prefs,
    ThemeMode initialMode = ThemeMode.system,
  }) : _prefs = prefs ?? PreferencesStore(),
       _mode = initialMode;

  ThemeMode get themeMode => _mode;

  String get selectionCode => switch (_mode) {
    ThemeMode.system => 'system',
    ThemeMode.light => 'light',
    ThemeMode.dark => 'dark',
  };

  Future<void> load() async {
    try {
      final code = await _prefs.loadThemeModeCode();
      if (_disposed) return;
      final parsed = _parse(code);
      if (parsed != _mode) {
        _mode = parsed;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> setThemeCode(String? code) async {
    final next = _parse(code);
    if (_mode == next || _disposed) return;
    _mode = next;
    notifyListeners();
    try {
      await _prefs.saveThemeModeCode(selectionCode);
    } catch (_) {}
  }

  Future<void> reset() => setThemeCode('system');

  ThemeMode _parse(String? code) => switch (code) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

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

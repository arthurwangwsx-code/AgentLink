import 'package:flutter/material.dart';

import '../storage/preferences_store.dart';

class LocaleController extends ChangeNotifier {
  final PreferencesStore _prefs;
  Locale? _locale;
  bool _disposed = false;

  LocaleController({PreferencesStore? prefs, Locale? initialLocale})
    : _prefs = prefs ?? PreferencesStore(),
      _locale = initialLocale;

  Locale? get locale => _locale;

  String get selectionCode => _locale?.languageCode ?? 'system';

  Future<void> load() async {
    try {
      final code = await _prefs.loadLocaleCode();
      if (!_disposed && (code == 'zh' || code == 'en')) {
        _locale = Locale(code!);
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> setLocaleCode(String? code) async {
    final next = (code == null || code == 'system' || code.isEmpty)
        ? null
        : Locale(code);
    if (_locale == next || _disposed) return;
    _locale = next;
    notifyListeners();
    try {
      await _prefs.saveLocaleCode(next?.languageCode);
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

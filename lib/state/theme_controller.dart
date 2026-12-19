import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:adaptive_ui/adaptive_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';

import '../storage/preferences_store.dart';

class ThemeController extends ChangeNotifier with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refreshPlatform();
  }

  final PreferencesStore _prefs;
  ThemeMode _mode;
  static const _key = 'appearance.v1';
  static const _channel = MethodChannel('adaptive_ui/platform');
  int seed = UiTokens.accents.first;
  SurfaceStyle style = SurfaceStyle.platform;
  bool contrast = false,
      reduceMotion = false,
      reduceTransparency = false,
      dynamicColor = false;
  bool _glass = false, _opaque = false;
  int? systemSeed;
  int _revision = 0;
  ThemeData theme(Brightness b, {bool high = false}) =>
      UiTokens(
        style: reduceTransparency || _opaque || contrast || high
            ? SurfaceStyle.solid
            : style,
        motion: !reduceMotion,
        nativeGlass: _glass,
      ).theme(
        b,
        seed: dynamicColor ? systemSeed ?? seed : seed,
        contrast: contrast || high,
      );
  Future<void> refreshPlatform() async {
    try {
      final m = await _channel.invokeMapMethod<String, dynamic>('appearance');
      if (_disposed) return;
      _glass = m?['glass'] == true;
      _opaque = m?['opaque'] == true;
      systemSeed = m?['seed'] as int?;
      notifyListeners();
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  Future<void> update({
    int? color,
    SurfaceStyle? surface,
    bool? high,
    bool? motion,
    bool? opaque,
    bool? dynamicSeed,
  }) async {
    if (_disposed) return;
    _revision++;
    seed = color ?? seed;
    style = surface ?? style;
    contrast = high ?? contrast;
    reduceMotion = motion ?? reduceMotion;
    reduceTransparency = opaque ?? reduceTransparency;
    dynamicColor = dynamicSeed ?? (color == null && dynamicColor);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        'color': seed,
        'style': style.name,
        'high': contrast,
        'motion': reduceMotion,
        'opaque': reduceTransparency,
        'dynamic': dynamicColor,
      }),
    );
  }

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
    WidgetsBinding.instance.removeObserver(this);
    WidgetsBinding.instance.addObserver(this);
    final revision = _revision;
    refreshPlatform();
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null && !_disposed && revision == _revision) {
        final m = jsonDecode(raw) as Map;
        if (m['color'] is int) seed = m['color'];
        style =
            SurfaceStyle.values
                .where((v) => v.name == m['style'])
                .firstOrNull ??
            SurfaceStyle.platform;
        contrast = m['high'] == true;
        reduceMotion = m['motion'] == true;
        reduceTransparency = m['opaque'] == true;
        dynamicColor = m['dynamic'] == true;
        notifyListeners();
      }
    } catch (_) {}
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

  Future<void> reset() async {
    await update(
      color: UiTokens.accents.first,
      surface: SurfaceStyle.platform,
      high: false,
      motion: false,
      opaque: false,
    );
    await setThemeCode('system');
  }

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
    WidgetsBinding.instance.removeObserver(this);
    _disposed = true;
    super.dispose();
  }
}

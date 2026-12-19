import 'package:adaptive_ui/adaptive_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agent_chat_flutter/state/theme_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    test('accent accessibility $platform', () {
      for (final brightness in Brightness.values) {
        for (final seed in UiTokens.accents) {
          final theme = const UiTokens().theme(
            brightness,
            platform: platform,
            seed: seed,
          );
          final c = theme.colorScheme;
          for (final pair in [
            (c.primary, c.onPrimary),
            (c.surface, c.onSurface),
            (c.primaryContainer, c.onPrimaryContainer),
          ]) {
            final l = [pair.$1.computeLuminance(), pair.$2.computeLuminance()]
              ..sort();
            expect((l.last + .05) / (l.first + .05), greaterThanOrEqualTo(4.5));
          }
        }
      }
    });
  }
  test('existing dark mode, custom appearance and reset', () async {
    SharedPreferences.setMockInitialValues({'themeMode': 'dark'});
    final t = ThemeController();
    await t.load();
    expect(t.themeMode, ThemeMode.dark);
    await t.update(
      color: 0xff331abc,
      surface: SurfaceStyle.translucent,
      opaque: true,
      high: true,
      motion: true,
    );
    final other = ThemeController();
    await other.load();
    expect(other.seed, 0xff331abc);
    expect(
      other.theme(Brightness.dark).extension<UiTokens>()!.style,
      SurfaceStyle.solid,
    );
    expect(other.reduceMotion, isTrue);
    await other.reset();
    expect(other.themeMode, ThemeMode.system);
    expect(other.seed, UiTokens.accents.first);
    t.dispose();
    other.dispose();
  });
}

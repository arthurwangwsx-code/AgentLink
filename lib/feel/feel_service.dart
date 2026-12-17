import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'feel_patterns.dart';

export 'feel_patterns.dart';

@immutable
class FeelPrefs {
  final bool haptics;
  final bool streamHaptics;
  final bool sounds;
  final bool launchSound;

  const FeelPrefs({
    this.haptics = true,
    this.streamHaptics = false,
    this.sounds = false,
    this.launchSound = false,
  });

  FeelPrefs copyWith({
    bool? haptics,
    bool? streamHaptics,
    bool? sounds,
    bool? launchSound,
  }) => FeelPrefs(
    haptics: haptics ?? this.haptics,
    streamHaptics: streamHaptics ?? this.streamHaptics,
    sounds: sounds ?? this.sounds,
    launchSound: launchSound ?? this.launchSound,
  );
}

/// Unified haptics and micro UI sound controller backed by `agent_chat/feel`
/// native platform channels with safe Flutter fallback when unavailable.
class FeelService extends ChangeNotifier {
  static const MethodChannel _channel = MethodChannel('agent_chat/feel');
  static const _kHaptics = 'feel.haptics';
  static const _kStreamHaptics = 'feel.streamHaptics';
  static const _kSounds = 'feel.sounds';
  static const _kLaunchSound = 'feel.launchSound';

  static const Duration streamGap = Duration(milliseconds: 90);
  static const Duration breakGap = Duration(milliseconds: 45);

  FeelPrefs prefs = const FeelPrefs();
  bool nativeHaptics = false;
  bool nativeSounds = false;
  bool fineMotor = true;
  bool appInBackground = false;

  DateTime? _lastStreamBeatAt;
  final StreamTexture _texture = StreamTexture();

  Future<void> load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      prefs = FeelPrefs(
        haptics: sp.getBool(_kHaptics) ?? true,
        streamHaptics: sp.getBool(_kStreamHaptics) ?? false,
        sounds: sp.getBool(_kSounds) ?? false,
        launchSound: sp.getBool(_kLaunchSound) ?? false,
      );
      notifyListeners();
    } catch (_) {}

    try {
      final probe = await _channel.invokeMapMethod<String, Object?>('probe');
      if (probe != null) {
        nativeHaptics = probe['haptics'] == true;
        nativeSounds = probe['sounds'] == true;
        fineMotor = probe['fineMotor'] != false;
        notifyListeners();
      }
    } catch (_) {
      // Safe fallback in unit tests or unsupported desktop platforms.
    }

    if (prefs.sounds && prefs.launchSound) {
      unawaited(playCue(SoundCue.launch));
    }
  }

  Future<void> updatePrefs(FeelPrefs next) async {
    prefs = next;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setBool(_kHaptics, next.haptics);
      await sp.setBool(_kStreamHaptics, next.streamHaptics);
      await sp.setBool(_kSounds, next.sounds);
      await sp.setBool(_kLaunchSound, next.launchSound);
    } catch (_) {}
  }

  Future<void> haptic(HapticKind kind) async {
    if (appInBackground || !prefs.haptics) return;
    if (kind.isTexture && (!prefs.streamHaptics || !fineMotor)) return;

    if (nativeHaptics) {
      try {
        await _channel.invokeMethod<void>('haptic', {
          'kind': kind.name,
          'beats': [for (final b in kind.beats) b.wire],
        });
        return;
      } catch (_) {}
    }

    // Graceful built-in Flutter fallback.
    try {
      switch (kind) {
        case HapticKind.tick:
        case HapticKind.streamWords:
        case HapticKind.streamCode:
          await HapticFeedback.selectionClick();
        case HapticKind.tap:
        case HapticKind.on:
        case HapticKind.off:
        case HapticKind.streamBreak:
        case HapticKind.toolStart:
        case HapticKind.settle:
        case HapticKind.micOn:
        case HapticKind.micOff:
          await HapticFeedback.lightImpact();
        case HapticKind.send:
        case HapticKind.toolDone:
        case HapticKind.threshold:
        case HapticKind.stopped:
        case HapticKind.question:
          await HapticFeedback.mediumImpact();
        case HapticKind.press:
        case HapticKind.success:
        case HapticKind.approval:
        case HapticKind.error:
        case HapticKind.toolFail:
          await HapticFeedback.heavyImpact();
      }
    } catch (_) {}
  }

  Future<void> playCue(SoundCue cue) async {
    if (appInBackground || !prefs.sounds) return;
    if (cue == SoundCue.launch && !prefs.launchSound) return;
    if (!nativeSounds) return;
    try {
      await _channel.invokeMethod<void>('sound', {'cue': cue.file});
    } catch (_) {}
  }

  void moment(HapticKind h, [SoundCue? cue]) {
    unawaited(haptic(h));
    if (cue != null) unawaited(playCue(cue));
  }

  void toggle(bool value) {
    moment(
      value ? HapticKind.on : HapticKind.off,
      value ? SoundCue.switchOn : SoundCue.switchOff,
    );
  }

  void resetStreamTexture() {
    _texture.reset();
    _lastStreamBeatAt = null;
  }

  void onStreamingText(String fullText, {DateTime? now}) {
    if (appInBackground || !prefs.haptics || !prefs.streamHaptics || !fineMotor) {
      return;
    }
    final beat = _texture.next(fullText);
    if (beat == null) return;
    final t = now ?? DateTime.now();
    final minGap = beat == StreamBeat.paragraph ? breakGap : streamGap;
    if (_lastStreamBeatAt != null &&
        t.difference(_lastStreamBeatAt!) < minGap) {
      return;
    }
    _lastStreamBeatAt = t;
    unawaited(
      haptic(switch (beat) {
        StreamBeat.words => HapticKind.streamWords,
        StreamBeat.paragraph => HapticKind.streamBreak,
        StreamBeat.code => HapticKind.streamCode,
      }),
    );
  }
}

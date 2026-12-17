import 'dart:math' show max;

import 'package:flutter/foundation.dart';

/// A single timed beat inside a semantic haptic pattern.
@immutable
class HapticBeat {
  final int atMs;
  final double intensity; // 0..1
  final double sharpness; // 0..1

  const HapticBeat(this.atMs, this.intensity, this.sharpness);

  List<num> get wire => [atMs, intensity, sharpness];
}

/// Semantic haptic grammar so distinct interactions carry distinct rhythms.
enum HapticKind {
  tick([HapticBeat(0, 0.40, 0.80)]),
  tap([HapticBeat(0, 0.55, 0.60)]),
  press([HapticBeat(0, 0.75, 0.45)]),
  on([HapticBeat(0, 0.62, 0.85)]),
  off([HapticBeat(0, 0.45, 0.25)]),
  send([HapticBeat(0, 0.35, 0.55), HapticBeat(45, 0.62, 0.75)]),
  streamWords([HapticBeat(0, 0.24, 0.35)]),
  streamBreak([HapticBeat(0, 0.42, 0.50)]),
  streamCode([HapticBeat(0, 0.22, 0.90)]),
  toolStart([HapticBeat(0, 0.45, 0.85)]),
  toolDone([HapticBeat(0, 0.30, 0.70), HapticBeat(55, 0.42, 0.80)]),
  toolFail([HapticBeat(0, 0.55, 0.25)]),
  settle([HapticBeat(0, 0.35, 0.30)]),
  success([HapticBeat(0, 0.45, 0.40), HapticBeat(110, 0.85, 0.55)]),
  approval([HapticBeat(0, 0.70, 0.60), HapticBeat(150, 0.70, 0.60)]),
  question([HapticBeat(0, 0.52, 0.35), HapticBeat(150, 0.64, 0.80)]),
  error([
    HapticBeat(0, 0.95, 0.35),
    HapticBeat(85, 0.72, 0.30),
    HapticBeat(170, 0.50, 0.25),
  ]),
  stopped([HapticBeat(0, 0.50, 0.15)]),
  micOn([HapticBeat(0, 0.40, 0.70), HapticBeat(65, 0.55, 0.90)]),
  micOff([HapticBeat(0, 0.55, 0.90), HapticBeat(65, 0.40, 0.70)]),
  threshold([HapticBeat(0, 0.60, 0.70)]);

  final List<HapticBeat> beats;
  const HapticKind(this.beats);

  bool get isTexture => switch (this) {
    streamWords ||
    streamBreak ||
    streamCode ||
    toolStart ||
    toolDone ||
    toolFail => true,
    _ => false,
  };
}

/// Short synthesized micro-sound assets under `assets/sounds/<file>.wav`.
enum SoundCue {
  send('send'),
  done('done'),
  approval('approval'),
  question('question'),
  error('error'),
  switchOn('switch_on'),
  switchOff('switch_off'),
  micOn('mic_on'),
  micOff('mic_off'),
  stopped('stopped'),
  launch('launch');

  final String file;
  const SoundCue(this.file);
}

enum StreamBeat { words, paragraph, code }

final _paragraphBreakRe = RegExp(
  r'\n[ \t]*\n|\n(?:#{1,6} |[-*+] |\d+[.)] |> )',
);

/// Incremental O(delta) classifier for streaming assistant replies so haptic
/// texture distinguishes plain prose, paragraph/list/heading breaks, and code.
class StreamTexture {
  int _lastLen = -1;
  String _tail = '';
  int _fences = 0;
  int _tickRun = 0;

  StreamBeat? next(String fullText) {
    final last = _lastLen;
    final grown =
        last >= 0 &&
        fullText.length >= last &&
        fullText.startsWith(_tail, last - _tail.length);
    if (!grown) {
      _fences = 0;
      _tickRun = 0;
      _countFences(fullText, 0);
      _remember(fullText);
      return null;
    }
    if (fullText.length == last) return null;
    final addedFences = _countFences(fullText, last);
    _remember(fullText);
    if (addedFences > 0) return StreamBeat.paragraph;
    if (_fences.isOdd) return StreamBeat.code;
    if (_paragraphBreakRe
        .allMatches(fullText, max(0, last - 8))
        .any((m) => m.end > last)) {
      return StreamBeat.paragraph;
    }
    return StreamBeat.words;
  }

  int _countFences(String text, int from) {
    var added = 0;
    for (var i = from; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x60) {
        if (++_tickRun == 3) added++;
      } else {
        _tickRun = 0;
      }
    }
    _fences += added;
    return added;
  }

  void _remember(String text) {
    _lastLen = text.length;
    _tail = text.substring(max(0, text.length - 8));
  }

  void reset() {
    _lastLen = -1;
    _tail = '';
    _fences = 0;
    _tickRun = 0;
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Zero-bloat voice dictation (STT) & read-aloud (TTS) bridge delegating to
/// platform speech APIs with safe fallback when unavailable.
class VoiceController extends ChangeNotifier {
  static const MethodChannel _channel = MethodChannel('agent_chat/speech');

  bool listening = false;
  bool speaking = false;

  /// Strips fenced code blocks, Markdown tables, and raw URLs before TTS
  /// read-aloud so spoken output sounds natural.
  static String cleanTextForSpeech(String markdown) {
    var out = markdown.replaceAll(RegExp(r'```[\s\S]*?```', multiLine: true), ' ');
    out = out.replaceAll(RegExp(r'https?://\S+'), ' ');
    out = out.replaceAll(RegExp(r'[`*_#>\[\]]'), '');
    out = out.replaceAll(RegExp(r'\s+'), ' ').trim();
    return out;
  }

  Future<String?> dictateOnce({String locale = 'zh-CN'}) async {
    if (listening) return null;
    listening = true;
    notifyListeners();
    try {
      final result = await _channel.invokeMethod<String>('dictateOnce', {
        'locale': locale,
      });
      return result?.trim();
    } catch (_) {
      return null;
    } finally {
      listening = false;
      notifyListeners();
    }
  }

  Future<void> speak(String markdown, {String locale = 'zh-CN'}) async {
    final clean = cleanTextForSpeech(markdown);
    if (clean.isEmpty) return;
    speaking = true;
    notifyListeners();
    try {
      await _channel.invokeMethod<void>('speak', {
        'text': clean,
        'locale': locale,
      });
    } catch (_) {
      speaking = false;
      notifyListeners();
    }
  }

  Future<void> stopSpeaking() async {
    speaking = false;
    notifyListeners();
    try {
      await _channel.invokeMethod<void>('stopSpeaking');
    } catch (_) {}
  }
}

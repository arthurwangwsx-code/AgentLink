import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

Future<List<int>> _encode(Map<String, dynamic> snapshot) =>
    Isolate.run(() => utf8.encode(jsonEncode(snapshot)));

Future<dynamic> _decode(String raw) => Isolate.run(() => jsonDecode(raw));

class ArchiveStore {
  static const maximumBytes = 64 * 1024 * 1024;
  static const currentVersion = 5;

  final File file;
  Future<void> _queued = Future.value();
  bool _blocked = false;

  ArchiveStore(this.file);

  /// Completes after all snapshots submitted before this call have settled.
  Future<void> get flushed => _queued;

  bool get readOnly => _blocked;

  Future<Map<String, dynamic>?> read() async {
    if (!await file.exists()) return null;
    try {
      if (await file.length() > maximumBytes) {
        throw const FormatException('Archive exceeds limit');
      }
      final raw = await file.readAsString();
      final value = await _decode(raw);
      if (value is! Map<String, dynamic>) {
        throw const FormatException('Unsupported local archive');
      }
      final version = value['version'];
      if (version is! int ||
          version < 1 ||
          version > currentVersion ||
          value['chats'] is! Map<String, dynamic>) {
        throw const FormatException('Unsupported local archive');
      }
      if (version < 5) {
        final backup = File('${file.path}.before-v5');
        if (!await backup.exists()) {
          await backup.writeAsString(raw, flush: true);
        }
        if (await backup.readAsString() != raw) {
          throw const FormatException('Migration backup mismatch');
        }
      }
      return value;
    } catch (_) {
      _blocked = true;
      rethrow;
    }
  }

  void preserveExisting() => _blocked = true;

  Future<void> write(Map<String, dynamic> snapshot) {
    if (_blocked) return Future.error(StateError('Original archive retained'));
    final next = _queued.then((_) async {
      if (_blocked) throw StateError('Original archive retained');
      final bytes = await _encode(snapshot);
      if (bytes.length > maximumBytes) {
        throw StateError('Archive exceeds limit');
      }
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.tmp');
      try {
        await temporary.writeAsBytes(bytes, flush: true);
        await temporary.rename(file.path);
      } finally {
        if (await temporary.exists()) await temporary.delete();
      }
    });
    _queued = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }
}

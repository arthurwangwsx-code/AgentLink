import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../storage/secure_credentials_store.dart';
import '../domain/host_profile.dart';
import 'model_provider.dart';

class HubStore extends ChangeNotifier {
  final SecureCredentialsStore credentials;
  final Directory? directory;
  HubStore(this.credentials, {this.directory});
  Database? _db;
  Future<void>? _opening;
  final _cipher = AesGcm.with256bits();
  late SecretKey _key;
  final _records = <String, Json>{};
  final live = <String, RunControl>{};
  bool unavailable = false;
  bool _closed = false;
  static String uid() =>
      DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  Future<void> ready() => _opening ??= _open();
  Future<void> _open() async {
    try {
      final dir = directory ?? await getApplicationSupportDirectory();
      await dir.create(recursive: true);
      const id = 'hub.encryption.v1';
      String? secret = (await credentials.read(id, strict: true))?.password;
      final path = '${dir.path}/agent-hub.sqlite';
      if (secret == null) {
        if (await File(path).exists()) throw StateError('Locked');
        secret = base64Encode(
          await (await _cipher.newSecretKey()).extractBytes(),
        );
        if (!await credentials.save(id, AuthCredential.password(secret)) ||
            (await credentials.read(id, strict: true))?.password != secret) {
          throw StateError('Key unavailable');
        }
      }
      _key = SecretKey(base64Decode(secret));
      if (_closed) return;
      final db = _db = sqlite3.open(path);
      db.execute(
        'CREATE TABLE IF NOT EXISTS records(id TEXT PRIMARY KEY,payload BLOB NOT NULL)',
      );
      for (final row in db.select('SELECT * FROM records ORDER BY rowid')) {
        final id = row['id'] as String;
        final data = await _cipher.decrypt(
          SecretBox.fromConcatenation(
            row['payload'],
            nonceLength: 12,
            macLength: 16,
          ),
          secretKey: _key,
          aad: utf8.encode(id),
        );
        final item = jsonDecode(utf8.decode(data)) as Json;
        if (item['kind'] == 'run' &&
            ['running', 'paused', 'waiting'].contains(item['state'])) {
          item['state'] = 'interrupted';
        }
        _records[id] = item;
      }
    } catch (_) {
      unavailable = true;
      _db?.close();
      _db = null;
      _records.clear();
    }
    if (!_closed) notifyListeners();
  }

  Json? get(String id) => _records[id];
  List<Json> list(String kind) => _records.values
      .where((v) => v['kind'] == kind)
      .toList()
      .reversed
      .toList();
  Set<String> disabled(String agent) =>
      Set<String>.from(get('policy-$agent')?['disabled'] ?? []);
  Future<void> save(Json item) async {
    await ready();
    if (_db == null) {
      throw const ModelFailure('安全存储不可用 · Secure storage unavailable');
    }
    final id = item['id'] as String;
    final data = jsonEncode(item);
    if (data.length > 1000000) throw const ModelFailure('Record too large');
    final box = await _cipher.encrypt(
      utf8.encode(data),
      secretKey: _key,
      aad: utf8.encode(id),
    );
    _db!.execute('INSERT OR REPLACE INTO records VALUES(?,?)', [
      id,
      box.concatenation(),
    ]);
    _records.remove(id);
    _records[id] = jsonDecode(data);
    if (item['kind'] == 'run') {
      for (final old in list('run').skip(200)) {
        if (!live.containsKey(old['id'])) remove(old['id']);
      }
    }
    notifyListeners();
  }

  void remove(String id) {
    _db?.execute('DELETE FROM records WHERE id=?', [id]);
    _records.remove(id);
    if (!_closed) notifyListeners();
  }

  void changed() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _db?.close();
    _db = null;
    super.dispose();
  }
}

class RunControl {
  final HubStore store;
  final Json record;
  final Future<void> Function() cancel;
  bool paused = false;
  String steering = '';
  RunControl(this.store, this.cancel, String chat, String goal)
    : record = {
        'id': HubStore.uid(),
        'kind': 'run',
        'chat': chat,
        'goal': goal,
        'time': DateTime.now().toIso8601String(),
        'steps': <Json>[],
      };
  String get id => record['id'];
  List<Json> get steps => record['steps'];
  Future<void> mark(String state) async {
    record['state'] = state;
    if (!store.unavailable) await store.save(record);
  }

  Future<void> checkpoint(void Function() check) async {
    check();
    if (paused) {
      await mark('paused');
      while (paused) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        check();
      }
      await mark('running');
    }
  }
}

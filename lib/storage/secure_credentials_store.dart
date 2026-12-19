import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/host_profile.dart';

abstract interface class SecureKeyValueBackend {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class FlutterSecureStorageBackend implements SecureKeyValueBackend {
  final FlutterSecureStorage _storage;

  FlutterSecureStorageBackend([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(resetOnError: false),
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Optional on-device encrypted credential store backed by OS Keychain /
/// Keystore. Fails safely without crashing in headless/test environments.
class SecureCredentialsStore {
  static const _prefix = 'acf_ssh_cred_v1:';

  final SecureKeyValueBackend _backend;

  SecureCredentialsStore({SecureKeyValueBackend? backend})
    : _backend = backend ?? FlutterSecureStorageBackend();

  String _key(String hostKey) => '$_prefix$hostKey';

  Future<bool> save(String hostKey, AuthCredential credential) async {
    if (!credential.hasSecret) {
      await delete(hostKey);
      return true;
    }
    final payload = jsonEncode({
      'method': credential.method.wireName,
      if (credential.password != null) 'password': credential.password,
      if (credential.privateKeyPem != null) 'pem': credential.privateKeyPem,
      if (credential.passphrase != null && credential.passphrase!.isNotEmpty)
        'passphrase': credential.passphrase,
    });
    try {
      await _backend.write(_key(hostKey), payload);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<AuthCredential?> read(String hostKey, {bool strict = false}) async {
    try {
      final raw = await _backend.read(_key(hostKey));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final method = SshAuthMethod.parse(decoded['method'] as String?);
      if (method == SshAuthMethod.privateKey) {
        final pem = decoded['pem'] as String?;
        if (pem == null || pem.trim().isEmpty) return null;
        return AuthCredential.privateKey(
          pem,
          passphrase: decoded['passphrase'] as String?,
        );
      }
      final pw = decoded['password'] as String?;
      if (pw == null || pw.isEmpty) return null;
      return AuthCredential.password(pw);
    } catch (_) {
      if (strict) rethrow;
      return null;
    }
  }

  Future<void> delete(String hostKey) async {
    try {
      await _backend.delete(_key(hostKey));
    } catch (_) {}
  }
}

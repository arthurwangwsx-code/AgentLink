import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

/// Passphrase-encrypted cross-device backup codec (`.acfbak`) using
/// PBKDF2-HMAC-SHA256 (100,000 iterations) + AES-256-GCM + SHA-256 checksum.
class EncryptedBackupCodec {
  static const int formatVersion = 1;
  static const int _iterations = 100000;

  static Future<String> encrypt({
    required Map<String, dynamic> payload,
    required String passphrase,
  }) async {
    if (passphrase.isEmpty) {
      throw ArgumentError('Passphrase cannot be empty');
    }
    final plainBytes = utf8.encode(jsonEncode(payload));
    final checksum = crypto.sha256.convert(plainBytes).toString();
    final rng = Random.secure();
    final salt = Uint8List.fromList(
      List<int>.generate(16, (_) => rng.nextInt(256)),
    );
    final nonce = Uint8List.fromList(
      List<int>.generate(12, (_) => rng.nextInt(256)),
    );

    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: _iterations,
      bits: 256,
    );
    final key = await pbkdf2.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
    final cipher = AesGcm.with256bits();
    final box = await cipher.encrypt(plainBytes, secretKey: key, nonce: nonce);

    return jsonEncode({
      'magic': 'ACFBAK',
      'version': formatVersion,
      'kdf': 'pbkdf2-sha256',
      'iterations': _iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'cipher': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
      'sha256': checksum,
    });
  }

  static Future<Map<String, dynamic>> decrypt({
    required String rawArchive,
    required String passphrase,
  }) async {
    final envelope = jsonDecode(rawArchive);
    if (envelope is! Map<String, dynamic> ||
        envelope['magic'] != 'ACFBAK' ||
        envelope['version'] != formatVersion ||
        envelope['kdf'] != 'pbkdf2-sha256' ||
        envelope['iterations'] != _iterations) {
      throw const FormatException('Unsupported backup file format');
    }
    List<int> field(String name, {int? length}) {
      final raw = envelope[name];
      if (raw is! String) throw const FormatException('Invalid backup field');
      final bytes = base64Decode(raw);
      if (length != null && bytes.length != length) {
        throw const FormatException('Invalid backup field length');
      }
      return bytes;
    }

    final salt = field('salt', length: 16);
    final nonce = field('nonce', length: 12);
    final cipherText = field('cipher');
    final macBytes = field('mac', length: 16);
    final expectedSha = envelope['sha256'];
    if (expectedSha is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(expectedSha)) {
      throw const FormatException('Invalid backup checksum');
    }

    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: _iterations,
      bits: 256,
    );
    final key = await pbkdf2.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
    final cipher = AesGcm.with256bits();
    final plainBytes = await cipher.decrypt(
      SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
      secretKey: key,
    );
    final actualSha = crypto.sha256.convert(plainBytes).toString();
    if (actualSha != expectedSha) {
      throw const FormatException('Backup integrity checksum mismatch');
    }
    final decoded = jsonDecode(utf8.decode(plainBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid backup payload');
    }
    return decoded;
  }
}

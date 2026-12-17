import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

class GeneratedSshKeyPair {
  final String privateKeyOpenSshPem;
  final String publicKeyAuthorizedLine;
  final String comment;

  const GeneratedSshKeyPair({
    required this.privateKeyOpenSshPem,
    required this.publicKeyAuthorizedLine,
    required this.comment,
  });

  String get installOneLiner =>
      'mkdir -p ~/.ssh && chmod 700 ~/.ssh && echo \'$publicKeyAuthorizedLine\' >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys';
}

/// Pure-Dart Ed25519 SSH keypair generator producing standard OpenSSH private
/// key PEM (compatible with `dartssh2` `SSHKeyPair.fromPem`) and authorized_keys
/// public key line.
class SshKeyGenerator {
  static Future<GeneratedSshKeyPair> generateEd25519({
    String comment = 'agent-chat@mobile',
  }) async {
    final algorithm = Ed25519();
    final keyPair = await algorithm.newKeyPair();
    final seed = Uint8List.fromList(await keyPair.extractPrivateKeyBytes());
    final pub = await keyPair.extractPublicKey();
    final pubBytes = Uint8List.fromList(pub.bytes);

    final pubBlob = _encodePublicBlob(pubBytes);
    final pubLine = 'ssh-ed25519 ${base64Encode(pubBlob)} $comment';
    final pem = _encodeOpenSshPrivatePem(
      pubBytes: pubBytes,
      seed: seed,
      pubBlob: pubBlob,
      comment: comment,
    );

    return GeneratedSshKeyPair(
      privateKeyOpenSshPem: pem,
      publicKeyAuthorizedLine: pubLine,
      comment: comment,
    );
  }

  static Uint8List _encodePublicBlob(Uint8List pubBytes) {
    final b = BytesBuilder(copy: false);
    _writeString(b, 'ssh-ed25519');
    _writeBytes(b, pubBytes);
    return b.takeBytes();
  }

  static String _encodeOpenSshPrivatePem({
    required Uint8List pubBytes,
    required Uint8List seed,
    required Uint8List pubBlob,
    required String comment,
  }) {
    final check = Random.secure().nextInt(0x7FFFFFFF);
    final privBlock = BytesBuilder(copy: false);
    _writeUint32(privBlock, check);
    _writeUint32(privBlock, check);
    _writeString(privBlock, 'ssh-ed25519');
    _writeBytes(privBlock, pubBytes);
    // OpenSSH stores 64-byte ed25519 private key as (32-byte seed || 32-byte pub).
    final combined = Uint8List(64)
      ..setRange(0, 32, seed)
      ..setRange(32, 64, pubBytes);
    _writeBytes(privBlock, combined);
    _writeString(privBlock, comment);

    // Pad to 8-byte block boundary with 1, 2, 3, ...
    var pad = 1;
    while (privBlock.length % 8 != 0) {
      privBlock.addByte(pad++);
    }
    final privBytes = privBlock.takeBytes();

    final out = BytesBuilder(copy: false);
    out.add(utf8.encode('openssh-key-v1\x00'));
    _writeString(out, 'none'); // ciphername
    _writeString(out, 'none'); // kdfname
    _writeBytes(out, Uint8List(0)); // kdfoptions
    _writeUint32(out, 1); // number of keys
    _writeBytes(out, pubBlob);
    _writeBytes(out, privBytes);

    final b64 = base64Encode(out.takeBytes());
    final lines = <String>['-----BEGIN OPENSSH PRIVATE KEY-----'];
    for (var i = 0; i < b64.length; i += 70) {
      final end = (i + 70 > b64.length) ? b64.length : i + 70;
      lines.add(b64.substring(i, end));
    }
    lines.add('-----END OPENSSH PRIVATE KEY-----');
    return lines.join('\n');
  }

  static void _writeUint32(BytesBuilder b, int value) {
    final data = ByteData(4)..setUint32(0, value, Endian.big);
    b.add(data.buffer.asUint8List());
  }

  static void _writeBytes(BytesBuilder b, Uint8List bytes) {
    _writeUint32(b, bytes.length);
    b.add(bytes);
  }

  static void _writeString(BytesBuilder b, String s) =>
      _writeBytes(b, Uint8List.fromList(utf8.encode(s)));
}

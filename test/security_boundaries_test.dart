import 'dart:convert';

import 'package:agent_chat_flutter/domain/host_profile.dart';
import 'package:agent_chat_flutter/storage/encrypted_backup.dart';
import 'package:agent_chat_flutter/storage/redactor.dart';
import 'package:agent_chat_flutter/storage/secure_credentials_store.dart';
import 'package:agent_chat_flutter/transport/http_ws/gateway_transport.dart';
import 'package:agent_chat_flutter/transport/ssh/fingerprint.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _LockedStore implements SecureKeyValueBackend {
  @override
  Future<String?> read(String _) async => throw StateError('device locked');
  @override
  Future<void> write(String _, String value) async =>
      throw StateError('device locked');
  @override
  Future<void> delete(String _) async => throw StateError('device locked');
}

ModelChannelProfile channel(
  String url, [
  GatewayProtocol protocol = GatewayProtocol.anthropicMessages,
]) => ModelChannelProfile(
  id: 'test',
  name: 'Test',
  protocol: protocol,
  baseUrl: url,
);

void main() {
  test('locked keychain never reports that a credential was saved', () async {
    final store = SecureCredentialsStore(backend: _LockedStore());
    const key = 'host.example.test:22/test';
    expect(
      await store.save(key, const AuthCredential.password('fixture')),
      isFalse,
    );
    expect(await store.read(key), isNull);
    await expectLater(store.delete(key), completes);
  });

  test('fingerprint verification requires an exact, nonempty SHA256 pin', () {
    final pin = 'SHA256:${List.filled(43, 'A').join()}';
    final other = 'SHA256:${List.filled(43, 'B').join()}';
    expect(fingerprintMatches(pin, pin), isTrue);
    expect(fingerprintMatches('', pin), isFalse);
    expect(fingerprintMatches(pin, other), isFalse);
    expect(fingerprintMatches(pin, pin.toLowerCase()), isFalse);
  });

  test('quoted JSON secrets and multiline-safe quoted values are scrubbed', () {
    final input = '{"password":"fixture two words","name":"test"}';
    expect(jsonDecode(SecretRedactor.redact(input)), {
      'password': '[REDACTED]',
      'name': 'test',
    });
    expect(
      SecretRedactor.redact("password='fixture two words'"),
      isNot(contains('fixture')),
    );
  });

  test(
    'backup rejects untrusted iteration, checksum and salt metadata',
    () async {
      final raw = await EncryptedBackupCodec.encrypt(
        payload: const {'demo': true},
        passphrase: 'long-synthetic-passphrase',
      );
      final envelope = jsonDecode(raw) as Map<String, dynamic>;
      expect(
        await EncryptedBackupCodec.decrypt(
          rawArchive: raw,
          passphrase: 'long-synthetic-passphrase',
        ),
        {'demo': true},
      );
      for (final changed in [
        {'iterations': 2147483647},
        {'sha256': 'bad'},
        {'salt': 'AAAA'},
        {'kdf': 'unknown'},
      ]) {
        await expectLater(
          EncryptedBackupCodec.decrypt(
            rawArchive: jsonEncode({...envelope, ...changed}),
            passphrase: 'long-synthetic-passphrase',
          ),
          throwsFormatException,
        );
      }
    },
  );

  test('model channels reject credential-bearing and non-HTTPS URLs before sending', () async {
    var requests = 0;
    final client = DirectGatewayClient(
      client: MockClient((_) async {
        requests++;
        return http.Response('', 500);
      }),
    );
    addTearDown(client.dispose);
    for (final url in [
      'http://example.test/v1',
      'https://name:value@example.test/v1',
      'https://example.test/v1?key=fixture',
      'https://example.test/v1#f',
      'not-a-url',
    ]) {
      final c = channel(url);
      await expectLater(
        client.fetchModels(channel: c, apiKey: 'test'),
        throwsFormatException,
      );
      await expectLater(
        client.streamChat(
          channel: c,
          apiKey: 'test',
          modelId: 'demo',
          messages: const [],
          onTextDelta: (_) {},
        ),
        throwsFormatException,
      );
    }
    expect(requests, 0);
  });

  test(
    'model discovery and streaming never forward credentials across redirects',
    () async {
      final methods = <String>[];
      final client = DirectGatewayClient(
        client: MockClient((request) async {
          methods.add(request.method);
          expect(request.followRedirects, isFalse);
          expect(request.url.host, 'example.test');
          expect(request.headers['x-api-key'], 'fixture');
          return http.Response(
            '',
            302,
            headers: {'location': 'https://other.example.test/'},
          );
        }),
      );
      addTearDown(client.dispose);
      final c = channel('https://example.test/v1/');
      await expectLater(
        client.fetchModels(channel: c, apiKey: 'fixture'),
        throwsA(isA<HttpException>()),
      );
      await expectLater(
        client.streamChat(
          channel: c,
          apiKey: 'fixture',
          modelId: 'demo',
          messages: const [],
          onTextDelta: (_) {},
        ),
        throwsA(isA<HttpException>()),
      );
      expect(methods, ['GET', 'POST']);
    },
  );

  test('authorized HTTPS model discovery and streams preserve text / reasoning boundaries', () async {
    final client = DirectGatewayClient(
      client: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer demo');
        if (request.method == 'GET') {
          expect(request.url.path, '/v1/models');
          return http.Response('{"data":[{"id":"example"}, {}, "skip"]}', 200);
        }
        expect(request.url.path, '/v1/chat/completions');
        expect(jsonDecode(request.body)['stream'], isTrue);
        return http.Response(
          [
            'data: {"choices":[{"delta":{"reasoning_content":"first"}}]}',
            'data: {"choices":[{"delta":{"content":"answer"}}]}',
            'data: [DONE]',
          ].join('\n'),
          200,
        );
      }),
    );
    addTearDown(client.dispose);
    final c = channel('https://example.test/v1/', GatewayProtocol.openAiChat);
    expect(await client.fetchModels(channel: c, apiKey: 'demo'), ['example']);
    final text = <String>[];
    final thought = <String>[];
    await client.streamChat(
      channel: c,
      apiKey: 'demo',
      modelId: 'example',
      messages: const [],
      onTextDelta: text.add,
      onThinkingDelta: thought.add,
    );
    expect(text, ['answer']);
    expect(thought, ['first']);
  });
}

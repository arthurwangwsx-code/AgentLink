import 'package:agent_chat_flutter/domain/content_reference.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('file URLs decode once and preserve source locations', () {
    final ref = ContentReference.parse(
      'file:///tmp/a%20b%2520.dart#L3-L7',
    ) as FileReference;
    expect(ref.path, '/tmp/a b%20.dart');
    expect([ref.line, ref.lastLine], [3, 7]);
  });

  test('reject ambiguous or unsafe destinations', () {
    for (final raw in [
      'file://remote/tmp/a',
      'file:///a%00b',
      'file:///a%5Cb',
      'https://@example.org',
      'javascript:alert(1)',
      'a.dart#L8-L2',
    ]) {
      expect(
        ContentReference.parse(raw),
        isA<UnsupportedReference>(),
        reason: raw,
      );
    }
  });

  test('relative references require original directory', () {
    final ref = ContentReference.parse('lib/main.dart:9:4') as FileReference;
    expect(ref.resolveAgainst(null), isNull);
    expect(ref.resolveAgainst('/project'), '/project/lib/main.dart');
    expect([ref.line, ref.column], [9, 4]);
  });
}

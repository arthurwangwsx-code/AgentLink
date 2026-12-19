import 'package:agent_chat_flutter/domain/acp_usage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ACP turn totals include thought and exclude cache writes', () {
    final usage = acpTurnUsage({
      'inputTokens': 14378,
      'outputTokens': 182,
      'thoughtTokens': 178,
      'cachedReadTokens': 5,
      'cachedWriteTokens': 4,
    })!;
    expect(usage.totalTokens, 14560);
    expect(usage.cachedTokens, 5);
    expect(acpTurnUsage(null), null);
    expect(acpTurnUsage({'inputTokens': -2, 'outputTokens': 0}), null);
  });
}

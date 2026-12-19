import 'stream_events.dart';

/// Thought tokens are already part of output. Cache writes are not cache hits.
TokenUsageSnapshot? acpTurnUsage(Object? raw) {
  if (raw is! Map) return null;
  final input = raw['inputTokens'];
  final output = raw['outputTokens'];
  if (input is! int || output is! int || input < 0 || output < 0) return null;
  final cached = raw['cachedReadTokens'];
  return TokenUsageSnapshot(
    inputTokens: input,
    outputTokens: output,
    cacheReported: cached is int && cached >= 0,
    cacheWrite: raw['cachedWriteTokens'] is int && raw['cachedWriteTokens'] >= 0
        ? raw['cachedWriteTokens']
        : null,
    cachedTokens: cached is int && cached >= 0 ? cached : 0,
  );
}

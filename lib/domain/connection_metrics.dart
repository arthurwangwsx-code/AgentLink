class LatencySnapshot {
  final int rttMs;
  final bool reusedConnection;
  final DateTime measuredAt;

  const LatencySnapshot({
    required this.rttMs,
    required this.reusedConnection,
    required this.measuredAt,
  });
}

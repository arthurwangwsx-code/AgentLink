class QuotaWindow {
  const QuotaWindow({
    required this.bucket,
    required this.slot,
    this.usedFraction,
    this.minutes,
    this.resetsAt,
    this.reached = false,
  });

  final String bucket;
  final String slot;
  final double? usedFraction;
  final int? minutes;
  final DateTime? resetsAt;
  final bool reached;

  bool isLow(DateTime now) =>
      (resetsAt == null || resetsAt!.isAfter(now)) &&
      (reached || (usedFraction ?? 0) >= .9);
}

class AgentQuotaSnapshot {
  AgentQuotaSnapshot(Iterable<QuotaWindow> windows, {this.plan})
    : windows = List.unmodifiable(windows),
      observedAt = DateTime.now();

  final List<QuotaWindow> windows;
  final DateTime observedAt;
  final String? plan;

  static String? _label(Object? value) =>
      value is String && RegExp(r'^[a-zA-Z0-9_. -]{1,48}$').hasMatch(value)
      ? value
      : null;

  static double? _fraction(Object? value, num scale) =>
      value is num && value.isFinite && value >= 0
      ? (value / scale).clamp(0.0, 1.0)
      : null;

  static DateTime? _reset(Object? value) =>
      value is num && value.isFinite && value > 0 && value < 10000000000
      ? DateTime.fromMillisecondsSinceEpoch((value * 1000).round(), isUtc: true)
      : null;

  factory AgentQuotaSnapshot.antigravity(Map response) {
    final windows = <QuotaWindow>[];
    final groups = response['command']?['data']?['groups'];
    if (groups is List) {
      for (final g in groups.whereType<Map>().take(32)) {
        final buckets = g['buckets'];
        if (buckets is! List) continue;
        for (final b in buckets.whereType<Map>().take(32)) {
          final remaining = b['remaining_fraction'];
          if (remaining is! num ||
              !remaining.isFinite ||
              remaining < 0 ||
              remaining > 1) {
            continue;
          }
          final reset = b['reset_time'];
          windows.add(
            QuotaWindow(
              bucket: _label(b['name']) ?? _label(g['name']) ?? 'Antigravity',
              slot: _label(b['id']) ?? windows.length.toString(),
              usedFraction: 1 - remaining.toDouble(),
              resetsAt: reset is String
                  ? DateTime.tryParse(reset)
                  : _reset(reset),
              reached: remaining == 0,
            ),
          );
        }
      }
    }
    return AgentQuotaSnapshot(windows);
  }

  factory AgentQuotaSnapshot.codex(Map response, {Object? plan}) {
    final buckets = <String, Map>{};
    final legacy = response['rateLimits'];
    if (legacy is Map) buckets[_label(legacy['limitId']) ?? 'codex'] = legacy;
    final all = response['rateLimitsByLimitId'];
    if (all is Map) {
      for (final entry in all.entries.take(32)) {
        final key = _label(entry.key);
        if (key != null && entry.value is Map) {
          buckets[key] = entry.value as Map;
        }
      }
    }
    final windows = <QuotaWindow>[];
    for (final entry in buckets.entries) {
      for (final slot in ['primary', 'secondary']) {
        final data = entry.value[slot];
        if (data is! Map) continue;
        final used = _fraction(data['usedPercent'], 100);
        if (used == null) continue;
        final duration = data['windowDurationMins'];
        windows.add(
          QuotaWindow(
            bucket: entry.key,
            slot: slot,
            usedFraction: used,
            minutes: duration is int && duration > 0 ? duration : null,
            resetsAt: _reset(data['resetsAt']),
          ),
        );
      }
    }
    return AgentQuotaSnapshot(
      windows,
      plan: _label(plan ?? (legacy is Map ? legacy['planType'] : null)),
    );
  }

  factory AgentQuotaSnapshot.claude(Map info) {
    final used = _fraction(info['utilization'], 1);
    final reached = info['status'] == 'rejected';
    final reset = _reset(info['resetsAt']);
    return AgentQuotaSnapshot([
      if (used != null || reached || reset != null)
        QuotaWindow(
          bucket: _label(info['rateLimitType']) ?? 'Claude',
          slot: 'primary',
          usedFraction: used,
          resetsAt: reset,
          reached: reached,
        ),
    ]);
  }

  AgentQuotaSnapshot merge(AgentQuotaSnapshot update) {
    final old = windows.where(
      (window) => !update.windows.any((next) => next.bucket == window.bucket),
    );
    return AgentQuotaSnapshot([
      ...old,
      ...update.windows,
    ], plan: update.plan ?? plan);
  }
}

import 'dart:async';

enum CatalogKind { models, quota, skills, plugins, apps, mcp }

class ReadPolicy {
  final Duration ttl, grace;
  const ReadPolicy(this.ttl, {this.grace = Duration.zero});
}

typedef ReadKey = ({String host, String scope, CatalogKind kind});

class _Job {
  final ReadKey key;
  final Future<Object?> Function() load;
  final done = Completer<Object?>();
  bool idle, invalid = false;
  _Job(this.key, this.load, this.idle);
}

/// Metadata only. Streams, authorization, approvals and mutations bypass this queue.
class CatalogReads {
  static final shared = CatalogReads();
  final Map<CatalogKind, ReadPolicy> policies;
  final int limit, perHost, capacity;
  final DateTime Function() now;
  CatalogReads({
    this.limit = 4,
    this.perHost = 2,
    this.capacity = 128,
    DateTime Function()? clock,
    Map<CatalogKind, ReadPolicy> overrides = const {},
  }) : assert(limit > 0 && perHost > 0 && capacity > 0),
       now = clock ?? DateTime.now,
       policies = {
         for (final k in CatalogKind.values)
           k: const ReadPolicy(Duration(minutes: 5)),
         CatalogKind.models: const ReadPolicy(
           Duration(minutes: 30),
           grace: Duration(minutes: 30),
         ),
         CatalogKind.quota: const ReadPolicy(Duration(minutes: 1)),
         CatalogKind.apps: const ReadPolicy(Duration(minutes: 2)),
         CatalogKind.mcp: const ReadPolicy(Duration(minutes: 2)),
         ...overrides,
       };
  final _cache = <ReadKey, ({DateTime time, Object? data})>{};
  final _jobs = <ReadKey, _Job>{};
  final _queues = <String, List<_Job>>{};
  final _active = <String, int>{};
  int _running = 0, _idle = 0, hits = 0, merged = 0, misses = 0, failures = 0;
  void invalidate(String host, {String? scope, CatalogKind? kind}) {
    bool match(ReadKey k) =>
        k.host == host &&
        (scope == null || scope == k.scope) &&
        (kind == null || kind == k.kind);
    _cache.removeWhere((k, _) => match(k));
    for (final j in _jobs.values.where((j) => match(j.key)).toList()) {
      j.invalid = true;
      _jobs.remove(j.key);
      final q = _queues[host];
      if (q != null && q.remove(j)) {
        if (q.isEmpty) _queues.remove(host);
        j.done.completeError(StateError('Expired scope'));
      }
    }
  }

  Future<T> read<T>(
    ReadKey key,
    Future<T> Function() load, {
    bool force = false,
    bool background = false,
  }) async {
    final p = policies[key.kind]!;
    final cached = _cache[key];
    if (!force && cached != null) {
      final age = now().difference(cached.time);
      if (!age.isNegative && age < p.ttl + p.grace) {
        hits++;
        if (age >= p.ttl) {
          unawaited(
            _schedule(
              key,
              load,
              true,
            ).then<void>((_) {}, onError: (Object _) {}),
          );
        }
        return cached.data as T;
      }
    }
    return await _schedule(key, load, background) as T;
  }

  Future<Object?> _schedule(
    ReadKey key,
    Future<Object?> Function() load,
    bool idle,
  ) {
    final old = _jobs[key];
    if (old != null) {
      merged++;
      if (!idle && (_queues[key.host]?.contains(old) ?? false)) {
        old.idle = false;
        _pump();
      }
      return old.done.future;
    }
    if (_jobs.length >= capacity) {
      return Future.error(StateError('Catalog queue full'));
    }
    misses++;
    final job = _jobs[key] = _Job(key, load, idle);
    (_queues[key.host] ??= []).add(job);
    _pump();
    return job.done.future;
  }

  void _pump() {
    while (_running < limit) {
      _Job? next;
      for (final idle in [false, true]) {
        if (idle && _idle > 0) break;
        for (final h in _queues.keys.toList()) {
          if ((_active[h] ?? 0) >= perHost) continue;
          final q = _queues[h]!;
          final i = q.indexWhere((j) => j.idle == idle);
          if (i < 0) continue;
          next = q.removeAt(i);
          _queues.remove(h);
          if (q.isNotEmpty) _queues[h] = q;
          break;
        }
        if (next != null) break;
      }
      if (next == null) return;
      _running++;
      if (next.idle) _idle++;
      _active[next.key.host] = (_active[next.key.host] ?? 0) + 1;
      unawaited(_run(next));
    }
  }

  Future<void> _run(_Job j) async {
    final k = j.key;
    try {
      final value = await j.load();
      if (j.invalid) throw StateError('Expired scope');
      if (value != null) {
        _cache.remove(k);
        _cache[k] = (time: now(), data: value);
        if (_cache.length > capacity) _cache.remove(_cache.keys.first);
      }
      j.done.complete(value);
    } catch (e, s) {
      failures++;
      j.done.completeError(e, s);
    } finally {
      if (identical(_jobs[k], j)) _jobs.remove(k);
      _running--;
      if (j.idle) _idle--;
      if (_active[k.host] == 1) {
        _active.remove(k.host);
      } else {
        _active[k.host] = _active[k.host]! - 1;
      }
      _pump();
    }
  }
}

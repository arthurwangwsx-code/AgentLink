import 'package:agent_chat_flutter/domain/extension_entry.dart';

import 'dart:async';

import 'package:agent_chat_flutter/transport/catalog_reads.dart';
import 'package:agent_chat_flutter/domain/quota_models.dart';
import 'package:flutter_test/flutter_test.dart';

ReadKey key(String host, String scope) =>
    (host: host, scope: scope, kind: CatalogKind.models);
void main() {
  test('extension identity and disabled apps never cross account or cwd', () {
    final apps = parseCatalog(CatalogKind.apps, {
      'data': [
        {'name': 'Demo', 'id': 'a', 'isAccessible': true, 'isEnabled': true},
        {
          'name': 'Disabled',
          'id': 'b',
          'isAccessible': true,
          'isEnabled': false,
        },
      ],
    }, '/project');
    expect(apps.first.path, 'app://a');
    expect(apps.last.selectable, isFalse);
    expect(apps.first.scoped('a').token, isNot(apps.first.scoped('b').token));
    expect(apps.first.scoped('a').token, apps.first.scoped('a').token);
    expect(
      parseCatalog(CatalogKind.skills, {
        'data': [
          {
            'cwd': '/elsewhere',
            'skills': [
              {'name': 'wrong', 'enabled': true, 'path': '/file'},
            ],
          },
        ],
      }, '/project'),
      isEmpty,
    );
  });
  test('background concurrency leaves room for urgent reads', () async {
    final r = CatalogReads(limit: 2);
    final blocker = Completer<int>();
    final order = <int>[];
    final first = r.read(
      key('one', 'a'),
      () => blocker.future,
      background: true,
    );
    final second = r.read(key('two', 'b'), () async {
      order.add(2);
      return 2;
    }, background: true);
    await r.read(key('three', 'c'), () async {
      order.add(3);
      return 3;
    });
    expect(order, [3]);
    blocker.complete(1);
    await Future.wait([first, second]);
    expect(order, [3, 2]);
  });

  test('TTL, force, stale while refreshing and account separation', () async {
    var t = DateTime.utc(2026);
    final r = CatalogReads(clock: () => t);
    var count = 0;
    Future<int> load() async => ++count;
    final k = key('a', 'one');
    expect(await Future.wait([r.read(k, load), r.read(k, load)]), [1, 1]);
    expect(await r.read(k, load), 1);
    expect(await r.read(key('a', 'two'), load), 2);
    expect(await r.read(k, load, force: true), 3);
    t = t.add(const Duration(minutes: 30));
    expect(await r.read(k, load), 3);
    await Future<void>.delayed(Duration.zero);
    expect(await r.read(k, load), 4);
    expect(r.merged, 1);
    t = t.add(const Duration(hours: 1));
    expect(await r.read(k, load), 5);
  });
  test(
    'six hosts: global and per host budgets, slow host does not block others',
    () async {
      final r = CatalogReads();
      final slow = Completer<void>();
      var active = 0, peak = 0;
      final counts = List.filled(6, 0);
      final jobs = [
        for (int h = 0; h < 6; h++)
          for (int n = 0; n < 6; n++)
            r.read(key('$h', '$n'), () async {
              active++;
              if (active > peak) peak = active;
              expect(++counts[h], lessThanOrEqualTo(2));
              if (h == 0) await slow.future;
              await Future<void>.delayed(Duration.zero);
              counts[h]--;
              active--;
              return h;
            }),
      ];
      await Future.wait(jobs.skip(6)).timeout(const Duration(seconds: 3));
      expect(peak, 4);
      expect(active, 2);
      slow.complete();
      await Future.wait(jobs);
      expect(active, 0);
    },
  );
  test('late completion invalidated and failure frees slot', () async {
    final r = CatalogReads(limit: 1);
    final first = Completer<int>();
    final k = key('a', 'one');
    final a = expectLater(r.read(k, () => first.future), throwsStateError);
    r.invalidate('a');
    final b = expectLater(
      r.read<int>(k, () async => throw StateError('offline')),
      throwsStateError,
    );
    final c = r.read(key('b', 'one'), () async => 42);
    first.complete(1);
    await a;
    await b;
    expect(await c, 42);
    expect(await r.read(k, () async => 2), 2);
  });
  test('Antigravity quota uses account groups not command token usage', () {
    final s = AgentQuotaSnapshot.antigravity({
      'usage': {'total_tokens': 0},
      'command': {
        'data': {
          'groups': [
            {
              'name': 'group',
              'buckets': [
                {
                  'name': 'model',
                  'remaining_fraction': 0.75,
                  'reset_time': '2026-01-01T00:00:00Z',
                },
                {'remaining_fraction': -1},
              ],
            },
          ],
        },
      },
    });
    expect(s.windows.single.usedFraction, .25);
    expect(s.windows.single.resetsAt, DateTime.utc(2026));
  });
}

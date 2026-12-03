// ADR-0034: optimistic transactions over several targets. Scenario tests,
// and a property test for INV-55: the layers of a transaction are shown
// together and undone together; every target still follows INV-44.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/collection.dart';
import 'package:orvo/core.dart';
import 'package:orvo/query.dart';
import 'package:test/test.dart';

import '../support/property.dart';

void main() {
  late FakeAsync async;
  late OrvoContainer c;

  void run(void Function() body) {
    FakeAsync().run((a) {
      async = a;
      c = OrvoContainer(retry: RetryPolicy.none);
      body();
      c.dispose();
      a.flushMicrotasks();
    });
  }

  test('one request, a detail, a list and a counter change together', () {
    run(() {
      var likes = 0;
      final liked = <int>{};
      final story = family(
        (int id) => query((ref) async => liked.contains(id), name: 'story'),
      );
      final count = query((ref) async => likes, name: 'count');
      final feed = query(
        (ref) async => [
          for (final id in [1, 2]) (id, liked.contains(id)),
        ],
        name: 'feed',
      );
      for (final d in [story(1), count, feed]) {
        c.listen(d, (_, _) {});
      }
      async.flushMicrotasks();
      final done = Completer<void>();
      final result = c.optimisticAll([
        story(1).change((_) => true),
        count.change((n) => n + 1),
        feed.change((rows) => [for (final (id, l) in rows) (id, id == 1 || l)]),
      ], () => done.future);
      async.flushMicrotasks();
      expect(c.read(story(1)).valueOrNull, isTrue);
      expect(c.read(count).valueOrNull, 1);
      expect(c.read(feed).valueOrNull, [(1, true), (2, false)]);
      // The server applies it; every target reloads with it.
      liked.add(1);
      likes = 1;
      done.complete();
      async.flushMicrotasks();
      expect(c.read(story(1)).valueOrNull, isTrue);
      expect(c.read(count).valueOrNull, 1);
      expect(result, completes);
    });
  });

  test('a failure undoes every change of the transaction', () {
    run(() {
      final a = query((ref) async => 0, name: 'a');
      final b = query((ref) async => 0, name: 'b');
      c
        ..listen(a, (_, _) {})
        ..listen(b, (_, _) {});
      async.flushMicrotasks();
      final failing = Completer<void>();
      Object? error;
      c
          .optimisticAll([
            a.change((v) => v + 1),
            b.change((v) => v + 10),
          ], () => failing.future)
          .catchError((Object e) => error = e);
      async.flushMicrotasks();
      expect((c.read(a).valueOrNull, c.read(b).valueOrNull), (1, 10));
      failing.completeError(StateError('offline'));
      async.flushMicrotasks();
      expect((c.read(a).valueOrNull, c.read(b).valueOrNull), (0, 0));
      expect(error, isA<StateError>());
    });
  });

  test('success reloads every target, and the reload replaces the changes', () {
    run(() {
      final fetches = <String, int>{};
      final server = {'a': 0, 'b': 0};
      AsyncDerivedDef<int> target(String name) => query((ref) async {
        fetches[name] = (fetches[name] ?? 0) + 1;
        return server[name]!;
      }, name: name);
      final a = target('a');
      final b = target('b');
      c
        ..listen(a, (_, _) {})
        ..listen(b, (_, _) {});
      async.flushMicrotasks();
      final done = Completer<void>();
      unawaited(
        c.optimisticAll([
          a.change((v) => v + 1),
          b.change((v) => v + 1),
        ], () => done.future),
      );
      async.flushMicrotasks();
      // The server applied something else: the reload's data wins.
      server
        ..['a'] = 5
        ..['b'] = 7;
      done.complete();
      async.flushMicrotasks();
      expect(fetches, {'a': 2, 'b': 2});
      expect((c.read(a).valueOrNull, c.read(b).valueOrNull), (5, 7));
    });
  });

  test('changeEach creates no member that has no node', () {
    run(() {
      var fetches = 0;
      final item = family(
        (int id) => query((ref) async {
          fetches++;
          return 'item $id';
        }),
      );
      // Resolves key 5 without making its node.
      c.invalidate(item(5));
      final done = Completer<void>();
      unawaited(
        c.optimisticAll([item.changeEach((s) => '$s!')], () => done.future),
      );
      done.complete();
      async.flushMicrotasks();
      expect(fetches, 0);
    });
  });

  test('changeEach changes every member of a family that exists', () {
    run(() {
      final item = family((int id) => query((ref) async => 'item $id'));
      c
        ..listen(item(1), (_, _) {})
        ..listen(item(2), (_, _) {});
      async.flushMicrotasks();
      final done = Completer<void>();
      unawaited(
        c.optimisticAll([item.changeEach((s) => '$s!')], () => done.future),
      );
      async.flushMicrotasks();
      expect(c.read(item(1)).valueOrNull, 'item 1!');
      expect(c.read(item(2)).valueOrNull, 'item 2!');
      // A member created later is not part of it.
      c.listen(item(3), (_, _) {});
      async.flushMicrotasks();
      expect(c.read(item(3)).valueOrNull, 'item 3');
      done.complete();
      async.flushMicrotasks();
    });
  });

  test('a row of a paged list', () {
    run(() {
      final feed = paged<int, String>(
        (ref, page) async => PageResult(['a$page', 'b$page'], next: null),
        first: 0,
        name: 'feed',
      );
      c.listen(feed, (_, _) {});
      async.flushMicrotasks();
      final done = Completer<void>();
      c.optimisticAll([
        feed.change(
          (page) => page.withItems(
            (items) => [for (final s in items) s == 'a0' ? 'A0' : s],
          ),
        ),
      ], () => done.future).ignore();
      async.flushMicrotasks();
      expect(c.read(feed).valueOrNull!.items, ['A0', 'b0']);
      expect(c.read(feed).valueOrNull!.hasMore, isFalse);
      done.completeError(StateError('x'));
      async.flushMicrotasks();
      expect(c.read(feed).valueOrNull!.items, ['a0', 'b0']);
    });
  });

  property('INV-55: a transaction is all or nothing, on every target', (
    random,
    describe,
  ) {
    FakeAsync().run((a) {
      // Each transaction t sets bit t on the targets it touches; the server
      // holds the bits of transactions that succeeded.
      final server = <String, int>{'x': 0, 'y': 0, 'k1': 0, 'k2': 0};
      final x = query((ref) async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return server['x']!;
      }, name: 'x');
      final y = query((ref) async => server['y']!, name: 'y');
      final k = family(
        (int i) => query((ref) async => server['k$i']!, name: 'k$i'),
      );
      final c = OrvoContainer(retry: RetryPolicy.none);
      final targets = <String, AsyncDerivedDef<int>>{
        'x': x,
        'y': y,
        'k1': k(1),
        'k2': k(2),
      };
      for (final d in targets.values) {
        c.listen(d, (_, _) {});
      }
      a.flushMicrotasks();
      a.elapse(const Duration(milliseconds: 10));
      // Open transactions: id -> (targets, completer).
      final open = <int, (Set<String>, Completer<void>)>{};
      final failed = <int>{};
      final steps = <String>[];
      var next = 0;
      try {
        for (var step = 0; step < 30; step++) {
          switch (random.nextInt(3)) {
            case 0:
              final t = next++;
              final bit = 1 << t;
              final touched = random.nextBool()
                  ? {
                      'x',
                      'y',
                      'k1',
                      'k2',
                    }.where((_) => random.nextBool()).toSet()
                  : {'k1', 'k2'};
              final changes = <OptimisticChange<Object?>>[
                for (final name in touched)
                  if (!name.startsWith('k'))
                    targets[name]!.change((v) => v | bit),
                if (touched.contains('k1') || touched.contains('k2'))
                  k.changeEach((v) => v | bit),
              ];
              // changeEach touches both keys.
              if (touched.any((n) => n.startsWith('k'))) {
                touched.addAll({'k1', 'k2'});
              }
              final done = Completer<void>();
              open[t] = (touched, done);
              steps.add('start $t on $touched');
              c
                  .optimisticAll(changes, () => done.future)
                  .catchError((Object _) {});
            case 1 when open.isNotEmpty:
              final t = open.keys.elementAt(random.nextInt(open.length));
              final (touched, done) = open.remove(t)!;
              if (random.nextBool()) {
                steps.add('ok $t');
                for (final name in touched) {
                  server[name] = server[name]! | (1 << t);
                }
                done.complete();
              } else {
                steps.add('fail $t');
                failed.add(t);
                done.completeError(StateError('fail $t'));
              }
            default:
              steps.add('wait');
          }
          a.flushMicrotasks();
          a.elapse(const Duration(milliseconds: 10));
          // Settled: open transactions show on their targets; failed ones
          // never do (their bits are not on the server either).
          for (final MapEntry(key: name, value: def) in targets.entries) {
            final shown = c.read(def).valueOrNull!;
            for (final MapEntry(key: t, value: (touched, _)) in open.entries) {
              final on = shown & (1 << t) != 0;
              expect(on, touched.contains(name), reason: '$name t$t\n$steps');
            }
            for (final t in failed) {
              expect(shown & (1 << t), 0, reason: '$name failed t$t\n$steps');
            }
            // Everything else is what the server has.
            final openBits = open.keys.fold(0, (m, t) => m | 1 << t);
            expect(
              shown & ~openBits,
              server[name]! & ~openBits,
              reason: '$name\n$steps',
            );
          }
        }
      } on Object {
        describe(steps.join('\n'));
        rethrow;
      } finally {
        c.dispose();
        a.flushMicrotasks();
      }
    });
  });
}

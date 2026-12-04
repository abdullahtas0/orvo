// ADR-0033: the query inspector's view of a container, and the actions and
// faults DevTools can apply. In fake time.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:orvo/persist.dart';
import 'package:orvo/query.dart';
// ignore: implementation_imports
import 'package:orvo/src/api/container.dart' show SimulatedFailure;
import 'package:test/test.dart';

final start = DateTime.utc(2026, 1, 1);

void main() {
  late FakeAsync async;
  late OrvoContainer c;

  void run(void Function() body) {
    FakeAsync().run((a) {
      async = a;
      c = OrvoContainer(
        clock: () => start.add(a.elapsed),
        retry: RetryPolicy.none,
        describeValue: (v) => '$v',
      );
      body();
      c.dispose();
      a.flushMicrotasks();
    });
  }

  Map<String, Object?> entry(String label) => c
      .debugQueries(c.graph.describeValue)
      .singleWhere((q) => q['label'] == label);

  test('status, value, freshness and watchers', () {
    run(() {
      var calls = 0;
      final todos = query(
        (ref) async {
          calls++;
          await Future<void>.delayed(const Duration(milliseconds: 100));
          return ['a', 'b'];
        },
        name: 'todos',
        staleTime: const Duration(seconds: 30),
      );
      final stop = c.listen(todos, (_, _) {});
      expect(entry('todos')['status'], 'loading');
      expect(entry('todos')['kind'], 'query');
      async.elapse(const Duration(milliseconds: 100));
      final q = entry('todos');
      expect(q['status'], 'data');
      expect(q['value'], '[a, b]');
      expect(q['watched'], isTrue);
      expect(q['staleInMs'], 30000);
      async.elapse(const Duration(seconds: 10));
      expect(entry('todos')['staleInMs'], 20000);
      stop();
      async.elapse(Duration.zero);
      expect(entry('todos')['watched'], isFalse);
      expect(entry('todos')['cacheEndsInMs'], 5 * 60 * 1000);
      expect(calls, 1);
    });
  });

  test('a released keyed query shows its remaining cache time', () {
    run(() {
      final item = family(
        (int id) => query(
          (ref) async => 'item $id',
          name: 'item',
          cacheTime: const Duration(minutes: 5),
        ),
      );
      final stop = c.listen(item(7), (_, _) {});
      async.flushMicrotasks();
      expect(entry('item')['key'], '7');
      stop();
      async.elapse(const Duration(minutes: 1));
      expect(entry('item')['cacheEndsInMs'], 4 * 60 * 1000);
    });
  });

  test('failNext fails the next run once; dependencies stay tracked', () {
    run(() {
      final id = state((ref) => 1, name: 'id');
      final user = query((ref) async => 'user ${ref.watch(id)}', name: 'user');
      c.listen(user, (_, _) {});
      async.flushMicrotasks();
      final node = entry('user')['id']! as int;
      expect(c.debugQueryAction(node, 'failNext'), isTrue);
      expect(entry('user')['fault'], 'fails next');
      c.debugQueryAction(node, 'refetch');
      async.flushMicrotasks();
      expect(c.read(user).error, isA<SimulatedFailure>());
      expect(entry('user')['status'], 'error');
      // Still depends on id, and the fault is gone.
      c.set(id.to(2));
      async.flushMicrotasks();
      expect(c.read(user).valueOrNull, 'user 2');
      expect(entry('user').containsKey('fault'), isFalse);
    });
  });

  test('delayNext delays the next result', () {
    run(() {
      final user = query((ref) async => 'u', name: 'user');
      c.listen(user, (_, _) {});
      async.flushMicrotasks();
      final node = entry('user')['id']! as int;
      c
        ..debugQueryAction(node, 'delayNext:2000')
        ..debugQueryAction(node, 'invalidate');
      async.elapse(const Duration(milliseconds: 1999));
      expect(entry('user')['status'], 'refreshing');
      async.elapse(const Duration(milliseconds: 1));
      expect(entry('user')['status'], 'data');
    });
  });

  test('an unknown node or action', () {
    run(() {
      final user = query((ref) async => 'u', name: 'user');
      c.read(user);
      expect(c.debugQueryAction(999999, 'refetch'), isFalse);
      final node = entry('user')['id']! as int;
      expect(() => c.debugQueryAction(node, 'explode'), throwsArgumentError);
    });
  });

  test('sensitive values and errors are redacted', () {
    run(() {
      final token = query(
        (ref) async => 'secret',
        name: 'token',
        sensitive: true,
      );
      c.listen(token, (_, _) {});
      async.flushMicrotasks();
      expect(entry('token')['value'], redactedValue);
    });
  });

  test('queries in a scope are listed as scoped', () {
    run(() {
      final id = state((ref) => 1);
      final user = query((ref) async => 'user ${ref.watch(id)}', name: 'user');
      final scope = c.scope(overrides: [id.overrideWithValue(2)]);
      scope.listen(user, (_, _) {});
      async.flushMicrotasks();
      final all = c
          .debugQueries(c.graph.describeValue)
          .where((q) => q['label'] == 'user');
      expect(all.where((q) => q['scoped'] == true), hasLength(1));
    });
  });

  test('an offline queue shows its calls and takes retry/discard', () {
    run(() {
      final store = MemoryPersistStore();
      c.dispose();
      c = OrvoContainer(
        overrides: [persistStore.overrideWithValue(store)],
        describeValue: (v) => '$v',
      );
      final send = action((ref, int n) async {
        throw StateError('down');
      }, name: 'send');
      final queue = offlineQueue(
        key: 'q',
        actions: [
          send.queued(
            id: 'send',
            codec: PersistCodec(encode: (n) => '$n', decode: int.parse),
          ),
        ],
        retry: RetryPolicy.none,
      );
      c.read(queue.status);
      unawaited(c.enqueue(queue, send, 1));
      async.flushMicrotasks();
      final tool = c.debugTools(c.graph.describeValue).single;
      expect(tool['kind'], 'offlineQueue');
      expect(tool['calls'], ['send']);
      expect(tool['blocked'], isTrue);
      expect(c.debugToolAction(tool['id']! as String, 'discardHead'), isTrue);
      async.flushMicrotasks();
      expect(c.debugTools(c.graph.describeValue).single['calls'], isEmpty);
    });
  });
}

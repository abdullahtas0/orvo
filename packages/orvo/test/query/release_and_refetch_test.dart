// ADR-0041: queries that are not in a family are released after their
// cache time too, unless keepAlive; AsyncLoading.refetch; requireValue.
// Scenario tests, and a property test for INV-61: an unwatched query goes
// once its cache time has passed, a watched or awaited one never does.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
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

  AsyncDerivedDef<int> counting(
    List<int> calls, {
    Duration cacheTime = const Duration(minutes: 5),
    bool keepAlive = false,
  }) => query(
    (ref) async {
      calls.add(0);
      return calls.length;
    },
    staleTime: const Duration(hours: 1),
    cacheTime: cacheTime,
    keepAlive: keepAlive,
    name: 'q',
  );

  group('release after cache time (not in a family)', () {
    test('unwatched: kept for its cache time, then released; the next '
        'watcher loads again', () {
      run(() {
        final calls = <int>[];
        final q = counting(calls);
        final stop = c.listen(q, (_, _) {});
        async.flushMicrotasks();
        expect(calls, hasLength(1));
        stop();
        async.elapse(const Duration(minutes: 4));
        c.listen(q, (_, _) {})();
        async.flushMicrotasks();
        expect(calls, hasLength(1)); // still cached, fresh
        async.elapse(const Duration(minutes: 5));
        c.listen(q, (_, _) {});
        async.flushMicrotasks();
        expect(calls, hasLength(2)); // released, loaded again
      });
    });

    test('watched again in time: the release is called off', () {
      run(() {
        final calls = <int>[];
        final q = counting(calls, cacheTime: const Duration(seconds: 10));
        final stop = c.listen(q, (_, _) {});
        async.flushMicrotasks();
        stop();
        async.elapse(const Duration(seconds: 5));
        c.listen(q, (_, _) {});
        async.elapse(const Duration(minutes: 1));
        expect(calls, hasLength(1));
        expect(c.read(q).valueOrNull, isNotNull);
      });
    });

    test('keepAlive: never released', () {
      run(() {
        final calls = <int>[];
        final q = counting(calls, keepAlive: true);
        c.listen(q, (_, _) {})();
        async.elapse(const Duration(hours: 2));
        c.listen(q, (_, _) {});
        async.flushMicrotasks();
        expect(calls, hasLength(1));
      });
    });

    test('only read, never watched: released too', () {
      run(() {
        final calls = <int>[];
        final q = counting(calls, cacheTime: const Duration(seconds: 1));
        c.read(q);
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 2));
        c.read(q);
        async.flushMicrotasks();
        expect(calls, hasLength(2));
      });
    });

    test('a load someone awaits is not cut short', () {
      run(() {
        final gate = Completer<int>();
        final q = query(
          (ref) => gate.future,
          cacheTime: Duration.zero,
          name: 'slow',
        );
        int? got;
        c.read(q.future).then((v) => got = v);
        async.elapse(const Duration(seconds: 1));
        gate.complete(3);
        async.flushMicrotasks();
        expect(got, 3);
      });
    });

    test('a derived value that watches it keeps it', () {
      run(() {
        final calls = <int>[];
        final q = counting(calls, cacheTime: Duration.zero);
        final doubled = derived((ref) => (ref.watch(q).valueOrNull ?? 0) * 2);
        c.listen(doubled, (_, _) {});
        async.elapse(const Duration(minutes: 10));
        expect(calls, hasLength(1));
      });
    });

    test('a scope that read it through its parent reads the next one', () {
      run(() {
        final calls = <int>[];
        final q = counting(calls, cacheTime: const Duration(seconds: 1));
        final other = state((ref) => 0);
        final scope = c.scope(overrides: [other.overrideWithValue(1)]);
        scope.read(q);
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 2));
        expect(scope.read(q), isA<AsyncLoading<int>>());
        async.flushMicrotasks();
        expect(scope.read(q).hasValue, isTrue);
        expect(calls, hasLength(2));
      });
    });

    test('a keyed query with keepAlive stays', () {
      run(() {
        final calls = <int>[];
        final item = family(
          (int id) => query(
            (ref) async => calls..add(id),
            keepAlive: true,
            staleTime: const Duration(hours: 1),
          ),
        );
        c.listen(item(1), (_, _) {})();
        async.elapse(const Duration(hours: 1));
        c.listen(item(1), (_, _) {});
        async.flushMicrotasks();
        expect(calls, [1]);
      });
    });

    test('a plain asyncDerived is not a query: kept', () {
      run(() {
        var calls = 0;
        final a = asyncDerived((ref) async => ++calls);
        c.listen(a, (_, _) {})();
        async.elapse(const Duration(hours: 1));
        c.read(a);
        async.flushMicrotasks();
        expect(calls, 1);
      });
    });
  });

  group('AsyncLoading.refetch', () {
    test('false for the first load and when a dependency changed; true for '
        'refresh, invalidate, polling and retries', () {
      run(() {
        final filter = state((ref) => 'a');
        var fail = false;
        final gallery = query(
          (ref) async {
            final f = ref.watch(filter);
            await Future<void>.delayed(const Duration(milliseconds: 1));
            if (fail) throw StateError('x');
            return f;
          },
          retry: RetryPolicy(
            (n, _) => n < 1 ? const Duration(milliseconds: 1) : null,
          ),
          refetchInterval: const Duration(seconds: 30),
        );
        final seen = <String>[];
        c.listen(gallery, (_, next) {
          if (next case AsyncLoading(:final refetch, :final retryCount)) {
            seen.add('loading refetch=$refetch retry=$retryCount');
          }
        }, fireImmediately: true);
        async.elapse(const Duration(milliseconds: 5));
        c.set(filter.to('b'));
        async.elapse(const Duration(milliseconds: 5));
        c.invalidate(gallery);
        async.elapse(const Duration(milliseconds: 5));
        unawaited(c.refresh(gallery));
        async.elapse(const Duration(milliseconds: 5));
        async.elapse(const Duration(seconds: 30)); // poll
        async.elapse(const Duration(milliseconds: 5));
        fail = true;
        c.invalidate(gallery);
        async.elapse(const Duration(milliseconds: 10));
        expect(seen, [
          'loading refetch=false retry=0', // first load
          'loading refetch=false retry=0', // filter changed
          'loading refetch=true retry=0', // invalidate
          'loading refetch=true retry=0', // refresh
          'loading refetch=true retry=0', // poll
          'loading refetch=true retry=0', // invalidate, then it fails
          'loading refetch=true retry=1', // the retry is scheduled
          'loading refetch=true retry=1', // and runs
        ]);
      });
    });
  });

  group('requireValue', () {
    test('data, and loading or error that kept data; throws without', () {
      final at = DateTime.utc(2026);
      final data = AsyncData(1, updatedAt: at);
      expect(data.requireValue, 1);
      expect(AsyncLoading<int>(previous: data).requireValue, 1);
      expect(
        AsyncError<int>(
          StateError('x'),
          StackTrace.empty,
          previous: data,
        ).requireValue,
        1,
      );
      expect(() => const AsyncLoading<int>().requireValue, throwsStateError);
      expect(() => const AsyncIdle<int>().requireValue, throwsStateError);
    });

    test('a nullable value that was null still counts as a value', () {
      final at = DateTime.utc(2026);
      final loading = AsyncLoading<String?>(
        previous: AsyncData(null, updatedAt: at),
      );
      final shown = switch (loading) {
        AsyncValue(hasValue: true, :final requireValue) =>
          'value $requireValue',
        _ => 'spinner',
      };
      expect(shown, 'value null');
    });
  });

  property('INV-61: an unwatched query goes after its cache time; a '
      'watched one never does', (random, describe) {
    FakeAsync().run((async) {
      final calls = <int>[];
      const cacheTime = Duration(seconds: 10);
      final q = query(
        (ref) async {
          calls.add(0);
          return calls.length;
        },
        staleTime: const Duration(days: 1),
        cacheTime: cacheTime,
        refetchOnVisible: false,
        refetchOnReconnect: false,
      );
      final container = OrvoContainer(retry: RetryPolicy.none);
      final watchers = <void Function()>[];
      var alive = false; // model: a node with data exists
      var unwatchedFor = Duration.zero;
      var loads = 0;
      final steps = <String>[];
      for (var step = 0; step < 25; step++) {
        switch (random.nextInt(3)) {
          case 0:
            steps.add('watch');
            watchers.add(container.listen(q, (_, _) {}));
            if (!alive) loads++;
            alive = true;
            unwatchedFor = Duration.zero;
          case 1 when watchers.isNotEmpty:
            steps.add('unwatch');
            watchers.removeAt(random.nextInt(watchers.length))();
          default:
            final ms = random.nextInt(8000);
            steps.add('wait ${ms}ms');
            async.elapse(Duration(milliseconds: ms));
            if (watchers.isEmpty && alive) {
              unwatchedFor += Duration(milliseconds: ms);
              if (unwatchedFor >= cacheTime) alive = false;
            }
        }
        async.flushMicrotasks();
        if (watchers.isEmpty && step > 0 && steps.last == 'unwatch') {
          unwatchedFor = Duration.zero;
        }
        describe(steps.join(', '));
        expect(calls.length, loads, reason: 'loads');
        if (watchers.isNotEmpty) {
          expect(container.read(q).hasValue, isTrue);
        }
      }
      container.dispose();
    });
  });
}

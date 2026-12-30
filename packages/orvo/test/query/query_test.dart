// ADR-0023: query. Scenario tests under fake time: the container's clock and
// every timer (retry, polling, cache time) follow FakeAsync.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:orvo/query.dart';
import 'package:test/test.dart';

final start = DateTime.utc(2026, 1, 1);

/// A backend that counts calls; each call answers after [latency].
final class Backend {
  Backend({this.latency = const Duration(milliseconds: 100)});

  final Duration latency;
  final List<String> calls = [];
  final List<String> cancelled = [];
  final List<Object> failures = [];

  Future<String> get(String key, CancelSignal cancel) {
    calls.add(key);
    final result = Completer<String>();
    final timer = Timer(latency, () {
      if (result.isCompleted) return;
      if (failures.isNotEmpty) {
        result.completeError(failures.removeAt(0));
      } else {
        result.complete('$key#${calls.length}');
      }
    });
    cancel.onCancel(() {
      if (result.isCompleted) return;
      timer.cancel();
      cancelled.add(key);
      result.completeError(StateError('cancelled'));
    });
    return result.future;
  }
}

/// Runs [body] in fake time with a container whose clock is fake time.
void fake(void Function(FakeAsync async, OrvoContainer container) body) {
  FakeAsync().run((async) {
    final container = OrvoContainer(
      clock: () => start.add(async.elapsed),
      scheduler: const MicrotaskScheduler(),
    );
    body(async, container);
    container.dispose();
    async.flushMicrotasks();
  });
}

void main() {
  late Backend backend;
  setUp(() => backend = Backend());

  group('staleness', () {
    test('fresh data is not fetched again when watched again', () {
      fake((async, c) {
        final todos = query(
          (ref) => backend.get('todos', ref.cancelSignal),
          staleTime: const Duration(minutes: 1),
        );
        var stop = c.listen(todos, (_, _) {});
        async.elapse(const Duration(milliseconds: 150));
        expect(c.read(todos).valueOrNull, 'todos#1');
        stop();
        async.elapse(const Duration(seconds: 30));
        stop = c.listen(todos, (_, _) {});
        async.elapse(const Duration(milliseconds: 150));
        expect(backend.calls, ['todos'], reason: 'still fresh (INV-36)');
        stop();
        async.elapse(const Duration(seconds: 40)); // now stale
        c.listen(todos, (_, _) {});
        expect(
          c.read(todos).valueOrNull,
          'todos#1',
          reason: 'stale data stays',
        );
        expect(c.read(todos).isLoading, isTrue);
        async.elapse(const Duration(milliseconds: 150));
        expect(backend.calls, ['todos', 'todos']);
        expect(c.read(todos).valueOrNull, 'todos#2');
      });
    });
  });

  group('refetch triggers', () {
    test('becoming visible reloads stale watched queries only', () {
      fake((async, c) {
        final fresh = query(
          (ref) => backend.get('fresh', ref.cancelSignal),
          staleTime: const Duration(hours: 1),
        );
        final stale = query((ref) => backend.get('stale', ref.cancelSignal));
        final unwatched = query(
          (ref) => backend.get('unwatched', ref.cancelSignal),
        );
        c
          ..listen(fresh, (_, _) {})
          ..listen(stale, (_, _) {});
        final stop = c.listen(unwatched, (_, _) {});
        async.elapse(const Duration(milliseconds: 150));
        stop();
        backend.calls.clear();
        c.lifecycle.handle(RawLifecycleState.hidden);
        async.elapse(const Duration(minutes: 5));
        c.lifecycle.handle(RawLifecycleState.resumed);
        async.elapse(const Duration(milliseconds: 150));
        expect(backend.calls, ['stale']);
      });
    });

    test('coming back online reloads stale watched queries', () {
      fake((async, c) {
        final todos = query((ref) => backend.get('todos', ref.cancelSignal));
        c.listen(todos, (_, _) {});
        async.elapse(const Duration(milliseconds: 150));
        c.set(online.to(false));
        async.elapse(const Duration(seconds: 1));
        expect(backend.calls, [
          'todos',
        ], reason: 'going offline fetches nothing');
        c.set(online.to(true));
        async.elapse(const Duration(milliseconds: 150));
        expect(backend.calls, ['todos', 'todos']);
      });
    });

    test('triggers can be turned off', () {
      fake((async, c) {
        final todos = query(
          (ref) => backend.get('todos', ref.cancelSignal),
          refetchOnVisible: false,
          refetchOnReconnect: false,
        );
        c.listen(todos, (_, _) {});
        async.elapse(const Duration(milliseconds: 150));
        c.lifecycle.handle(RawLifecycleState.hidden);
        c.lifecycle.handle(RawLifecycleState.resumed);
        c
          ..set(online.to(false))
          ..set(online.to(true));
        async.elapse(const Duration(seconds: 1));
        expect(backend.calls, ['todos']);
      });
    });
  });

  group('polling', () {
    test('polls while watched and visible, pauses while hidden (INV-37)', () {
      fake((async, c) {
        final prices = query(
          (ref) => backend.get('prices', ref.cancelSignal),
          refetchInterval: const Duration(seconds: 10),
          staleTime: const Duration(hours: 1),
        );
        final stop = c.listen(prices, (_, _) {});
        async.elapse(const Duration(seconds: 25)); // loads at 0, 10, 20
        expect(backend.calls, hasLength(3));
        c.lifecycle.handle(RawLifecycleState.hidden);
        async.elapse(const Duration(minutes: 5));
        expect(backend.calls, hasLength(3), reason: 'no polling while hidden');
        c.lifecycle.handle(RawLifecycleState.resumed);
        async.elapse(const Duration(seconds: 11));
        expect(backend.calls, hasLength(4), reason: 'resumed polling');
        stop();
        async.elapse(const Duration(minutes: 1));
        expect(
          backend.calls,
          hasLength(4),
          reason: 'no polling when unwatched',
        );
      });
    });

    group('refetchIntervalFor (INV-72)', () {
      const every4s = Duration(seconds: 4);
      Duration? untilDone(String value) => value == 'done' ? null : every4s;

      test('stops when the value says so', () {
        fake((async, c) {
          var loads = 0;
          final job = query<String>(
            (ref) async => ++loads < 3 ? 'running' : 'done',
            refetchIntervalFor: untilDone,
          );
          c.listen(job, (_, _) {});
          async.elapse(const Duration(seconds: 9)); // loads at 0, 4, 8
          expect(loads, 3);
          expect(c.read(job).valueOrNull, 'done');
          async.elapse(const Duration(hours: 1));
          expect(loads, 3, reason: 'the result is final');
        });
      });

      test('the interval follows the value', () {
        fake((async, c) {
          var loads = 0;
          final job = query<int>(
            (ref) async => ++loads,
            refetchIntervalFor: (n) => Duration(seconds: n * 10),
          );
          c.listen(job, (_, _) {});
          async.elapse(const Duration(seconds: 9));
          expect(loads, 1);
          async.elapse(const Duration(seconds: 2)); // 10
          expect(loads, 2);
          async.elapse(const Duration(seconds: 18)); // 29
          expect(loads, 2);
          async.elapse(const Duration(seconds: 2)); // 30
          expect(loads, 3);
        });
      });

      test('a refresh that brings a running value polls again', () {
        fake((async, c) {
          var loads = 0;
          var status = 'done';
          final job = query<String>((ref) async {
            loads++;
            return status;
          }, refetchIntervalFor: untilDone);
          c.listen(job, (_, _) {});
          async.elapse(const Duration(minutes: 1));
          expect(loads, 1);
          status = 'running';
          unawaited(c.refresh(job));
          async.elapse(const Duration(seconds: 5));
          expect(loads, 3);
        });
      });

      test('setData stops and starts it', () {
        fake((async, c) {
          var loads = 0;
          final job = query<String>((ref) async {
            loads++;
            return 'running';
          }, refetchIntervalFor: untilDone);
          c.listen(job, (_, _) {});
          async.flushMicrotasks();
          c.setData(job, (_) => 'done');
          async.elapse(const Duration(minutes: 1));
          expect(loads, 1);
          c.setData(job, (_) => 'running');
          async.elapse(const Duration(seconds: 5));
          expect(loads, 2);
        });
      });

      test('a confirmed change kept without a reload stops it', () {
        fake((async, c) {
          var loads = 0;
          final job = query<String>((ref) async {
            loads++;
            return 'running';
          }, refetchIntervalFor: untilDone);
          c.listen(job, (_, _) {});
          async.flushMicrotasks();
          unawaited(
            c.optimistic(job, (_) => 'done', () async {}, reload: false),
          );
          async.elapse(const Duration(minutes: 1));
          expect(c.read(job).valueOrNull, 'done');
          expect(loads, 1);
        });
      });

      test('an unconfirmed optimistic change does not stop it', () {
        fake((async, c) {
          var loads = 0;
          final job = query<String>((ref) async {
            loads++;
            return 'running';
          }, refetchIntervalFor: untilDone);
          c.listen(job, (_, _) {});
          async.flushMicrotasks();
          final request = Completer<void>();
          unawaited(c.optimistic(job, (_) => 'done', () => request.future));
          async.elapse(const Duration(seconds: 9));
          expect(loads, 3);
          request.complete();
        });
      });

      test('after a failure the data it kept decides', () {
        fake((async, c) {
          var loads = 0;
          var fail = false;
          var status = 'running';
          final job = query<String>(
            (ref) async {
              loads++;
              if (fail) throw const FormatException('down');
              return status;
            },
            retry: RetryPolicy.none,
            refetchIntervalFor: untilDone,
          );
          c.listen(job, (_, _) {});
          async.flushMicrotasks();
          fail = true;
          async.elapse(const Duration(seconds: 9)); // fails at 4 and 8
          expect(c.read(job), isA<AsyncError<String>>());
          expect(loads, 3);
          fail = false;
          status = 'done';
          async.elapse(const Duration(minutes: 1));
          expect(loads, 4);
          fail = true;
          unawaited(c.refresh(job).then((_) {}, onError: (Object _) {}));
          async.elapse(const Duration(minutes: 1));
          expect(c.read(job), isA<AsyncError<String>>());
          expect(loads, 5, reason: 'the kept data is final');
        });
      });

      test('without data, refetchInterval applies', () {
        for (final (interval, expected) in [(null, 1), (every4s, 3)]) {
          fake((async, c) {
            var loads = 0;
            final job = query<String>(
              (ref) async {
                if (++loads < 3) throw const FormatException('down');
                return 'done';
              },
              retry: RetryPolicy.none,
              refetchInterval: interval,
              refetchIntervalFor: untilDone,
            );
            c.listen(job, (_, _) {});
            async.elapse(const Duration(minutes: 1));
            expect(loads, expected);
          });
        }
      });

      test('does not start again when the app comes back', () {
        fake((async, c) {
          var loads = 0;
          final job = query<String>(
            (ref) async {
              loads++;
              return 'done';
            },
            staleTime: const Duration(hours: 1),
            refetchIntervalFor: untilDone,
          );
          c.listen(job, (_, _) {});
          async.elapse(const Duration(seconds: 1));
          c.lifecycle.handle(RawLifecycleState.hidden);
          c.lifecycle.handle(RawLifecycleState.resumed);
          async.elapse(const Duration(minutes: 1));
          expect(loads, 1);
        });
      });

      test('an error it throws is reported, and polling stops', () {
        final errors = <Object>[];
        runZonedGuarded(() {
          fake((async, c) {
            var loads = 0;
            final job = query<int>(
              (ref) async => ++loads,
              refetchIntervalFor: (_) => throw const FormatException('bad'),
            );
            c.listen(job, (_, _) {});
            async.elapse(const Duration(minutes: 1));
            expect(c.read(job).valueOrNull, 1);
            expect(loads, 1);
          });
        }, (error, _) => errors.add(error));
        expect(errors, [isA<FormatException>()]);
      });
    });
  });

  group('retry', () {
    test('retries with backoff, shows the last error while retrying', () {
      fake((async, c) {
        backend.failures.addAll([
          const FormatException('a'),
          const FormatException('b'),
        ]);
        final todos = query((ref) => backend.get('todos', ref.cancelSignal));
        c.listen(todos, (_, _) {});
        async.elapse(const Duration(milliseconds: 150)); // first call failed
        final retrying = c.read(todos);
        expect(retrying, isA<AsyncLoading<String>>());
        expect((retrying as AsyncLoading<String>).retryCount, 1);
        expect(retrying.lastError, isA<FormatException>());
        async.elapse(const Duration(milliseconds: 200)); // retry 1 at 200 ms
        async.elapse(const Duration(milliseconds: 100)); // fails again
        async.elapse(const Duration(milliseconds: 400)); // retry 2 at 400 ms
        async.elapse(const Duration(milliseconds: 100));
        expect(c.read(todos).valueOrNull, startsWith('todos#3'));
        expect(backend.calls, hasLength(3));
      });
    });

    test('gives up after three retries and shows the error (INV-38)', () {
      fake((async, c) {
        backend.failures.addAll([
          for (var i = 0; i < 10; i++) FormatException('$i'),
        ]);
        final todos = query((ref) => backend.get('todos', ref.cancelSignal));
        c.listen(todos, (_, _) {});
        async.elapse(const Duration(seconds: 10));
        expect(backend.calls, hasLength(4), reason: '1 call + 3 retries');
        expect(c.read(todos), isA<AsyncError<String>>());
        expect(c.read(todos).error, isA<FormatException>());
      });
    });

    test('programming errors are not retried', () {
      fake((async, c) {
        backend.failures.add(StateError('bug'));
        final todos = query((ref) => backend.get('todos', ref.cancelSignal));
        c.listen(todos, (_, _) {});
        async.elapse(const Duration(seconds: 10));
        expect(backend.calls, hasLength(1));
        expect(c.read(todos).error, isA<StateError>());
      });
    });

    test('RetryPolicy.none fails at once', () {
      fake((async, c) {
        backend.failures.add(const FormatException('x'));
        final todos = query(
          (ref) => backend.get('todos', ref.cancelSignal),
          retry: RetryPolicy.none,
        );
        c.listen(todos, (_, _) {});
        async.elapse(const Duration(seconds: 10));
        expect(backend.calls, hasLength(1));
        expect(c.read(todos), isA<AsyncError<String>>());
      });
    });

    test("the container's policy applies to queries without their own", () {
      FakeAsync().run((async) {
        final c = OrvoContainer(retry: RetryPolicy.none);
        backend.failures.addAll([
          const FormatException('a'),
          const FormatException('b'),
        ]);
        final plain = query((ref) => backend.get('plain', ref.cancelSignal));
        final own = query(
          (ref) => backend.get('own', ref.cancelSignal),
          retry: RetryPolicy((n, _) => n < 1 ? Duration.zero : null),
        );
        c.listen(plain, (_, _) {});
        async.elapse(const Duration(seconds: 1));
        expect(c.read(plain), isA<AsyncError<String>>());
        c.listen(own, (_, _) {});
        async.elapse(const Duration(seconds: 1));
        expect(c.read(own).valueOrNull, startsWith('own#'));
        expect(backend.calls, ['plain', 'own', 'own']);
        c.dispose();
      });
    });

    test('leaving during a retry wait cancels the retry; the next watcher '
        'starts over (INV-37)', () {
      // Found by the property test: the retry timer used to fire, and call
      // the backend, after the last watcher had left.
      fake((async, c) {
        backend.failures.add(const FormatException('x'));
        final todos = query((ref) => backend.get('todos', ref.cancelSignal));
        final stop = c.listen(todos, (_, _) {});
        async.elapse(const Duration(milliseconds: 150)); // failed, waits 200 ms
        stop();
        async.elapse(Duration.zero); // checked after the current event
        expect(c.read(todos), isA<AsyncIdle<String>>(), reason: 'no data yet');
        async.elapse(const Duration(seconds: 10));
        expect(backend.calls, ['todos'], reason: 'no request while unwatched');
        c.listen(todos, (_, _) {});
        expect(c.read(todos), isA<AsyncLoading<String>>());
        expect((c.read(todos) as AsyncLoading<String>).retryCount, 0);
        async.elapse(const Duration(milliseconds: 150));
        expect(backend.calls, ['todos', 'todos']);
        expect(c.read(todos).valueOrNull, 'todos#2');
      });
    });

    test('leaving during a load cancels it and keeps the previous data; '
        'the next watcher loads again even while that data is fresh', () {
      fake((async, c) {
        final id = state((ref) => 1);
        final item = query(
          (ref) => backend.get('item${ref.watch(id)}', ref.cancelSignal),
          staleTime: const Duration(minutes: 1),
        );
        final stop = c.listen(item, (_, _) {});
        async.elapse(const Duration(milliseconds: 150));
        c.set(id.to(2));
        async.flushMicrotasks(); // item2 is loading
        stop();
        async.elapse(Duration.zero); // checked after the current event
        expect(backend.cancelled, ['item2']);
        async.elapse(const Duration(milliseconds: 150));
        expect(
          c.read(item),
          isA<AsyncData<String>>().having((d) => d.value, 'value', 'item1#1'),
          reason: 'the previous data, not the cancelled run\'s error',
        );
        c.listen(item, (_, _) {});
        async.elapse(const Duration(milliseconds: 150));
        expect(backend.calls, ['item1', 'item2', 'item2']);
        expect(c.read(item).valueOrNull, 'item2#3');
      });
    });

    test('an async dependent that re-runs does not cancel the load it '
        'awaits (it watches it again after its awaits)', () {
      // Found by the dogfood app: refreshing the feed restarted every item.
      fake((async, c) {
        final trigger = state((ref) => 0);
        final todos = query((ref) => backend.get('todos', ref.cancelSignal));
        final shown = asyncDerived((ref) async {
          final n = ref.watch(trigger);
          await Future<void>.delayed(Duration.zero);
          return '${await ref.watch(todos.future)} $n';
        });
        c.listen(shown, (_, _) {});
        async.elapse(const Duration(milliseconds: 50)); // todos is loading
        c.set(trigger.to(1));
        async.elapse(const Duration(milliseconds: 150));
        expect(backend.cancelled, isEmpty);
        expect(backend.calls, ['todos']);
        expect(c.read(shown).valueOrNull, 'todos#1 1');
      });
    });

    test('a re-run that awaits something slow before watching keyed '
        'queries again keeps them: no cancel, no release, no new request', () {
      // The dogfood shape: the feed awaits its ids (a request) and only then
      // watches its items again.
      fake((async, c) {
        final ids = query((ref) => backend.get('ids', ref.cancelSignal));
        final item = family(
          (int id) => query((ref) => backend.get('item$id', ref.cancelSignal)),
        );
        final feed = asyncDerived((ref) async {
          await ref.watch(ids.future);
          return Future.wait([
            for (var i = 0; i < 3; i++) ref.watch(item(i).future),
          ]);
        });
        c.listen(feed, (_, _) {});
        async.elapse(const Duration(seconds: 1));
        expect(backend.calls, ['ids', 'item0', 'item1', 'item2']);
        backend.calls.clear();
        c.refresh(ids); // the feed re-runs and waits 100 ms for the ids
        async.elapse(const Duration(seconds: 1));
        expect(backend.calls, ['ids'], reason: 'the items stayed watched');
        expect(backend.cancelled, isEmpty);
        expect(c.read(feed).valueOrNull, hasLength(3));
      });
    });

    test('a load someone awaits is not cancelled when its watchers leave', () {
      fake((async, c) {
        final todos = query((ref) => backend.get('todos', ref.cancelSignal));
        final stop = c.listen(todos, (_, _) {});
        String? result;
        unawaited(c.read(todos.future).then((v) => result = v));
        stop();
        async.elapse(const Duration(milliseconds: 150));
        expect(backend.cancelled, isEmpty);
        expect(result, 'todos#1');
      });
    });

    test('a run started otherwise replaces a pending retry', () {
      fake((async, c) {
        backend.failures.add(const FormatException('x'));
        final id = state((ref) => 1);
        final item = query(
          (ref) => backend.get('item${ref.watch(id)}', ref.cancelSignal),
          staleTime: const Duration(minutes: 1),
        );
        final stop = c.listen(item, (_, _) {});
        async.elapse(const Duration(milliseconds: 150)); // failed, waits 200 ms
        stop();
        async.elapse(const Duration(seconds: 1)); // the retry is due
        c.set(id.to(2));
        async.elapse(const Duration(seconds: 1));
        final before = List.of(backend.calls);
        expect(before, ['item1'], reason: 'unwatched: no request (INV-67)');
        c.listen(item, (_, _) {});
        async.elapse(const Duration(seconds: 1));
        expect(backend.calls, [
          ...before,
          'item2',
        ], reason: 'no stale retry on watch, the new input once');
        expect(c.read(item).valueOrNull, startsWith('item2'));
      });
    });

    test('a dependency change during the retry wait starts over, without '
        'retrying the superseded run', () {
      fake((async, c) {
        backend.failures.add(const FormatException('x'));
        final id = state((ref) => 1);
        final item = query(
          (ref) => backend.get('item${ref.watch(id)}', ref.cancelSignal),
        );
        c.listen(item, (_, _) {});
        async.elapse(const Duration(milliseconds: 150)); // failed, waits 200 ms
        c.set(id.to(2));
        async.elapse(const Duration(seconds: 2));
        expect(backend.calls, ['item1', 'item2']);
        expect(c.read(item).valueOrNull, 'item2#2');
      });
    });
  });

  group('cache time (keyed)', () {
    test('an unwatched key is kept for cacheTime, then released', () {
      fake((async, c) {
        final item = family(
          (int id) => query(
            (ref) => backend.get('item$id', ref.cancelSignal),
            staleTime: const Duration(minutes: 10),
            cacheTime: const Duration(minutes: 5),
          ),
        );
        var stop = c.listen(item(1), (_, _) {});
        async.elapse(const Duration(milliseconds: 150));
        stop();
        async.elapse(const Duration(minutes: 2));
        stop = c.listen(item(1), (_, _) {});
        expect(c.read(item(1)).valueOrNull, 'item1#1', reason: 'kept');
        async.elapse(const Duration(milliseconds: 150));
        expect(backend.calls, ['item1'], reason: 'fresh: not fetched again');
        stop();
        async.elapse(const Duration(minutes: 6)); // past cacheTime: released
        c.listen(item(1), (_, _) {});
        expect(c.read(item(1)).valueOrNull, isNull, reason: 'built again');
        async.elapse(const Duration(milliseconds: 150));
        expect(backend.calls, ['item1', 'item1']);
      });
    });
  });

  group('invalidate', () {
    test('a watched query reloads at once, an unwatched one when watched', () {
      fake((async, c) {
        final todos = query(
          (ref) => backend.get('todos', ref.cancelSignal),
          staleTime: const Duration(hours: 1),
        );
        final done = query(
          (ref) => backend.get('done', ref.cancelSignal),
          staleTime: const Duration(hours: 1),
        );
        c.listen(todos, (_, _) {});
        var stop = c.listen(done, (_, _) {});
        async.elapse(const Duration(milliseconds: 150));
        stop();
        c
          ..invalidate(todos)
          ..invalidate(done);
        async.elapse(const Duration(milliseconds: 150));
        expect(backend.calls, ['todos', 'done', 'todos']);
        stop = c.listen(done, (_, _) {});
        async.elapse(const Duration(milliseconds: 150));
        expect(backend.calls, ['todos', 'done', 'todos', 'done']);
      });
    });

    test('invalidating a family reloads every watched key', () {
      fake((async, c) {
        final item = family(
          (int id) => query(
            (ref) => backend.get('item$id', ref.cancelSignal),
            staleTime: const Duration(hours: 1),
          ),
        );
        for (final id in [1, 2, 3]) {
          c.listen(item(id), (_, _) {});
        }
        async.elapse(const Duration(milliseconds: 150));
        backend.calls.clear();
        c.invalidate(item);
        async.elapse(const Duration(milliseconds: 150));
        expect(backend.calls..sort(), ['item1', 'item2', 'item3']);
      });
    });

    test('invalidating a family, or becoming visible, reloads the keys '
        'together: what depends on all of them runs once', () {
      // With the synchronous scheduler: each reload would otherwise re-run
      // the dependent at once.
      FakeAsync().run((async) {
        final c = OrvoContainer(clock: () => start.add(async.elapsed));
        addTearDown(c.dispose);
        final item = family(
          (int id) => query((ref) => backend.get('$id', ref.cancelSignal)),
        );
        var runs = 0;
        final all = asyncDerived((ref) async {
          runs++;
          return Future.wait([
            for (var i = 0; i < 5; i++) ref.watch(item(i).future),
          ]);
        });
        c.listen(all, (_, _) {});
        async.elapse(const Duration(seconds: 1));
        runs = 0;
        c.invalidate(item);
        async.elapse(const Duration(seconds: 1));
        expect(backend.calls, hasLength(10));
        expect(runs, 1, reason: 'one run for five invalidated keys');
        runs = 0;
        c.lifecycle.handle(RawLifecycleState.hidden);
        c.lifecycle.handle(RawLifecycleState.resumed);
        async.elapse(const Duration(seconds: 1));
        expect(backend.calls, hasLength(15));
        expect(runs, 1, reason: 'one run for five stale keys on visible');
        c.set(online.to(false));
        async.elapse(const Duration(seconds: 1));
        runs = 0;
        c.set(online.to(true));
        async.elapse(const Duration(seconds: 1));
        expect(backend.calls, hasLength(20));
        expect(runs, 1, reason: 'one run for five stale keys on reconnect');
      });
    });

    test('an action invalidates what it changed', () {
      fake((async, c) {
        final todos = query(
          (ref) => backend.get('todos', ref.cancelSignal),
          staleTime: const Duration(hours: 1),
        );
        final addTodo = action((ref, String text) async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          ref.invalidate(todos);
        });
        c.listen(todos, (_, _) {});
        async.elapse(const Duration(milliseconds: 150));
        c.run(addTodo, 'milk');
        async.elapse(const Duration(milliseconds: 250));
        expect(backend.calls, ['todos', 'todos']);
      });
    });
  });

  test('a thousand readers share one request (INV-35)', () {
    fake((async, c) {
      final item = family(
        (int id) => query((ref) => backend.get('item$id', ref.cancelSignal)),
      );
      for (var i = 0; i < 1000; i++) {
        c.listen(item(7), (_, _) {});
      }
      async.elapse(const Duration(milliseconds: 150));
      expect(backend.calls, ['item7']);
    });
  });

  group('reading the future (2026-12-03)', () {
    test('a future read right after refresh is the new load', () {
      fake((async, c) {
        final todos = query((ref) => backend.get('todos', ref.cancelSignal));
        c.listen(todos, (_, _) {});
        async.elapse(const Duration(milliseconds: 150));
        c.refresh(todos);
        String? result;
        c.read(todos.future).then((value) => result = value);
        async.elapse(const Duration(milliseconds: 150));
        expect(result, 'todos#2');
      });
    });

    test('reading the future of a failed query loads it again', () {
      fake((async, c) {
        final todos = query(
          (ref) => backend.get('todos', ref.cancelSignal),
          retry: RetryPolicy.none,
        );
        backend.failures.add(StateError('down'));
        c.read(todos.future).ignore();
        async.elapse(const Duration(milliseconds: 150));
        expect(c.read(todos), isA<AsyncError<String>>());
        String? result;
        c.read(todos.future).then((value) => result = value);
        async.elapse(const Duration(milliseconds: 150));
        expect(result, 'todos#2');
        expect(backend.calls, ['todos', 'todos']);
      });
    });

    test(
      'reading the future of fresh or stale data loads nothing (INV-36)',
      () {
        fake((async, c) {
          final todos = query(
            (ref) => backend.get('todos', ref.cancelSignal),
            staleTime: const Duration(seconds: 1),
          );
          c.listen(todos, (_, _) {});
          async.elapse(const Duration(milliseconds: 150));
          c.read(todos.future).ignore();
          async.elapse(const Duration(seconds: 5)); // stale now
          c.read(todos.future).ignore();
          async.elapse(const Duration(milliseconds: 150));
          expect(backend.calls, ['todos']);
        });
      },
    );

    test('reading the future of an invalidated, unwatched query loads it', () {
      fake((async, c) {
        final todos = query((ref) => backend.get('todos', ref.cancelSignal));
        final stop = c.listen(todos, (_, _) {});
        async.elapse(const Duration(milliseconds: 150));
        stop();
        c.invalidate(todos);
        async.elapse(const Duration(milliseconds: 150));
        expect(backend.calls, ['todos'], reason: 'unwatched: not on its own');
        String? result;
        c.read(todos.future).then((value) => result = value);
        async.elapse(const Duration(milliseconds: 150));
        expect(result, 'todos#2');
      });
    });
  });
}

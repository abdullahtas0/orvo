// ADR-0037: reset, attempt, task/trigger, refresh on Ref. Scenario tests,
// and property tests for INV-56 (attempt and runOrThrow agree) and INV-57
// (after reset the state is idle and older runs are not applied).
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:test/test.dart';

import '../support/property.dart';

final DateTime t0 = DateTime.utc(2026, 12, 4);

void main() {
  late OrvoContainer c;
  setUp(() => c = OrvoContainer(clock: () => t0));
  tearDown(() => c.dispose());

  group('reset', () {
    test('puts a finished action back to idle', () async {
      final cancel = action((ref, String id) async => id, name: 'cancel');
      await c.run(cancel, 'a');
      expect(c.read(cancel), isA<AsyncData<String>>());
      c.reset(cancel);
      expect(c.read(cancel), const AsyncIdle<String>());
    });

    test('clears an error', () async {
      final signIn = action<String, void>((ref, _) async {
        throw StateError('wrong password');
      });
      await c.run(signIn, 'x');
      expect(c.read(signIn).error, isA<StateError>());
      c.reset(signIn);
      expect(c.read(signIn), const AsyncIdle<void>());
    });

    test('a run in progress keeps going for its caller, but its result is '
        'not applied', () async {
      final done = Completer<int>();
      final slow = action((ref, int _) => done.future, name: 'slow');
      final result = c.run(slow, 0);
      expect(c.read(slow).isLoading, isTrue);
      c.reset(slow);
      expect(c.read(slow), const AsyncIdle<int>());
      done.complete(7);
      expect(await result, 7);
      expect(c.read(slow), const AsyncIdle<int>());
    });

    test('a later run shows again', () async {
      final add = action((ref, int x) async => x + 1);
      await c.run(add, 1);
      c.reset(add);
      await c.run(add, 2);
      expect(c.read(add).valueOrNull, 3);
    });

    test('from a scope, resets the shared action for everyone', () async {
      final shared = action((ref, int x) async => x);
      final scope = c.scope();
      await scope.run(shared, 1);
      expect(c.read(shared).valueOrNull, 1);
      scope.reset(shared);
      expect(c.read(shared), const AsyncIdle<int>());
    });

    test('watchers are notified', () async {
      final add = action((ref, int x) async => x);
      await c.run(add, 1);
      final seen = <AsyncValue<int>>[];
      c.listen(add, (_, next) => seen.add(next));
      c.reset(add);
      expect(seen, [const AsyncIdle<int>()]);
    });
  });

  group('attempt', () {
    test('done, with the value', () async {
      final double = action((ref, int x) async => x * 2);
      expect(await c.attempt(double, 21), const ActionDone<int>(42));
    });

    test('failed, with the error; the error is in the state too', () async {
      final fail = action<int, int>((ref, _) async => throw StateError('no'));
      final result = await c.attempt(fail, 1);
      expect(
        result,
        isA<ActionFailed<int>>().having((r) => r.error, 'error', isStateError),
      );
      expect(c.read(fail).error, isStateError);
    });

    test('a dropped double tap is skipped, not failed', () async {
      final done = Completer<void>();
      final end = action(
        (ref, int _) => done.future,
        concurrency: Concurrency.drop,
      );
      final first = c.attempt(end, 1);
      final second = await c.attempt(end, 2);
      expect(second, const ActionSkipped<void>(ActionCancelReason.dropped));
      done.complete();
      expect(await first, isA<ActionDone<void>>());
    });

    test('superseded and debounced calls are skipped', () async {
      final restart = action((ref, int x) async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return x;
      }, concurrency: Concurrency.restart);
      final a = c.attempt(restart, 1);
      final b = c.attempt(restart, 2);
      expect(await a, const ActionSkipped<int>(ActionCancelReason.superseded));
      expect(await b, const ActionDone<int>(2));

      final debounced = action(
        (ref, int x) async => x,
        concurrency: const Concurrency.debounce(Duration(milliseconds: 5)),
      );
      final d1 = c.attempt(debounced, 1);
      final d2 = c.attempt(debounced, 2);
      expect(await d1, const ActionSkipped<int>(ActionCancelReason.debounced));
      expect(await d2, const ActionDone<int>(2));
    });

    test('after dispose: skipped, never throws', () async {
      final a = action((ref, int x) async => x);
      final other = OrvoContainer()..dispose();
      expect(
        await other.attempt(a, 1),
        const ActionSkipped<int>(ActionCancelReason.disposed),
      );
    });

    test('a void action that completes is done, not skipped', () async {
      final clear = task((ref) async {});
      expect(await c.attempt(clear, null), isA<ActionDone<void>>());
    });
  });

  group('task and trigger', () {
    test('runs without an argument; its state is watchable', () async {
      final signedIn = state((ref) => true);
      final signOut = task((ref) async {
        ref.set(signedIn.to(false));
        return 'bye';
      }, name: 'signOut');
      expect(c.read(signOut), const AsyncIdle<String>());
      expect(await c.trigger(signOut), 'bye');
      expect(c.read(signedIn), isFalse);
      expect(c.read(signOut).valueOrNull, 'bye');
      expect(await c.run(signOut, null), 'bye');
    });

    test('triggerOrThrow throws the failure', () async {
      final retry = task<int>((ref) async => throw StateError('offline'));
      expect(await c.trigger(retry), isNull);
      await expectLater(c.triggerOrThrow(retry), throwsStateError);
    });

    test('gets a cancel signal and honors concurrency', () async {
      CancelSignal? first;
      final load = task((ref) async {
        first ??= ref.cancelSignal;
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }, concurrency: Concurrency.restart);
      unawaited(c.trigger(load));
      await c.trigger(load);
      expect(first!.isCancelled, isTrue);
    });

    test(
      'attemptTrigger: done, failed, dropped, disposed (issue #58)',
      () async {
        final restore = task((ref) async => 'premium');
        expect(
          await c.attemptTrigger(restore),
          const ActionDone<String>('premium'),
        );

        final broken = task<int>((ref) async => throw StateError('offline'));
        final failed = await c.attemptTrigger(broken);
        expect(failed, isA<ActionFailed<int>>());
        expect((failed as ActionFailed<int>).error, isA<StateError>());

        final done = Completer<void>();
        final once = task((ref) => done.future, concurrency: Concurrency.drop);
        final first = c.attemptTrigger(once);
        expect(
          await c.attemptTrigger(once),
          const ActionSkipped<void>(ActionCancelReason.dropped),
        );
        done.complete();
        expect(await first, isA<ActionDone<void>>());

        final other = OrvoContainer()..dispose();
        expect(
          await other.attemptTrigger(restore),
          const ActionSkipped<String>(ActionCancelReason.disposed),
        );
      },
    );

    test('INV-56: attemptTrigger agrees with attempt(task, null)', () async {
      final ping = task((ref) async => 1);
      expect(await c.attemptTrigger(ping), await c.attempt(ping, null));
    });

    test('can be overridden', () async {
      final ping = task((ref) async => 'real');
      final test = OrvoContainer(
        overrides: [ping.overrideWith((ref, _) async => 'fake')],
      );
      addTearDown(test.dispose);
      expect(await test.trigger(ping), 'fake');
    });
  });

  group('refresh', () {
    test('completes with the new data', () async {
      var n = 0;
      final count = asyncDerived((ref) async => ++n);
      expect(await c.read(count.future), 1);
      expect(await c.refresh(count), isA<AsyncData<int>>());
      expect(c.read(count).valueOrNull, 2);
    });

    test('completes with the error instead of throwing', () async {
      var fail = false;
      final load = asyncDerived((ref) async {
        if (fail) throw StateError('down');
        return 1;
      });
      await c.read(load.future);
      fail = true;
      final value = await c.refresh(load);
      expect(value, isA<AsyncError<int>>());
      expect(value.valueOrNull, 1); // previous data kept
    });

    test('an unawaited failing refresh reports nothing to the zone', () async {
      final errors = <Object>[];
      await runZonedGuarded(() async {
        final load = asyncDerived<int>((ref) async => throw StateError('x'));
        final container = OrvoContainer();
        unawaited(container.refresh(load));
        await Future<void>.delayed(const Duration(milliseconds: 5));
        container.dispose();
      }, (e, _) => errors.add(e));
      expect(errors, isEmpty);
    });

    test('works through any ref: a widget, an action', () async {
      var n = 0;
      final count = asyncDerived((ref) async => ++n);
      await c.read(count.future);
      final pull = task((ref) => ref.refresh(count));
      final value = await c.trigger(pull);
      expect(value?.valueOrNull, 2);
    });

    test('runs an unwatched node, too', () async {
      var n = 0;
      final count = asyncDerived((ref) async => ++n);
      final value = await c.refresh(count);
      expect(value.valueOrNull, 1);
    });
  });

  group('invalidate', () {
    test('is available from core.dart for a plain asyncDerived', () async {
      var n = 0;
      final count = asyncDerived((ref) async => ++n);
      c.listen(count, (_, _) {});
      await c.read(count.future);
      c.invalidate(count);
      await c.read(count.future);
      expect(c.read(count).valueOrNull, 2);
    });
  });

  property('INV-56: attempt and runOrThrow tell the same outcome', (
    random,
    describe,
  ) {
    FakeAsync().run((async) {
      // Two containers fed the same calls; one is asked with attempt, the
      // other with runOrThrow. Each call fails, succeeds, or is cut short by
      // the policy; both must report the same thing.
      final policies = [
        Concurrency.concurrent,
        Concurrency.drop,
        Concurrency.restart,
        Concurrency.queue,
        const Concurrency.debounce(Duration(milliseconds: 3)),
      ];
      final policy = policies[random.nextInt(policies.length)];
      final a = OrvoContainer(), b = OrvoContainer();
      final work = action((ref, int x) async {
        await Future<void>.delayed(Duration(milliseconds: x % 7));
        if (x.isOdd) throw StateError('odd $x');
        return x;
      }, concurrency: policy);
      final fromAttempt = <int, String>{};
      final fromThrow = <int, String>{};
      final calls = <String>[];
      for (var i = 0; i < 12; i++) {
        final x = random.nextInt(20);
        calls.add('$x');
        a.attempt(work, x).then((r) {
          fromAttempt[i] = switch (r) {
            ActionDone(:final value) => 'done $value',
            ActionFailed(:final error) => 'failed $error',
            ActionSkipped(:final reason) => 'skipped ${reason.name}',
          };
        });
        b
            .runOrThrow(work, x)
            .then(
              (v) => fromThrow[i] = 'done $v',
              onError: (Object e) => fromThrow[i] = e is ActionCancelled
                  ? 'skipped ${e.reason.name}'
                  : 'failed $e',
            );
        if (random.nextBool()) {
          async.elapse(Duration(milliseconds: random.nextInt(8)));
        }
      }
      if (random.nextInt(4) == 0) {
        a.dispose();
        b.dispose();
      }
      async.elapse(const Duration(seconds: 1));
      describe('$policy, calls $calls');
      expect(fromAttempt, hasLength(12));
      expect(fromAttempt, fromThrow);
      a.dispose();
      b.dispose();
    });
  });

  property('INV-57: after reset, idle until a new run; older runs are not '
      'applied', (random, describe) {
    FakeAsync().run((async) {
      final policies = [
        Concurrency.concurrent,
        Concurrency.drop,
        Concurrency.restart,
        Concurrency.queue,
      ];
      final policy = policies[random.nextInt(policies.length)];
      final container = OrvoContainer();
      final work = action((ref, int x) async {
        await Future<void>.delayed(Duration(milliseconds: 1 + x % 5));
        if (x % 3 == 0) throw StateError('$x');
        return x;
      }, concurrency: policy);
      // Calls started after the latest reset (by start order).
      final steps = <String>[];
      var startedSinceReset = false;
      for (var i = 0; i < 25; i++) {
        switch (random.nextInt(3)) {
          case 0:
            final x = random.nextInt(30);
            steps.add('run $x');
            container.run(work, x);
            // Queued and dropped calls may not start a run now; a run
            // that starts shows loading at once.
            if (container.read(work).isLoading) startedSinceReset = true;
          case 1:
            steps.add('reset');
            container.reset(work);
            startedSinceReset = false;
            expect(container.read(work), const AsyncIdle<int>());
          default:
            final ms = random.nextInt(6);
            steps.add('wait $ms');
            async.elapse(Duration(milliseconds: ms));
            // Queued calls start later: they count as new runs.
            if (container.read(work) is! AsyncIdle<int>) {
              startedSinceReset = true;
            }
        }
        describe(steps.join(', '));
        if (!startedSinceReset) {
          expect(container.read(work), const AsyncIdle<int>());
        }
      }
      container.dispose();
    });
  });
}

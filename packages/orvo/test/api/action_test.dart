// Actions and their concurrency policies (Phase 0.x P4, ADR-0010).
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:test/test.dart';

Future<void> settle() => Future<void>.delayed(Duration.zero);

final DateTime t0 = DateTime.utc(2026, 12, 1);

void main() {
  late OrvoContainer container;
  setUp(() => container = OrvoContainer(clock: () => t0));
  tearDown(() => container.dispose());

  group('basics', () {
    test(
      'idle until run, then loading, then data; run returns the result',
      () async {
        final double = action((ref, int x) async => x * 2, name: 'double');
        expect(container.read(double), const AsyncIdle<int>());
        final future = container.run(double, 21);
        expect(container.read(double).isLoading, isTrue);
        expect(await future, 42);
        expect(container.read(double).valueOrNull, 42);
      },
    );

    test('a failure: run completes with null and the error is in the state, '
        'runOrThrow throws it', () async {
      final fail = action<int, int>((ref, x) async {
        throw StateError('boom $x');
      });
      expect(await container.run(fail, 1), isNull);
      expect(container.read(fail).error, isA<StateError>());
      await expectLater(container.runOrThrow(fail, 2), throwsStateError);
    });

    test('actions can write state', () async {
      final counter = state((ref) => 0);
      final add = action((ref, int by) => ref.update(counter, (c) => c + by));
      await container.run(add, 5);
      expect(container.read(counter), 5);
    });

    test('OV009: running an action inside a derived computation throws', () {
      final noop = action((ref, int _) {}, name: 'noop');
      final impure = derived((ref) {
        ref.run(noop, 0);
        return 0;
      }, name: 'impure');
      expect(
        () => container.read(impure),
        throwsA(
          isA<ActionDuringComputeError>()
              .having((e) => e.code, 'code', 'OV009')
              .having((e) => e.action, 'action', 'noop'),
        ),
      );
    });

    test('an action body never becomes a dependency of its caller', () {
      final counter = state((ref) => 0);
      final readIt = action((ref, int _) => ref.watch(counter));
      var effectRuns = 0;
      container.graph.effect(() {
        effectRuns++;
        container.run(readIt, 0);
      });
      container.set(counter.to(1));
      expect(effectRuns, 1, reason: 'the read inside the action is untracked');
    });
  });

  group('concurrent', () {
    test('every call runs; the state shows the latest started call', () async {
      final gates = <int, Completer<int>>{};
      final load = action(
        (ref, int id) => (gates[id] = Completer<int>()).future,
      );
      final first = container.run(load, 1);
      final second = container.run(load, 2);
      gates[2]!.complete(20);
      await settle();
      gates[1]!.complete(10); // older call finishes last
      expect(await first, 10);
      expect(await second, 20);
      expect(container.read(load).valueOrNull, 20);
    });
  });

  group('drop', () {
    test('a call while running is ignored', () async {
      final gate = Completer<int>();
      final submit = action(
        (ref, int x) => gate.future,
        concurrency: Concurrency.drop,
        name: 'submit',
      );
      final first = container.run(submit, 1);
      expect(await container.run(submit, 2), isNull);
      await expectLater(
        container.runOrThrow(submit, 3),
        throwsA(
          isA<ActionCancelled>()
              .having((e) => e.reason, 'reason', ActionCancelReason.dropped)
              .having((e) => e.code, 'code', 'OV008'),
        ),
      );
      gate.complete(1);
      expect(await first, 1);
      expect(await container.run(submit, 4), 1, reason: 'idle again: runs');
    });
  });

  group('restart', () {
    test(
      'a new call cancels the running one, whose result is ignored',
      () async {
        final gates = <int, Completer<String>>{};
        final signals = <int, CancelSignal>{};
        final search = action(
          (ref, int query) {
            signals[query] = ref.cancelSignal;
            return (gates[query] = Completer<String>()).future;
          },
          concurrency: Concurrency.restart,
          name: 'search',
        );

        final first = container.runOrThrow(search, 1);
        final second = container.run(search, 2);
        expect(signals[1]!.isCancelled, isTrue);
        gates[1]!.complete('stale');
        gates[2]!.complete('fresh');
        await expectLater(
          first,
          throwsA(
            isA<ActionCancelled>().having(
              (e) => e.reason,
              'reason',
              ActionCancelReason.superseded,
            ),
          ),
        );
        expect(await second, 'fresh');
        expect(container.read(search).valueOrNull, 'fresh');
      },
    );

    test('a superseded run that never finishes does not leave its caller '
        'waiting', () async {
      final work = action(
        (ref, int id) => id == 1 ? Completer<int>().future : Future.value(id),
        concurrency: Concurrency.restart,
      );
      final first = container.run(work, 1); // never completes on its own
      final second = container.run(work, 2);
      expect(await first, isNull);
      expect(await second, 2);
    });

    test(
      'cooperative work stops when superseded (polling isCancelled)',
      () async {
        var stepsOfFirstRun = 0;
        final work = action((ref, int id) async {
          for (var step = 0; step < 1000; step++) {
            if (ref.cancelSignal.isCancelled) return -1;
            if (id == 1) stepsOfFirstRun++;
            await Future<void>.delayed(Duration.zero);
          }
          return id;
        }, concurrency: Concurrency.restart);

        final first = container.run(work, 1);
        await settle();
        await settle();
        final second = container.run(work, 2);
        expect(await first, isNull);
        expect(await second, 2);
        expect(stepsOfFirstRun, lessThan(10), reason: 'stopped early');
      },
    );
  });

  group('cancel signal push callbacks', () {
    test(
      'onCancel aborts in-flight I/O immediately; bloc\'s Emitter only '
      'offers polling (isDone), no callback (bloc 9.2 emitter.dart)',
      () async {
        // An I/O operation that only stops when aborted, like an HTTP request
        // with an abort hook.
        var aborted = false;
        Future<String> fakeRequest(CancelSignal signal) {
          final response = Completer<String>();
          signal.onCancel(() {
            aborted = true;
            response.completeError(StateError('aborted'));
          });
          return response.future;
        }

        final fetch = action(
          (ref, int id) => fakeRequest(ref.cancelSignal),
          concurrency: Concurrency.restart,
        );
        final first = container.run(fetch, 1);
        unawaited(container.run(fetch, 2));
        expect(aborted, isTrue, reason: 'aborted at the moment of superseding');
        expect(await first, isNull);
      },
    );
  });

  group('queue', () {
    test('calls run one after another, in order', () async {
      final log = <String>[];
      final gates = <int, Completer<void>>{};
      final write = action((ref, int id) async {
        log.add('start $id');
        await (gates[id] = Completer<void>()).future;
        log.add('end $id');
        return id;
      }, concurrency: Concurrency.queue);

      final results = [
        container.run(write, 1),
        container.run(write, 2),
        container.run(write, 3),
      ];
      await settle();
      expect(log, ['start 1']);
      gates[1]!.complete();
      await settle();
      expect(log, ['start 1', 'end 1', 'start 2']);
      gates[2]!.complete();
      await settle();
      gates[3]!.complete();
      expect(await Future.wait(results), [1, 2, 3]);
      expect(log, ['start 1', 'end 1', 'start 2', 'end 2', 'start 3', 'end 3']);
    });
  });

  group('debounce', () {
    test('only the last call within the quiet period runs', () {
      fakeAsync((async) {
        final c = OrvoContainer(clock: () => t0);
        final runs = <String>[];
        final save = action(
          (ref, String text) {
            runs.add(text);
            return text.length;
          },
          concurrency: const Concurrency.debounce(Duration(milliseconds: 300)),
          name: 'save',
        );
        final results = <int?>[];
        Object? firstError;
        c.runOrThrow(save, 'h').catchError((Object e) {
          firstError = e;
          return 0;
        });
        async.elapse(const Duration(milliseconds: 100));
        c.run(save, 'he').then(results.add);
        async.elapse(const Duration(milliseconds: 100));
        c.run(save, 'hello').then(results.add);
        async.elapse(const Duration(milliseconds: 299));
        expect(runs, isEmpty, reason: 'still within the quiet period');
        async.elapse(const Duration(milliseconds: 1));
        async.flushMicrotasks();
        expect(runs, ['hello']);
        expect(results, [null, 5]);
        expect(
          firstError,
          isA<ActionCancelled>().having(
            (e) => e.reason,
            'reason',
            ActionCancelReason.debounced,
          ),
        );
        c.dispose();
      });
    });
  });

  group('dispose', () {
    test('cancels running and pending calls; later calls do not run', () {
      fakeAsync((async) {
        final c = OrvoContainer();
        final signals = <CancelSignal>[];
        final slow = action((ref, int _) {
          signals.add(ref.cancelSignal);
          return Completer<int>().future;
        });
        final debounced = action(
          (ref, int x) => x,
          concurrency: const Concurrency.debounce(Duration(seconds: 1)),
        );
        final results = <int?>[];
        c.run(slow, 0).then(results.add);
        c.run(debounced, 1).then(results.add);
        async.flushMicrotasks();
        c.dispose();
        async.elapse(const Duration(seconds: 2));
        expect(signals.single.isCancelled, isTrue);
        expect(results, [null, null]);
      });
    });
  });
}

// Scheduler behavior that does not need Flutter: synchronous and microtask
// flushing, error isolation, and recovery after failures.
import 'dart:async';

import 'package:orvo/src/core/errors.dart';
import 'package:orvo/src/core/graph.dart';
import 'package:orvo/src/core/scheduler.dart';
import 'package:test/test.dart';

/// Lets queued microtasks run.
Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('MicrotaskScheduler', () {
    test('INV-11: writes in one turn are flushed together, once', () async {
      final graph = Graph(scheduler: const MicrotaskScheduler());
      final a = graph.source(0);
      final seen = <int>[];
      graph.effect(() => seen.add(a.value));

      a.value = 1;
      a.value = 2;
      a.value = 3;
      expect(seen, [0], reason: 'effects wait for the microtask');
      expect(a.value, 3, reason: 'reads are current before the flush');

      await settle();
      expect(seen, [0, 3]);
    });

    test('reads through derived nodes are current before the flush', () {
      final graph = Graph(scheduler: const MicrotaskScheduler());
      final a = graph.source(1);
      final doubled = graph.derived(() => a.value * 2);
      graph.effect(() => doubled.value);
      a.value = 5;
      expect(doubled.value, 10);
    });

    test('INV-20: an effect disposed before the flush does not run', () async {
      final graph = Graph(scheduler: const MicrotaskScheduler());
      final a = graph.source(0);
      final effect = graph.effect(() => a.value);
      a.value = 1;
      effect.dispose();
      await settle();
      expect(effect.runCount, 1);
    });

    test('INV-13: a failing flush does not block later flushes '
        '(riverpod #4808 scenario)', () async {
      final graph = Graph(scheduler: const MicrotaskScheduler());
      final a = graph.source(0);
      final seen = <int>[];
      graph.effect(() {
        if (a.value == 1) throw StateError('boom');
      });
      graph.effect(() => seen.add(a.value));
      final errors = <Object>[];

      await runZonedGuarded(() async {
        a.value = 1;
        await settle();
      }, (error, _) => errors.add(error));
      expect(errors, [isA<StateError>()]);
      expect(seen, [0, 1], reason: 'the other effect still ran');

      a.value = 2;
      await settle();
      expect(seen, [0, 1, 2], reason: 'later writes are still delivered');
    });
  });

  group('error handling', () {
    test('INV-31: several failing effects are all reported (OV005)', () {
      final graph = Graph();
      final a = graph.source(0);
      graph
        ..effect(() {
          if (a.value == 1) throw StateError('first');
        })
        ..effect(() {
          if (a.value == 1) throw ArgumentError('second');
        });
      expect(
        () => a.value = 1,
        throwsA(
          isA<EffectErrors>().having((e) => e.code, 'code', 'OV005').having(
            (e) => e.errors.map((x) => x.$1),
            'errors',
            [isA<StateError>(), isA<ArgumentError>()],
          ),
        ),
      );
    });

    test('INV-13: an effect left after an effect loop can run again', () {
      final graph = Graph();
      final trigger = graph.source(0);
      final counter = graph.source(0);
      var looping = true;
      var armed = false;
      final looper = graph.effect(() {
        trigger.value;
        // Reads the counter before writing it, so every run leaves the effect
        // stale and it re-triggers itself.
        if (armed && looping) counter.value = counter.value + 1;
      });
      armed = true;
      expect(() => trigger.value = 1, throwsA(isA<EffectLoopError>()));

      looping = false;
      final runsBefore = looper.runCount;
      trigger.value = 2;
      expect(looper.runCount, runsBefore + 1, reason: 'not stuck');
    });

    test('INV-13: an effect whose dependency throws during validation is '
        'scheduled again, not stuck', () {
      final graph = Graph();
      final a = graph.source(1, label: 'a');
      final b = graph.derived(() => a.value, label: 'b');
      final c = graph.source(0, label: 'c');
      graph.effect(() {
        b.value;
        c.value;
      });
      b.dispose();

      expect(() => c.value = 1, throwsA(isA<DisposedNodeError>()));
      // If the first failure had left the effect in a non-clean state, this
      // write would not schedule it and nothing would be thrown.
      expect(() => c.value = 2, throwsA(isA<DisposedNodeError>()));
    });
  });

  group('SyncScheduler', () {
    test('is the default and flushes at the end of each write', () {
      final graph = Graph();
      expect(graph.scheduler, isA<SyncScheduler>());
      final a = graph.source(0);
      final seen = <int>[];
      graph.effect(() => seen.add(a.value));
      a.value = 1;
      a.value = 2;
      expect(seen, [0, 1, 2]);
    });
  });
}

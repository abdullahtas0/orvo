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
  group('EffectNode.runIfStale', () {
    test('runs a scheduled effect now; the flush then skips it', () async {
      final graph = Graph(scheduler: const MicrotaskScheduler());
      final a = graph.source(0);
      final seen = <int>[];
      final effect = graph.effect(() => seen.add(a.value));
      a.value = 1;
      effect.runIfStale();
      expect(seen, [0, 1]);
      await settle();
      expect(seen, [0, 1], reason: 'already up to date');
    });

    test('an effect run early and marked again before the flush runs once '
        'more, and no other queued effect is lost (it is never linked '
        'twice)', () async {
      final graph = Graph(scheduler: const MicrotaskScheduler());
      final a = graph.source(0);
      final b = graph.source(0);
      final c = graph.source(0);
      final seen = <String>[];
      final effectA = graph.effect(() => seen.add('a${a.value}'));
      graph
        ..effect(() => seen.add('b${b.value}'))
        ..effect(() => seen.add('c${c.value}'));
      seen.clear();
      a.value = 1; // queue: A
      b.value = 1; // queue: A, B
      effectA.runIfStale();
      a.value = 2; // A is marked again while still linked
      c.value = 1; // queue gains C
      await settle();
      expect(seen, unorderedEquals(['a1', 'a2', 'b1', 'c1']));
      // Everything is still schedulable afterwards.
      seen.clear();
      a.value = 3;
      b.value = 2;
      c.value = 2;
      await settle();
      expect(seen, unorderedEquals(['a3', 'b2', 'c2']));
    });

    test('does nothing when the effect is clean or inside a derived '
        'computation', () {
      final graph = Graph(scheduler: const MicrotaskScheduler());
      final a = graph.source(0);
      var runs = 0;
      late final EffectNode effect;
      effect = graph.effect(() {
        a.value;
        runs++;
      });
      effect.runIfStale();
      expect(runs, 1);
      a.value = 1;
      final derived = graph.derived(() {
        effect.runIfStale();
        return a.value;
      });
      expect(derived.value, 1);
      expect(runs, 1, reason: 'not run inside a computation');
    });
  });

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
      // c is read first: a run that throws keeps what it read before the
      // throw. Disposing b marks the effect dirty (ADR-0024), so the next
      // flush runs it and the read of b throws.
      graph.effect(() {
        c.value;
        b.value;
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

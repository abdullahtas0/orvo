// Scenario tests for the reactive core, one group per invariant.
import 'package:orvo/src/core/errors.dart';
import 'package:orvo/src/core/graph.dart';
import 'package:test/test.dart';

void main() {
  late Graph graph;
  setUp(() => graph = Graph());

  group('INV-01: glitch-free propagation', () {
    test('diamond recomputes the join once and the effect runs once', () {
      final a = graph.source(1, label: 'a');
      final b = graph.derived(() => a.value + 1, label: 'b');
      final c = graph.derived(() => a.value * 10, label: 'c');
      final seen = <(int, int, int)>[];
      final d = graph.derived(() => b.value + c.value, label: 'd');
      graph.effect(() => seen.add((b.value, c.value, d.value)));
      expect(seen, [(2, 10, 12)]);

      a.value = 2;

      expect(seen, [(2, 10, 12), (3, 20, 23)]);
      expect(d.computeCount, 2);
    });

    test('a reader inside a batch never sees a mixed state', () {
      final a = graph.source(1);
      final b = graph.source(1);
      final sum = graph.derived(() => a.value + b.value);
      final seen = <int>[];
      graph.effect(() => seen.add(sum.value));

      graph.batch(() {
        a.value = 10;
        expect(sum.value, 11, reason: 'reads inside a batch are current');
        b.value = 10;
      });

      expect(seen, [2, 20]);
    });
  });

  group('INV-02: lazy and minimal', () {
    test('a derived node does not compute until it is read', () {
      final a = graph.source(1);
      final b = graph.derived(() => a.value * 2);
      expect(b.computeCount, 0);
      a.value = 5;
      expect(b.computeCount, 0);
      expect(b.value, 10);
      expect(b.computeCount, 1);
    });

    test('an unchanged result does not recompute dependents', () {
      final a = graph.source(1);
      final isPositive = graph.derived(() => a.value > 0);
      final label = graph.derived(() => isPositive.value ? 'yes' : 'no');
      final runs = <String>[];
      graph.effect(() => runs.add(label.value));

      a.value = 2; // isPositive stays true.

      expect(isPositive.computeCount, 2);
      expect(label.computeCount, 1);
      expect(runs, ['yes']);
    });

    test('writing an equal value does nothing', () {
      final a = graph.source(1);
      final effect = graph.effect(() => a.value);
      final versionBefore = a.version;
      a.value = 1;
      expect(a.version, versionBefore);
      expect(effect.runCount, 1);
    });

    test('an unobserved node re-validates instead of recomputing', () {
      final a = graph.source(1);
      final unrelated = graph.source(0);
      final b = graph.derived(() => a.value * 2);
      expect(b.value, 2);
      unrelated.value = 1;
      expect(b.value, 2);
      expect(b.computeCount, 1);
    });
  });

  group('INV-03: dynamic dependencies', () {
    test('a branch that is no longer read is no longer a dependency', () {
      final useLeft = graph.source(true, label: 'useLeft');
      final left = graph.source(1, label: 'left');
      final right = graph.source(2, label: 'right');
      final picked = graph.derived(
        () => useLeft.value ? left.value : right.value,
        label: 'picked',
      );
      final runs = <int>[];
      graph.effect(() => runs.add(picked.value));
      expect(picked.dependencies, [useLeft, left]);
      expect(right.observerCount, 0);

      useLeft.value = false;
      expect(picked.dependencies, [useLeft, right]);
      expect(left.observerCount, 0);
      expect(right.observerCount, 1);

      left.value = 100; // No longer read: nothing happens.
      expect(runs, [1, 2]);
      expect(picked.computeCount, 2);
    });
  });

  group('INV-04: cycles', () {
    test('a self-reading node throws OV001 with the path', () {
      late DerivedNode<int> self;
      self = graph.derived(() => self.value + 1, label: 'self');
      expect(
        () => self.value,
        throwsA(
          isA<CycleError>().having((e) => e.code, 'code', 'OV001').having(
            (e) => e.path,
            'path',
            ['self', 'self'],
          ),
        ),
      );
    });

    test('a cycle through a branch is reported and the graph recovers', () {
      final closeLoop = graph.source(false, label: 'closeLoop');
      late DerivedNode<int> x;
      final y = graph.derived(
        () => closeLoop.value ? x.value + 1 : 0,
        label: 'y',
      );
      x = graph.derived(() => y.value + 1, label: 'x');
      expect(x.value, 1);

      closeLoop.value = true;
      expect(
        () => x.value,
        throwsA(
          isA<CycleError>().having((e) => e.path, 'path', ['x', 'y', 'x']),
        ),
      );

      // Opening the loop again makes the nodes usable: no stuck state.
      closeLoop.value = false;
      expect(x.value, 1);
      expect(y.value, 0);
    });
  });

  group('INV-05: equality', () {
    test('lists compare by reference by default', () {
      final list = graph.source(<int>[1, 2]);
      final effect = graph.effect(() => list.value);
      list.value = [1, 2];
      expect(effect.runCount, 2, reason: 'a new list instance is a change');
    });

    test('a custom equality can compare by content', () {
      final list = graph.source(
        <int>[1, 2],
        equals: (a, b) =>
            a.length == b.length &&
            [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x),
      );
      final effect = graph.effect(() => list.value);
      list.value = [1, 2];
      expect(effect.runCount, 1);
    });
  });

  group('INV-20: disposed nodes never run', () {
    test('a disposed effect does not run again', () {
      final a = graph.source(1);
      final effect = graph.effect(() => a.value);
      effect.dispose();
      a.value = 2;
      expect(effect.runCount, 1);
      expect(a.observerCount, 0);
    });

    test('an effect disposed inside a batch does not run at flush', () {
      final a = graph.source(1);
      final effect = graph.effect(() => a.value);
      graph.batch(() {
        a.value = 2;
        effect.dispose();
      });
      expect(effect.runCount, 1);
    });

    test('reading or writing a disposed node throws OV002', () {
      final a = graph.source(1, label: 'a');
      final b = graph.derived(() => a.value, label: 'b');
      expect(b.value, 1);
      b.dispose();
      a.dispose();
      expect(
        () => b.value,
        throwsA(
          isA<DisposedNodeError>().having((e) => e.code, 'code', 'OV002'),
        ),
      );
      expect(() => a.value = 2, throwsA(isA<DisposedNodeError>()));
      expect(() => a.value, throwsA(isA<DisposedNodeError>()));
    });
  });

  group('INV-21: no leaks', () {
    test('disposing the last effect releases the whole chain', () {
      final a = graph.source(1);
      final b = graph.derived(() => a.value + 1);
      final c = graph.derived(() => b.value + 1);
      final effect = graph.effect(() => c.value);
      expect([a.observerCount, b.observerCount, c.observerCount], [1, 1, 1]);
      effect.dispose();
      expect([a.observerCount, b.observerCount, c.observerCount], [0, 0, 0]);
      // Still readable and correct after being released.
      a.value = 5;
      expect(c.value, 7);
    });
  });

  group('effects', () {
    test('a batch runs effects once, at the end', () {
      final a = graph.source(1);
      final b = graph.source(1);
      final seen = <int>[];
      graph.effect(() => seen.add(a.value + b.value));
      graph.batch(() {
        a.value = 2;
        graph.batch(() => b.value = 3);
        expect(seen, [2], reason: 'nested batch does not flush early');
      });
      expect(seen, [2, 5]);
    });

    test('an effect may write; the flush settles', () {
      final input = graph.source(1);
      final doubled = graph.source(0);
      graph.effect(() => doubled.value = input.value * 2);
      final seen = <int>[];
      graph.effect(() => seen.add(doubled.value));
      input.value = 5;
      expect(doubled.peek(), 10);
      expect(seen, [2, 10]);
    });

    test('an effect that keeps re-triggering itself throws OV004', () {
      final counter = graph.source(0);
      expect(
        () => graph.effect(() => counter.value = counter.value + 1),
        throwsA(isA<EffectLoopError>().having((e) => e.code, 'code', 'OV004')),
      );
    });

    test('INV-12: a failing effect does not stop the others', () {
      final a = graph.source(1);
      final seen = <int>[];
      graph.effect(() {
        if (a.value == 2) throw StateError('boom');
      });
      graph.effect(() => seen.add(a.value));
      expect(() => a.value = 2, throwsStateError);
      expect(seen, [1, 2]);
      a.value = 3; // The graph keeps working after the error.
      expect(seen, [1, 2, 3]);
    });

    test('untracked reads are not dependencies', () {
      final a = graph.source(1);
      final b = graph.source(1);
      final effect = graph.effect(() {
        a.value;
        graph.untracked(() => b.value);
      });
      b.value = 2;
      expect(effect.runCount, 1);
      expect(effect.dependencies, [a]);
    });
  });

  group('INV-31: errors are kept, not swallowed', () {
    test('a throwing derived node rethrows on every read until fixed', () {
      final a = graph.source(0);
      final inverse = graph.derived(() {
        if (a.value == 0) throw ArgumentError('zero');
        return 1 / a.value;
      });
      expect(() => inverse.value, throwsArgumentError);
      expect(() => inverse.value, throwsArgumentError);
      expect(inverse.computeCount, 1, reason: 'the error is cached');
      a.value = 4;
      expect(inverse.value, 0.25);
    });
  });

  test('OV003: writing a source inside a derived computation throws', () {
    final a = graph.source(1, label: 'a');
    final bad = graph.derived(() {
      a.value = 2;
      return 0;
    }, label: 'bad');
    expect(
      () => bad.value,
      throwsA(
        isA<WriteDuringComputeError>()
            .having((e) => e.code, 'code', 'OV003')
            .having((e) => e.source, 'source', 'a')
            .having((e) => e.computing, 'computing', 'bad'),
      ),
    );
    expect(a.peek(), 1);
  });
}

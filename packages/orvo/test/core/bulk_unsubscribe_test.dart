// Graph.bulkUnsubscribe: observer removals made inside it are applied in one
// pass per node (releasing many keyed nodes that share a dependency was
// quadratic), with the same observable result as removing them one by one.
import 'package:orvo/src/core/graph.dart';
import 'package:test/test.dart';

void main() {
  test('removals inside the block are applied at its end', () {
    final graph = Graph();
    final base = graph.source(1);
    final derived = [
      for (var i = 0; i < 50; i++) graph.derived(() => base.value + i),
    ];
    final effects = [for (final d in derived) graph.effect(() => d.value)];
    expect(base.observerCount, 50);
    graph.bulkUnsubscribe(() {
      for (final e in effects) {
        e.dispose();
      }
      // Liveness is counted at once (ADR-0024); the list removals and the
      // onUnobserved reports wait for the end (next test).
      expect(base.observerCount, 0);
    });
    expect(base.observerCount, 0, reason: 'cascaded through each derived');
    for (final d in derived) {
      expect(d.observerCount, 0);
    }
  });

  test('a node that loses its last observer is reported once, at the end', () {
    final graph = Graph();
    final unobserved = <Node<Object?>>[];
    graph.onUnobserved = unobserved.add;
    final base = graph.source(1);
    final effects = [
      for (var i = 0; i < 3; i++) graph.effect(() => base.value),
    ];
    graph.bulkUnsubscribe(() {
      for (final e in effects) {
        e.dispose();
      }
      expect(unobserved, isEmpty);
    });
    expect(unobserved, [base]);
  });

  test('subscribing again inside the block keeps the subscription', () {
    final graph = Graph();
    final base = graph.source(1);
    final derived = graph.derived(() => base.value * 2);
    final first = graph.effect(() => derived.value);
    late EffectNode second;
    graph.bulkUnsubscribe(() {
      first.dispose();
      second = graph.effect(() => derived.value);
    });
    expect(derived.observerCount, 1);
    expect(base.observerCount, 1);
    final seen = <int>[];
    graph.effect(() => seen.add(derived.value));
    base.value = 5;
    expect(seen.last, 10);
    second.dispose();
  });

  test('values stay correct after a bulk release', () {
    final graph = Graph();
    final base = graph.source(1);
    final keep = graph.derived(() => base.value + 100);
    final seen = <int>[];
    graph.effect(() => seen.add(keep.value));
    final drop = [for (var i = 0; i < 20; i++) graph.effect(() => base.value)];
    graph.bulkUnsubscribe(() {
      for (final e in drop) {
        e.dispose();
      }
    });
    base.value = 2;
    expect(seen, [101, 102]);
    expect(base.observerCount, 1);
  });
}

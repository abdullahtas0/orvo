// Builds a GraphSpec with the real orvo core and checks it against the
// Oracle after every step of a script.
library;

import 'package:orvo/src/core/graph.dart';

import 'graph_gen.dart';
import 'graph_spec.dart';

/// A [GraphSpec] built with the real core, plus an effect on each node in
/// `observed`. Every check failure is recorded in [violations] with context.
final class CoreHarness {
  CoreHarness(this.spec, {required Set<int> observed}) : oracle = Oracle(spec) {
    for (final node in spec.nodes) {
      nodes.add(_build(node));
    }
    for (final id in observed.toList()..sort()) {
      effects[id] = graph.effect(() {
        effectRuns[id] = (effectRuns[id] ?? 0) + 1;
        effectSeen[id] = nodes[id].value;
      }, label: 'effect(n$id)');
    }
  }

  final GraphSpec spec;
  final Oracle oracle;
  final Graph graph = Graph();
  final List<Node<int>> nodes = [];
  final Map<int, EffectNode> effects = {};
  final Map<int, int> effectSeen = {};
  final Map<int, int> effectRuns = {};
  final List<String> violations = [];

  /// Dependency versions seen by the last computation of each derived node.
  final Map<int, List<(int, int)>> _lastInputs = {};

  Node<int> _build(NodeSpec node) {
    switch (node) {
      case SourceSpec(:final id, :final initial):
        return graph.source(initial, label: 'n$id');
      case DerivedSpec(:final id, :final deps, :final op):
        return graph.derived(() {
          final values = [for (final d in deps) nodes[d].value];
          _recordInputs(id, deps);
          return op.apply(values);
        }, label: 'n$id');
      case ConditionalSpec(:final id):
        return graph.derived(() {
          final condition = nodes[node.condition].value;
          final branch = condition.isEven ? node.whenEven : node.whenOdd;
          final result = nodes[branch].value;
          _recordInputs(id, [node.condition, branch]);
          return result;
        }, label: 'n$id');
    }
  }

  /// INV-02: a recomputation is only allowed if a dependency's version
  /// changed since the previous computation.
  void _recordInputs(int id, List<int> deps) {
    final inputs = [for (final d in deps) (d, nodes[d].version)];
    final last = _lastInputs[id];
    if (last != null && _sameInputs(last, inputs)) {
      violations.add('INV-02: n$id recomputed with unchanged inputs $inputs');
    }
    _lastInputs[id] = inputs;
  }

  static bool _sameInputs(List<(int, int)> a, List<(int, int)> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Applies one step to both the core and the oracle, then checks every
  /// invariant this harness knows about.
  void apply(Step step) {
    final before = {for (final id in effects.keys) id: oracle.read(id)};
    final runsBefore = Map.of(effectRuns);

    switch (step) {
      case SetStep(:final sourceId, :final value):
        (nodes[sourceId] as SourceNode<int>).value = value;
        oracle.set(sourceId, value);
      case BatchStep(:final sets):
        graph.batch(() {
          for (final s in sets) {
            (nodes[s.sourceId] as SourceNode<int>).value = s.value;
            oracle.set(s.sourceId, s.value);
          }
        });
      case ReadStep(:final nodeId):
        final actual = nodes[nodeId].value;
        final expected = oracle.read(nodeId);
        if (actual != expected) {
          violations.add('value: n$nodeId is $actual, expected $expected');
        }
    }

    for (final id in effects.keys) {
      final expected = oracle.read(id);
      final runs = (effectRuns[id] ?? 0) - (runsBefore[id] ?? 0);
      final changed = before[id] != expected;
      // INV-01 / INV-11: at most one run per step, and the effect saw the
      // final value, never an intermediate one.
      if (runs > 1) violations.add('INV-01: effect(n$id) ran $runs times');
      if (effectSeen[id] != expected) {
        violations.add(
          'INV-01: effect(n$id) saw ${effectSeen[id]}, expected $expected',
        );
      }
      // INV-02: runs exactly when the observed value changed.
      if (changed && runs == 0) {
        violations.add('effect(n$id) did not run after a change');
      }
      if (!changed && runs > 0) {
        violations.add('INV-02: effect(n$id) ran but n$id did not change');
      }
    }
    checkSubscriptions();
  }

  /// INV-03 and INV-21 bookkeeping: observed derived nodes depend exactly on
  /// what the oracle says they read, and every observer count matches the
  /// computations that actually depend on the node.
  void checkSubscriptions() {
    final expectedObservers = List<int>.filled(nodes.length, 0);
    for (final effect in effects.values) {
      if (effect.isDisposed) continue;
      for (final dep in effect.dependencies) {
        expectedObservers[nodes.indexOf(dep as Node<int>)]++;
      }
    }
    // Live derived nodes, worked out from the effects (not from the graph's
    // own counts, ADR-0024): reachable from a live effect through
    // dependencies.
    final live = <int>{};
    final queue = [
      for (final effect in effects.values)
        if (!effect.isDisposed)
          for (final dep in effect.dependencies)
            nodes.indexOf(dep as Node<int>),
    ];
    while (queue.isNotEmpty) {
      final id = queue.removeLast();
      final node = nodes[id];
      if (node is! DerivedNode<int> || !live.add(id)) continue;
      for (final dep in node.dependencies) {
        queue.add(nodes.indexOf(dep as Node<int>));
      }
    }
    for (var id = 0; id < nodes.length; id++) {
      final node = nodes[id];
      if (node is DerivedNode<int> && live.contains(id)) {
        final actualDeps = {
          for (final dep in node.dependencies) nodes.indexOf(dep as Node<int>),
        };
        final expectedDeps = oracle.activeDeps(id);
        if (actualDeps.length != expectedDeps.length ||
            !actualDeps.containsAll(expectedDeps)) {
          violations.add(
            'INV-03: n$id depends on $actualDeps, expected $expectedDeps',
          );
        }
        for (final dep in actualDeps) {
          expectedObservers[dep]++;
        }
      }
    }
    for (var id = 0; id < nodes.length; id++) {
      if (nodes[id].observerCount != expectedObservers[id]) {
        violations.add(
          'subscriptions: n$id has ${nodes[id].observerCount} observers, '
          'expected ${expectedObservers[id]}',
        );
      }
    }
  }

  /// Disposes every effect. Afterwards no node may be observed (INV-21).
  void disposeAllEffects() {
    for (final effect in effects.values) {
      effect.dispose();
    }
    for (var id = 0; id < nodes.length; id++) {
      if (nodes[id].observerCount != 0) {
        violations.add(
          'INV-21: n$id still has ${nodes[id].observerCount} observers after '
          'all effects were disposed',
        );
      }
    }
  }
}

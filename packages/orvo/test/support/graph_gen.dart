// Seeded generators for graphs and mutation scripts.
//
// Everything here is deterministic for a given seed, on every platform, so a
// failing property test can be reproduced from the seed in its failure
// message.
library;

import 'dart:math';

import 'graph_spec.dart';

/// Tunables for [generateGraph].
final class GraphGenConfig {
  const GraphGenConfig({
    this.minNodes = 2,
    this.maxNodes = 40,
    this.sourceRatio = 0.3,
    this.maxDeps = 4,
    this.conditionalRatio = 0.15,
    this.maxSourceValue = 100,
  });

  final int minNodes;
  final int maxNodes;

  /// Probability that a node (after the first) is a source.
  final double sourceRatio;
  final int maxDeps;

  /// Probability that a non-source node is a [ConditionalSpec].
  final double conditionalRatio;
  final int maxSourceValue;
}

/// Generates an acyclic graph. Node 0 is always a source, and every
/// dependency points to an earlier node.
GraphSpec generateGraph(
  Random random, [
  GraphGenConfig config = const GraphGenConfig(),
]) {
  final count =
      config.minNodes + random.nextInt(config.maxNodes - config.minNodes + 1);
  final nodes = <NodeSpec>[];
  for (var id = 0; id < count; id++) {
    if (id == 0 || random.nextDouble() < config.sourceRatio) {
      nodes.add(SourceSpec(id, random.nextInt(config.maxSourceValue)));
    } else if (id >= 3 && random.nextDouble() < config.conditionalRatio) {
      nodes.add(
        ConditionalSpec(
          id,
          random.nextInt(id),
          random.nextInt(id),
          random.nextInt(id),
        ),
      );
    } else {
      final depCount = 1 + random.nextInt(min(config.maxDeps, id));
      final deps = <int>{};
      while (deps.length < depCount) {
        deps.add(random.nextInt(id));
      }
      nodes.add(
        DerivedSpec(
          id,
          deps.toList()..sort(),
          Op.values[random.nextInt(Op.values.length)],
        ),
      );
    }
  }
  return GraphSpec(nodes);
}

/// The classic diamond: n0 -> n1, n0 -> n2, (n1, n2) -> n3. INV-01.
GraphSpec diamond({int initial = 1}) => GraphSpec([
  SourceSpec(0, initial),
  const DerivedSpec(1, [0], Op.sum),
  const DerivedSpec(2, [0], Op.product),
  const DerivedSpec(3, [1, 2], Op.sum),
]);

/// A chain n0 -> n1 -> ... -> n(length-1).
GraphSpec chain(int length) => GraphSpec([
  const SourceSpec(0, 1),
  for (var i = 1; i < length; i++) DerivedSpec(i, [i - 1], Op.sum),
]);

/// One source read by [width] derived nodes, all joined by a final node.
GraphSpec fanOutIn(int width) => GraphSpec([
  const SourceSpec(0, 1),
  for (var i = 1; i <= width; i++) DerivedSpec(i, const [0], Op.sum),
  DerivedSpec(width + 1, [for (var i = 1; i <= width; i++) i], Op.sum),
]);

/// One step of a mutation script.
sealed class Step {
  const Step();
}

/// Write [value] to source [sourceId].
final class SetStep extends Step {
  const SetStep(this.sourceId, this.value);

  final int sourceId;
  final int value;

  @override
  String toString() => 'set n$sourceId = $value';
}

/// Several writes applied as one batch.
final class BatchStep extends Step {
  const BatchStep(this.sets);

  final List<SetStep> sets;

  @override
  String toString() => 'batch { ${sets.join('; ')} }';
}

/// Read node [nodeId] and compare it with the oracle.
final class ReadStep extends Step {
  const ReadStep(this.nodeId);

  final int nodeId;

  @override
  String toString() => 'read n$nodeId';
}

/// Generates a script of writes, batches and reads for [spec]. Writes may
/// repeat a source's current value on purpose, to exercise INV-02 (an
/// unchanged value must not trigger recomputation).
List<Step> generateScript(
  Random random,
  GraphSpec spec, {
  int length = 30,
  int maxSourceValue = 100,
}) {
  final sources = spec.sources.map((s) => s.id).toList();
  final current = {for (final s in spec.sources) s.id: s.initial};
  SetStep nextSet() {
    final id = sources[random.nextInt(sources.length)];
    // One write in five repeats the current value.
    final value = random.nextInt(5) == 0
        ? current[id]!
        : random.nextInt(maxSourceValue);
    current[id] = value;
    return SetStep(id, value);
  }

  return [
    for (var i = 0; i < length; i++)
      switch (random.nextInt(10)) {
        < 4 => nextSet(),
        < 6 => BatchStep([
          for (var j = 0; j < 1 + random.nextInt(4); j++) nextSet(),
        ]),
        _ => ReadStep(random.nextInt(spec.nodes.length)),
      },
  ];
}

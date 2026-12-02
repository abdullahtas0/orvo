// Test-only model of a reactive graph, used by property-based tests.
//
// A [GraphSpec] describes a graph of integer-valued nodes independently of
// the orvo core. The [Oracle] evaluates it the slowest, most obviously
// correct way (recursive recomputation, no caching). Core tests build the same
// graph with the real implementation and compare every observable value with
// the oracle.
library;

/// How a derived node combines its dependency values.
enum Op {
  sum,
  product,
  max,
  min,
  xor;

  /// Applies this operation. Results are kept in a small range so values stay
  /// comparable across VM, dart2js and dart2wasm (no 64-bit overflow).
  int apply(List<int> values) {
    final int raw = switch (this) {
      Op.sum => values.fold(0, (a, b) => a + b),
      Op.product => values.fold(1, (a, b) => (a * b) % _modulus),
      Op.max => values.reduce((a, b) => a > b ? a : b),
      Op.min => values.reduce((a, b) => a < b ? a : b),
      Op.xor => values.fold(0, (a, b) => a ^ b),
    };
    return raw % _modulus;
  }
}

const int _modulus = 1000003;

/// One node of a [GraphSpec]. Node ids are list indexes.
sealed class NodeSpec {
  const NodeSpec(this.id);

  /// Index of this node in [GraphSpec.nodes].
  final int id;
}

/// A writable node with an initial value.
final class SourceSpec extends NodeSpec {
  const SourceSpec(super.id, this.initial);

  final int initial;

  @override
  String toString() => 'n$id = source($initial)';
}

/// A node computed from other nodes with [op].
final class DerivedSpec extends NodeSpec {
  const DerivedSpec(super.id, this.deps, this.op);

  final List<int> deps;
  final Op op;

  @override
  String toString() =>
      'n$id = ${op.name}(${deps.map((d) => 'n$d').join(', ')})';
}

/// A node whose dependencies change at runtime: it reads [condition] first,
/// then reads [whenEven] if that value is even, otherwise [whenOdd]. Used to
/// test dynamic dependency tracking (INV-03).
final class ConditionalSpec extends NodeSpec {
  const ConditionalSpec(super.id, this.condition, this.whenEven, this.whenOdd);

  final int condition;
  final int whenEven;
  final int whenOdd;

  /// Every node this one may read, in any branch.
  List<int> get possibleDeps => [condition, whenEven, whenOdd];

  @override
  String toString() => 'n$id = n$condition.isEven ? n$whenEven : n$whenOdd';
}

/// A whole graph. Specs produced by the generator are acyclic: every
/// dependency id is smaller than the node's own id. Hand-built specs may
/// contain cycles to test cycle detection (INV-04).
final class GraphSpec {
  GraphSpec(this.nodes) {
    for (var i = 0; i < nodes.length; i++) {
      if (nodes[i].id != i) {
        throw ArgumentError('node at index $i has id ${nodes[i].id}');
      }
    }
  }

  final List<NodeSpec> nodes;

  Iterable<SourceSpec> get sources => nodes.whereType<SourceSpec>();

  /// Ids of nodes that [node] may read.
  static List<int> depsOf(NodeSpec node) => switch (node) {
    SourceSpec() => const [],
    DerivedSpec(:final deps) => deps,
    ConditionalSpec() => node.possibleDeps,
  };

  /// True if every dependency points to an earlier node.
  bool get isTopologicallyOrdered =>
      nodes.every((n) => depsOf(n).every((d) => d < n.id));

  @override
  String toString() => nodes.join('\n');
}

/// Thrown by [Oracle] when evaluation reaches a node that is already being
/// evaluated.
final class OracleCycleError extends Error {
  OracleCycleError(this.path);

  /// The node ids forming the cycle, starting and ending with the same id.
  final List<int> path;

  @override
  String toString() => 'cycle: ${path.map((i) => 'n$i').join(' -> ')}';
}

/// Reference evaluator. Holds the current source values and recomputes any
/// node from scratch on every read.
final class Oracle {
  Oracle(this.spec)
    : _sourceValues = {for (final s in spec.sources) s.id: s.initial};

  final GraphSpec spec;
  final Map<int, int> _sourceValues;

  /// Number of node evaluations performed, for sanity checks in tests.
  int evaluations = 0;

  void set(int sourceId, int value) {
    if (spec.nodes[sourceId] is! SourceSpec) {
      throw ArgumentError('n$sourceId is not a source');
    }
    _sourceValues[sourceId] = value;
  }

  int read(int id) => _eval(id, <int>[]);

  /// The dependencies [id] reads under the current source values. For a
  /// conditional node this is the branch actually taken.
  Set<int> activeDeps(int id) => switch (spec.nodes[id]) {
    SourceSpec() => const {},
    DerivedSpec(:final deps) => deps.toSet(),
    final ConditionalSpec c => {
      c.condition,
      read(c.condition).isEven ? c.whenEven : c.whenOdd,
    },
  };

  int _eval(int id, List<int> stack) {
    final start = stack.indexOf(id);
    if (start != -1) {
      throw OracleCycleError([...stack.sublist(start), id]);
    }
    evaluations++;
    stack.add(id);
    try {
      return switch (spec.nodes[id]) {
        SourceSpec() => _sourceValues[id]!,
        DerivedSpec(:final deps, :final op) => op.apply([
          for (final d in deps) _eval(d, stack),
        ]),
        final ConditionalSpec c =>
          _eval(c.condition, stack).isEven
              ? _eval(c.whenEven, stack)
              : _eval(c.whenOdd, stack),
      };
    } finally {
      stack.removeLast();
    }
  }
}

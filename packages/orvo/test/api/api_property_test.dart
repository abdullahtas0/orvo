// The random-graph property test, built through the public definitions
// instead of the core: the API layer must keep every value equal to the
// oracle.
import 'package:orvo/core.dart';
import 'package:test/test.dart';

import '../support/graph_gen.dart';
import '../support/graph_spec.dart';
import '../support/property.dart';

void main() {
  property('definitions built from random graphs match the oracle', (
    random,
    describe,
  ) {
    final spec = generateGraph(random);
    final script = generateScript(random, spec);
    describe('graph:\n$spec\nscript:\n${script.join('\n')}');

    final defs = <NodeDef<int>>[];
    for (final node in spec.nodes) {
      defs.add(switch (node) {
        SourceSpec(:final initial) => state((ref) => initial),
        DerivedSpec(:final deps, :final op) => derived(
          (ref) => op.apply([for (final d in deps) ref.watch(defs[d])]),
        ),
        final ConditionalSpec c => derived(
          (ref) => ref.watch(defs[c.condition]).isEven
              ? ref.watch(defs[c.whenEven])
              : ref.watch(defs[c.whenOdd]),
        ),
      });
    }
    final container = OrvoContainer();
    final oracle = Oracle(spec);
    final seen = <int, int>{};
    for (final node in spec.nodes) {
      if (random.nextInt(3) == 0) {
        container.listen(defs[node.id], (_, next) => seen[node.id] = next);
        seen[node.id] = container.read(defs[node.id]);
      }
    }
    void write(SetStep s) {
      container.set((defs[s.sourceId] as StateDef<int>).to(s.value));
      oracle.set(s.sourceId, s.value);
    }

    for (final step in script) {
      switch (step) {
        case SetStep():
          write(step);
        case BatchStep(:final sets):
          container.batch(() => sets.forEach(write));
        case ReadStep(:final nodeId):
          expect(container.read(defs[nodeId]), oracle.read(nodeId));
      }
      for (final MapEntry(key: id, value: value) in seen.entries) {
        expect(value, oracle.read(id), reason: 'listener of n$id');
      }
    }
    container.dispose();
  });
}

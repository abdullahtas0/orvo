// Property tests: random graphs and scripts, checked step by step against the
// reference oracle (test/support/graph_spec.dart).
import 'package:test/test.dart';

import '../support/core_harness.dart';
import '../support/graph_gen.dart';
import '../support/property.dart';

void main() {
  property(
    'INV-01, INV-02, INV-03: random graphs match the oracle with consistent, '
    'minimal updates',
    (random, describe) {
      final spec = generateGraph(random);
      final observed = {
        for (final node in spec.nodes)
          if (random.nextInt(3) == 0) node.id,
      };
      final script = generateScript(random, spec);
      describe(
        'graph:\n$spec\nobserved: $observed\nscript:\n${script.join('\n')}',
      );

      final harness = CoreHarness(spec, observed: observed);
      for (final step in script) {
        harness.apply(step);
      }
      // Every node, observed or not, must end with the oracle's value.
      for (final node in spec.nodes) {
        harness.apply(ReadStep(node.id));
      }
      harness.disposeAllEffects();
      expect(harness.violations, isEmpty);
    },
  );

  property('INV-21: graphs with every node observed release everything', (
    random,
    describe,
  ) {
    final spec = generateGraph(random);
    final script = generateScript(random, spec, length: 15);
    describe('graph:\n$spec\nscript:\n${script.join('\n')}');

    final harness = CoreHarness(
      spec,
      observed: {for (final node in spec.nodes) node.id},
    );
    for (final step in script) {
      harness.apply(step);
    }
    harness.disposeAllEffects();
    expect(harness.violations, isEmpty);
  }, runs: 100);
}

// Tests for the property-testing infrastructure in test/support/.
// The core tests trust these helpers, so the helpers are tested first.
import 'package:test/test.dart';

import 'support/graph_gen.dart';
import 'support/graph_spec.dart';
import 'support/property.dart';
import 'support/seeded_random.dart';

/// True if [spec] contains a node with two or more dependencies whose
/// ancestor sets overlap (a diamond).
bool _hasDiamond(GraphSpec spec) {
  final ancestors = <int, Set<int>>{};
  for (final node in spec.nodes) {
    final deps = GraphSpec.depsOf(node);
    ancestors[node.id] = {
      for (final d in deps) ...{d, ...ancestors[d]!},
    };
    for (var i = 0; i < deps.length; i++) {
      for (var j = i + 1; j < deps.length; j++) {
        final a = {deps[i], ...ancestors[deps[i]]!};
        final b = {deps[j], ...ancestors[deps[j]]!};
        if (a.intersection(b).isNotEmpty) return true;
      }
    }
  }
  return false;
}

void main() {
  group('SeededRandom', () {
    test('produces the pinned sequence on every platform', () {
      // Values recorded on the VM, dart2js and dart2wasm (identical).
      const expected = {
        0: [2831543865, 3042595768, 445164014, 4179142836, 1841662163],
        1: [3745685276, 411726028, 2229840677, 2684632963, 3648897881],
        42: [289363370, 2328323471, 2829082676, 812711559, 3684770743],
      };
      for (final MapEntry(key: seed, value: values) in expected.entries) {
        final random = SeededRandom(seed);
        expect([for (var i = 0; i < 5; i++) random.nextUint32()], values);
      }
    });

    test('nextInt stays in range and nextDouble in [0, 1)', () {
      final random = SeededRandom(7);
      for (var i = 0; i < 10000; i++) {
        expect(random.nextInt(13), inInclusiveRange(0, 12));
        final d = random.nextDouble();
        expect(d >= 0 && d < 1, isTrue);
      }
    });

    test('nextInt rejects a non-positive max', () {
      expect(() => SeededRandom(1).nextInt(0), throwsRangeError);
    });
  });

  group('generateGraph', () {
    test('is deterministic for a seed', () {
      for (var seed = 0; seed < 50; seed++) {
        expect(
          generateGraph(SeededRandom(seed)).toString(),
          generateGraph(SeededRandom(seed)).toString(),
        );
      }
    });

    test('different seeds give different graphs', () {
      final shapes = {
        for (var seed = 0; seed < 100; seed++)
          generateGraph(SeededRandom(seed)).toString(),
      };
      expect(shapes.length, greaterThan(95));
    });

    property('graphs are acyclic and well formed', (random, describe) {
      final spec = generateGraph(random);
      describe(spec.toString());
      expect(spec.nodes.first, isA<SourceSpec>());
      expect(spec.isTopologicallyOrdered, isTrue);
      for (final node in spec.nodes) {
        for (final d in GraphSpec.depsOf(node)) {
          expect(d, inInclusiveRange(0, node.id - 1));
        }
      }
      // Evaluating every node must not hit a cycle.
      final oracle = Oracle(spec);
      for (final node in spec.nodes) {
        oracle.read(node.id);
      }
    }, runs: 500);

    test('covers diamonds, conditionals and multi-source graphs', () {
      var diamonds = 0;
      var conditionals = 0;
      var multiSource = 0;
      for (var seed = 0; seed < 500; seed++) {
        final spec = generateGraph(SeededRandom(seed));
        if (_hasDiamond(spec)) diamonds++;
        if (spec.nodes.any((n) => n is ConditionalSpec)) conditionals++;
        if (spec.sources.length > 1) multiSource++;
      }
      // Each shape must appear in a meaningful share of the inputs, otherwise
      // the property tests would rarely exercise it.
      expect(diamonds, greaterThan(250), reason: 'diamonds: $diamonds/500');
      expect(conditionals, greaterThan(200), reason: '$conditionals/500');
      expect(multiSource, greaterThan(350), reason: '$multiSource/500');
    });
  });

  group('Oracle', () {
    test('diamond', () {
      final oracle = Oracle(diamond());
      expect([for (var i = 0; i < 4; i++) oracle.read(i)], [1, 1, 1, 2]);
      oracle.set(0, 5);
      expect([for (var i = 0; i < 4; i++) oracle.read(i)], [5, 5, 5, 10]);
    });

    test('chain and fan-out/fan-in', () {
      expect(Oracle(chain(50)).read(49), 1);
      expect(Oracle(fanOutIn(8)).read(9), 8);
    });

    test('every op on known inputs', () {
      expect(Op.sum.apply([2, 3, 4]), 9);
      expect(Op.product.apply([2, 3, 4]), 24);
      expect(Op.max.apply([2, 9, 4]), 9);
      expect(Op.min.apply([2, 9, 4]), 2);
      expect(Op.xor.apply([6, 3]), 5);
      // Results stay below the modulus, so they are exact on JS too.
      expect(Op.product.apply([1000002, 1000002]), lessThan(1000003));
    });

    test('conditional node switches branch and active deps', () {
      final oracle = Oracle(
        GraphSpec([
          const SourceSpec(0, 2),
          const SourceSpec(1, 10),
          const SourceSpec(2, 20),
          const ConditionalSpec(3, 0, 1, 2),
        ]),
      );
      expect(oracle.read(3), 10);
      expect(oracle.activeDeps(3), {0, 1});
      oracle.set(0, 3);
      expect(oracle.read(3), 20);
      expect(oracle.activeDeps(3), {0, 2});
    });

    test('detects a cycle and reports its path', () {
      final spec = GraphSpec([
        const DerivedSpec(0, [1], Op.sum),
        const DerivedSpec(1, [0], Op.sum),
      ]);
      expect(spec.isTopologicallyOrdered, isFalse);
      expect(
        () => Oracle(spec).read(0),
        throwsA(
          isA<OracleCycleError>().having((e) => e.path, 'path', [0, 1, 0]),
        ),
      );
    });

    test('rejects writes to derived nodes', () {
      expect(() => Oracle(diamond()).set(3, 1), throwsArgumentError);
    });

    test('rejects a spec whose ids do not match positions', () {
      expect(() => GraphSpec([const SourceSpec(1, 0)]), throwsArgumentError);
    });
  });

  group('generateScript', () {
    test('only writes to sources and only reads existing nodes', () {
      for (var seed = 0; seed < 200; seed++) {
        final random = SeededRandom(seed);
        final spec = generateGraph(random);
        final sourceIds = spec.sources.map((s) => s.id).toSet();
        for (final step in generateScript(random, spec)) {
          switch (step) {
            case SetStep(:final sourceId):
              expect(sourceIds, contains(sourceId));
            case BatchStep(:final sets):
              expect(sets, isNotEmpty);
              for (final s in sets) {
                expect(sourceIds, contains(s.sourceId));
              }
            case ReadStep(:final nodeId):
              expect(nodeId, inInclusiveRange(0, spec.nodes.length - 1));
          }
        }
      }
    });

    test('sometimes rewrites a source with its current value', () {
      var repeats = 0;
      for (var seed = 0; seed < 100; seed++) {
        final random = SeededRandom(seed);
        final spec = generateGraph(random);
        final current = {for (final s in spec.sources) s.id: s.initial};
        for (final step in generateScript(random, spec)) {
          final sets = switch (step) {
            SetStep() => [step],
            BatchStep(:final sets) => sets,
            ReadStep() => const <SetStep>[],
          };
          for (final s in sets) {
            if (current[s.sourceId] == s.value) repeats++;
            current[s.sourceId] = s.value;
          }
        }
      }
      expect(repeats, greaterThan(100), reason: 'repeats: $repeats');
    });
  });

  group('checkProperty', () {
    test('reports the first failing seed with a reproduction command', () {
      expect(
        () => checkProperty((random, describe) {
          describe('input for this run');
          if (random.nextInt(1 << 20) == SeededRandom(5).nextInt(1 << 20)) {
            throw StateError('boom');
          }
        }, runs: 10),
        throwsA(
          isA<PropertyFailure>()
              .having((f) => f.seed, 'seed', 5)
              .having(
                (f) => f.toString(),
                'message',
                allOf(
                  contains('--dart-define=ORVO_SEED=5'),
                  contains('boom'),
                  contains('input for this run'),
                ),
              ),
        ),
      );
    });

    test('passes when every seed passes', () {
      var calls = 0;
      checkProperty((_, _) => calls++, runs: 25);
      expect(calls, 25);
    });
  });
}

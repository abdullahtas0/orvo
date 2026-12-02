// INV-10 and INV-11 in widgets, property-based: random trees of
// OrvoWidgets, some of which write state while building. A write during
// build never calls setState during build (Flutter would throw), each
// widget builds at most once per frame, and the screen ends consistent.
@Tags(['flutter'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/orvo.dart';

import '../support/property.dart';
import '../support/seeded_random.dart';

class Cell extends OrvoWidget {
  const Cell({
    required this.index,
    required this.reads,
    required this.writes,
    required this.cells,
    required this.builds,
    super.key,
  });

  final int index;
  final StateDef<int> reads;
  final StateDef<int>? writes;
  final List<StateDef<int>> cells;
  final List<int> builds;

  @override
  Widget build(BuildContext context, Ref ref) {
    builds[index]++;
    final value = ref.watch(reads);
    // A write during build (a side effect orvo must defer, INV-10). It only
    // moves values up to a bound, so the tree settles.
    final target = writes;
    if (target != null && ref.read(target) < value) ref.set(target.to(value));
    return Text('$index:$value', textDirection: TextDirection.ltr);
  }
}

void main() {
  testWidgets('INV-10/11: writes during build are deferred, one build per '
      'widget per frame, and the tree settles consistently', (tester) async {
    const seeds = 40;
    for (var seed = baseSeed; seed < baseSeed + seeds; seed++) {
      final random = SeededRandom(seed);
      final count = 2 + random.nextInt(8);
      final cells = [for (var i = 0; i < count; i++) state((ref) => 0)];
      final reads = [for (var i = 0; i < count; i++) random.nextInt(count)];
      final writes = [
        for (var i = 0; i < count; i++)
          random.nextInt(3) == 0 ? random.nextInt(count) : null,
      ];
      final builds = List.filled(count, 0);
      final container = OrvoContainer(scheduler: FrameAwareScheduler());
      await tester.pumpWidget(
        OrvoScope.withContainer(
          container: container,
          child: Column(
            children: [
              for (var i = 0; i < count; i++)
                Cell(
                  index: i,
                  reads: cells[reads[i]],
                  writes: writes[i] == null ? null : cells[writes[i]!],
                  cells: cells,
                  builds: builds,
                ),
            ],
          ),
        ),
      );
      final context = 'seed $seed: reads $reads, writes $writes';
      for (var step = 0; step < 5; step++) {
        // Values only grow, so "every write target is at least its source"
        // holds once settled (a direct write could lower a target below a
        // source that did not change).
        final raised = 1 + random.nextInt(9);
        container.update(
          cells[random.nextInt(count)],
          (v) => v > raised ? v : raised,
        );
        for (var frame = 0; frame < 2 * count + 4; frame++) {
          builds.fillRange(0, count, 0);
          await tester.pump();
          for (var i = 0; i < count; i++) {
            expect(
              builds[i],
              lessThanOrEqualTo(1),
              reason: '$context (INV-11)',
            );
          }
        }
        expect(tester.takeException(), isNull, reason: '$context (INV-10)');
        // Settled: every cell shows the current value of what it reads,
        // and every write target is at least its source.
        for (var i = 0; i < count; i++) {
          final value = container.read(cells[reads[i]]);
          expect(find.text('$i:$value'), findsOneWidget, reason: context);
          final target = writes[i];
          if (target != null) {
            expect(
              container.read(cells[target]),
              greaterThanOrEqualTo(value),
              reason: context,
            );
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
      container.dispose();
    }
  });
}

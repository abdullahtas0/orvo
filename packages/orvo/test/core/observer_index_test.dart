// A node with many observers removes them through a position index
// (Node._removeObserver). Random subscribe/unsubscribe sequences that cross
// the threshold in both directions must leave exactly the expected
// observers notified.
import 'package:orvo/src/core/graph.dart';
import 'package:test/test.dart';

import '../support/property.dart';

void main() {
  property('observers come and go in any order; the right ones are notified', (
    random,
    describe,
  ) {
    final graph = Graph();
    final source = graph.source(0);
    final live = <int, EffectNode>{};
    final seen = <int, int>{};
    var next = 0;
    final ops = <String>[];
    for (var step = 0; step < 300; step++) {
      // Grow past the threshold, then shrink below it, then grow again.
      final grow =
          live.length < 5 ||
          (live.length < 80 &&
              random.nextInt(100) < (step % 150 < 75 ? 70 : 30));
      if (grow) {
        final id = next++;
        live[id] = graph.effect(() => seen[id] = source.value);
        ops.add('+$id');
      } else {
        final ids = live.keys.toList();
        final id = ids[random.nextInt(ids.length)];
        live.remove(id)!.dispose();
        seen.remove(id);
        ops.add('-$id');
      }
      if (step % 7 == 0) {
        source.value = step;
        for (final id in live.keys) {
          expect(seen[id], step, reason: 'observer $id');
        }
      }
    }
    describe(ops.join(' '));
    expect(source.observerCount, live.length);
  }, runs: 100);
}

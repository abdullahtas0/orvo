import 'package:flutter_test/flutter_test.dart';
import 'package:orvo_flutter_benchmarks/order.dart';

void main() {
  for (final n in [2, 3, 4, 5, 6]) {
    test('$n items: every position and every neighbour equally often', () {
      final items = [for (var i = 0; i < n; i++) i];
      final rounds = balancedRounds(n);
      final positions = <(int, int), int>{};
      final neighbours = <(int, int), int>{};
      for (var round = 1; round <= rounds; round++) {
        final order = balancedOrder(items, round);
        expect(order.toSet(), items.toSet());
        for (var i = 0; i < n; i++) {
          positions.update((order[i], i), (c) => c + 1, ifAbsent: () => 1);
          if (i == 0) continue;
          neighbours.update(
            (order[i - 1], order[i]),
            (c) => c + 1,
            ifAbsent: () => 1,
          );
        }
      }
      expect(positions, hasLength(n * n));
      expect(positions.values.toSet(), {rounds ~/ n});
      expect(neighbours, hasLength(n * (n - 1)));
      expect(neighbours.values.toSet(), {rounds ~/ n});
    });
  }

  test('round 0 keeps the order', () {
    expect(balancedOrder(['a', 'b', 'c'], 0), ['a', 'b', 'c']);
  });
}

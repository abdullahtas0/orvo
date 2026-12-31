/// The order of [items] in run [round], counted from 1.
///
/// A Williams design: over [balancedRounds] runs every item takes every
/// position equally often, and directly follows every other item equally
/// often. So neither running first nor running after a library that leaves
/// much garbage favours anyone. Round 0 keeps the given order.
List<T> balancedOrder<T>(List<T> items, int round) {
  if (round == 0) return items;
  final n = items.length;
  final row = (round - 1) % balancedRounds(n);
  // 0, 1, n-1, 2, n-2, ...
  final indexes = [
    for (var i = 0; i < n; i++)
      ((i.isOdd ? (i + 1) ~/ 2 : n - i ~/ 2) + row) % n,
  ];
  // An odd count needs each row reversed as well.
  return [for (final i in row < n ? indexes : indexes.reversed) items[i]];
}

/// The number of runs after which the order is balanced for [n] items.
int balancedRounds(int n) => n.isOdd ? 2 * n : n;

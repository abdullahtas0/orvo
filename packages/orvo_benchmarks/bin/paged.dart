// Cost of `paged` (ADR-0026): adding one page of 20 to lists of 1k, 10k and
// 50k items, and loading 500 pages one after another. The backend answers
// at once, so the times are orvo's own work: the list copy, the state
// writes and the notification. AOT:
//
//   dart compile exe bin/paged.dart -o /tmp/paged && /tmp/paged
// ignore_for_file: avoid_print
import 'package:orvo/collection.dart';
import 'package:orvo/core.dart';

const int pageSize = 20;
const int rounds = 7;

AsyncDerivedDef<PagedList<int>> _list() => paged<int, int>(
  (ref, offset) => PageResult([
    for (var i = 0; i < pageSize; i++) offset + i,
  ], next: offset + pageSize),
  first: 0,
);

/// Loads pages until [items] items are in the list.
Future<void> _fill(
  OrvoContainer c,
  AsyncDerivedDef<PagedList<int>> list,
  int items,
) async {
  await c.read(list.future);
  while (c.read(list).valueOrNull!.items.length < items) {
    await c.loadMore(list);
  }
}

Future<double> _appendAt(int items) async {
  final c = OrvoContainer();
  final list = _list();
  c.listen(list, (_, _) {});
  await _fill(c, list, items);
  const ops = 200;
  final sw = Stopwatch()..start();
  for (var i = 0; i < ops; i++) {
    await c.loadMore(list);
  }
  sw.stop();
  c.dispose();
  return sw.elapsedMicroseconds / ops;
}

Future<double> _load500() async {
  final c = OrvoContainer();
  final list = _list();
  c.listen(list, (_, _) {});
  final sw = Stopwatch()..start();
  await _fill(c, list, 500 * pageSize);
  sw.stop();
  c.dispose();
  return sw.elapsedMicroseconds / 1000;
}

double _median(List<double> xs) => (xs..sort())[xs.length ~/ 2];

Future<void> main() async {
  await _appendAt(1000); // warm-up
  await _load500();
  print('| Workload | Median of $rounds rounds |');
  print('|---|---|');
  for (final items in [1000, 10000, 50000]) {
    final xs = [for (var r = 0; r < rounds; r++) await _appendAt(items)];
    print(
      '| One page of $pageSize at ~$items items | ${_median(xs).toStringAsFixed(1)} µs |',
    );
  }
  final xs = [for (var r = 0; r < rounds; r++) await _load500()];
  print(
    '| 500 pages one after another (10k items) | ${_median(xs).toStringAsFixed(1)} ms |',
  );
}

// Same workload as graph_workload.dart, but the observer is chosen at run
// time, so the compiler cannot prove it is null and remove the hooks.
//
//   dart compile exe benchmark/graph_workload_observer.dart -o /tmp/w
//   /tmp/w none   # hooks present, no observer (INV-50 cost)
//   /tmp/w noop   # an observer that ignores every event
// Command-line benchmark: printing the result is its output.
// ignore_for_file: avoid_print

import 'package:orvo/src/core/graph.dart';
import 'package:orvo/src/core/observer.dart';

import 'graph_workload.dart' show rounds, runOnce, writes;

final class _NoopObserver implements GraphObserver {
  int count = 0;

  @override
  void onEvent(GraphEvent event) => count++;
}

void main(List<String> args) {
  final mode = args.isEmpty ? 'none' : args.first;
  final observer = mode == 'noop' ? _NoopObserver() : null;
  Graph create() => Graph(observer: observer);
  runOnce(create());
  final times = <int>[
    for (var r = 0; r < rounds; r++) runOnce(create()).inMicroseconds,
  ]..sort();
  final median = times[rounds ~/ 2];
  print(
    'mode=$mode writes=$writes median=${median}us '
    'perWrite=${(median * 1000 / writes).toStringAsFixed(1)}ns '
    'events=${observer?.count ?? 0} all=${times.join(',')}',
  );
}

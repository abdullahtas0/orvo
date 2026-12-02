// A fixed graph workload used to measure core overhead (INV-50).
//
// Run AOT for stable numbers:
//   dart compile exe benchmark/graph_workload.dart -o /tmp/workload
//   /tmp/workload
//
// It only uses the Graph API that existed before the observer hooks (F0.4),
// so the same file can be compiled against an older checkout for comparison.
// Command-line benchmark: printing the result is its output.
// ignore_for_file: avoid_print

import 'package:orvo/src/core/graph.dart';

const int sources = 1000;
const int effects = 100;
const int writes = 200000;
const int rounds = 7;

/// Builds the graph and performs [writes] writes; returns elapsed time.
Duration runOnce(Graph graph) {
  final nodes = [for (var i = 0; i < sources; i++) graph.source(i)];
  final sums = [
    for (var i = 0; i < sources; i++)
      graph.derived(() => nodes[i].value + nodes[(i + 1) % sources].value),
  ];
  var sink = 0;
  for (var e = 0; e < effects; e++) {
    graph.effect(() {
      var total = 0;
      for (var k = 0; k < 10; k++) {
        total += sums[(e * 10 + k) % sources].value;
      }
      sink += total;
    });
  }
  final stopwatch = Stopwatch()..start();
  for (var w = 0; w < writes; w++) {
    nodes[(w * 7919) % sources].value = w;
  }
  stopwatch.stop();
  if (sink == 42) print('unlikely'); // Keep the work observable.
  return stopwatch.elapsed;
}

void main() {
  // Warm up.
  runOnce(Graph());
  final times = <int>[
    for (var r = 0; r < rounds; r++) runOnce(Graph()).inMicroseconds,
  ]..sort();
  final median = times[rounds ~/ 2];
  print(
    'writes=$writes median=${median}us '
    'perWrite=${(median * 1000 / writes).toStringAsFixed(1)}ns '
    'all=${times.join(',')}',
  );
}

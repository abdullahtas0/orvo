// A long-running AOT workload for sampling with tool/aot_profile.sh.
//
// It prints a DWARF stack trace header first: the symbolizer needs the
// address the snapshot's instructions were loaded at.
import 'package:orvo/src/core/graph.dart' as o;

const _modes = ['wr', 'observed', 'diamond', 'chain', 'listeners'];

void main(List<String> args) {
  final mode = args.isEmpty ? 'wr' : args.first;
  if (!_modes.contains(mode)) {
    throw ArgumentError('mode must be one of $_modes, not $mode');
  }
  print(StackTrace.current);
  final g = o.Graph();
  final a = g.source(0);
  var sink = 0;

  // Each mode builds its graph and returns the work for one write.
  final void Function() afterWrite;
  switch (mode) {
    case 'wr':
      final d = g.derived(() => a.value + 1);
      afterWrite = () => sink += d.peek();
    case 'observed':
      final d = g.derived(() => a.value + 1);
      g.effect(() => sink += d.value);
      afterWrite = () {};
    case 'diamond':
      final middles = [
        for (var i = 0; i < 10; i++) g.derived(() => a.value + i),
      ];
      final join = g.derived(() {
        var sum = 0;
        for (final m in middles) {
          sum += m.value;
        }
        return sum;
      });
      afterWrite = () => sink += join.peek();
    case 'chain':
      o.Node<int> tail = a;
      for (var i = 0; i < 1000; i++) {
        final previous = tail;
        tail = g.derived(() => previous.value + 1);
      }
      final end = tail;
      afterWrite = () => sink += end.peek();
    default: // listeners
      for (var i = 0; i < 100; i++) {
        g.effect(() => sink += a.value);
      }
      afterWrite = () {};
  }

  final sw = Stopwatch()..start();
  var i = 0;
  while (sw.elapsedMilliseconds < 8000) {
    for (var k = 0; k < 1000; k++) {
      a.value = ++i;
      afterWrite();
    }
  }
  print(sink);
}

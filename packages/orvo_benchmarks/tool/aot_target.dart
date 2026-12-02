// A long-running AOT workload for sampling with tool/aot_profile.sh.
//
// It prints a DWARF stack trace header first: the symbolizer needs the
// address the snapshot's instructions were loaded at.
import 'package:orvo/core.dart' as api;
import 'package:orvo/query.dart' as q;
import 'package:orvo/src/core/graph.dart' as o;

const _modes = [
  'wr',
  'observed',
  'diamond',
  'chain',
  'listeners',
  'broad',
  'repeated',
  'broad_public',
  'rewatch',
];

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
    case 'broad': // the reactivity suite's kairo broadPropagation
      for (var i = 0; i < 50; i++) {
        final current = g.derived(() => a.value + i);
        final current2 = g.derived(() => current.value + 1);
        g.effect(() => sink += current2.value);
      }
      afterWrite = () {};
    case 'repeated': // kairo repeatedObservers
      final current = g.derived(() {
        var result = 0;
        for (var i = 0; i < 30; i++) {
          result += a.value;
        }
        return result;
      });
      g.effect(() => sink += current.value);
      afterWrite = () {};
    case 'broad_public': // broad through the public API, as the suite's
      // orvo_public adapter writes it (an effect is a derived plus listen).
      final c = api.OrvoContainer();
      final head = api.state((ref) => 0);
      for (var i = 0; i < 50; i++) {
        final current = api.derived((ref) => ref.watch(head) + i);
        final current2 = api.derived((ref) => ref.watch(current) + 1);
        var runs = 0;
        final effect = api.derived((ref) {
          sink += ref.watch(current2);
          return runs++;
        });
        c.listen(effect, (_, _) {});
      }
      var n = 0;
      final sw = Stopwatch()..start();
      while (sw.elapsedMilliseconds < 8000) {
        for (var k = 0; k < 1000; k++) {
          c.set(head.to(++n));
        }
      }
      print(sink);
      return;
    case 'rewatch': // query_bench's cache hit: watch 1000 fresh keys again
      final c = api.OrvoContainer();
      final item = api.family(
        (int k) => q.query(
          (ref) => Future.value(k),
          staleTime: const Duration(minutes: 1),
        ),
      );
      for (var k = 0; k < 1000; k++) {
        c.listen(item(k), (_, _) {})();
      }
      final sw = Stopwatch()..start();
      while (sw.elapsedMilliseconds < 8000) {
        final stops = [
          for (var k = 0; k < 1000; k++) c.listen(item(k), (_, _) {}),
        ];
        for (final stop in stops) {
          stop();
        }
        sink += stops.length;
      }
      print(sink);
      return;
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

// Peak memory of building and reading 10,000 sources and 10,000 derived
// nodes with one library, in its own process. Run each library separately
// under `/usr/bin/time -l` and compare the "maximum resident set size"
// against the `baseline` run, which allocates nothing:
//
//   dart compile exe bin/memory.dart -o /tmp/memory
//   for lib in baseline 0 2 3; do /usr/bin/time -l /tmp/memory $lib; done
import 'package:orvo_benchmarks/libs.dart';

const int count = 10000;

void main(List<String> args) {
  final which = args.isEmpty ? 'baseline' : args.first;
  if (which == 'baseline') {
    print('baseline');
    return;
  }
  final lib = allLibs()[int.parse(which)]();
  final sources = [for (var i = 0; i < count; i++) lib.source(i)];
  final derived = [
    for (var i = 0; i < count; i++)
      lib.derived((read) => read(sources[i]) + read(sources[(i + 1) % count])),
  ];
  var sink = 0;
  for (final d in derived) {
    sink += lib.read(d);
  }
  // Keep everything reachable until the end, so peak RSS includes it.
  print('${lib.name}: ${sources.length + derived.length} nodes, sum $sink');
}

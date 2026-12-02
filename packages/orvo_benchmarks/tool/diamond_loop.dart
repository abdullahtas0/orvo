// A long diamond write+read loop on orvo, for CPU profiling.
import 'package:orvo_benchmarks/libs.dart';

void main() {
  final lib = OrvoLib();
  final a = lib.source(0);
  final middles = [for (var i = 0; i < 10; i++) lib.derived((r) => r(a) + i)];
  final join = lib.derived((r) {
    var s = 0;
    for (final m in middles) {
      s += r(m);
    }
    return s;
  });
  var sink = 0;
  for (var i = 1; i <= 20000000; i++) {
    lib.write(a, i);
    sink += lib.read(join);
  }
  print(sink);
}

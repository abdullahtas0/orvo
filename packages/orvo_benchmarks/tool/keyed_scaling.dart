// Per-key cost of keyed nodes at growing sizes (watch, write their shared
// input, release), as the minimum of 7 rounds. The minimum filters out GC
// rounds, so a cost that grows per key here is algorithmic, not noise.
//
//   dart compile exe tool/keyed_scaling.dart -o /tmp/ks && /tmp/ks
import 'package:orvo/core.dart' as orvo;

Future<void> main() async {
  for (final n in [5000, 10000, 20000, 40000]) {
    final watch = <int>[];
    final write = <int>[];
    final release = <int>[];
    for (var r = 0; r < 7; r++) {
      final base = orvo.state((ref) => 0);
      final item = orvo.family(
        (int k) => orvo.derived((ref) => ref.watch(base) + k),
      );
      final c = orvo.OrvoContainer();
      var sink = 0;
      final sw = Stopwatch()..start();
      final stops = [
        for (var k = 0; k < n; k++)
          c.listen(item(k), (_, v) => sink += v, fireImmediately: true),
      ];
      watch.add(sw.elapsedMicroseconds);
      sw.reset();
      c.set(base.to(1));
      write.add(sw.elapsedMicroseconds);
      sw.reset();
      for (final s in stops) {
        s();
      }
      await Future<void>.delayed(Duration.zero);
      release.add(sw.elapsedMicroseconds);
      c.dispose();
      if (sink == 0) throw StateError('x');
    }
    int mn(List<int> l) => (l..sort()).first;
    print(
      'n=$n  watch min ${mn(watch)} us (${(mn(watch) / n).toStringAsFixed(2)}/key)  '
      'write min ${mn(write)} us (${(mn(write) / n).toStringAsFixed(2)}/key)  '
      'release min ${mn(release)} us (${(mn(release) / n).toStringAsFixed(2)}/key)',
    );
  }
}

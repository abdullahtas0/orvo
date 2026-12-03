// NodeSnapshot.runs (ADR-0035): computations, effect runs and widget
// builds, for DevTools' performance view.
import 'package:orvo/core.dart';
import 'package:test/test.dart';

void main() {
  test('derived computations, effect runs and watcher builds', () {
    final count = state((ref) => 0, name: 'count');
    final doubled = derived((ref) => ref.watch(count) * 2, name: 'doubled');
    final c = OrvoContainer();
    c.listen(doubled, (_, _) {});
    final watcher = c.graph.watcher(() {}, label: 'Widget')
      ..track(() => c.nodeOf(doubled).value);
    c.set(count.to(1));
    watcher.track(() => c.nodeOf(doubled).value);
    final byLabel = {for (final n in c.inspect().nodes) n.node.label: n};
    expect(byLabel['count']!.runs, 0);
    expect(byLabel['doubled']!.runs, 2);
    expect(byLabel['listen(doubled)']!.runs, 2);
    expect(byLabel['Widget']!.runs, 2);
    watcher.dispose();
    c.dispose();
  });
}

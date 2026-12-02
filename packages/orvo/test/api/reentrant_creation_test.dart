// A definition that reads itself while its node is being created is a
// cycle (OV001), not a second node: the second node used to be created and
// then orphaned, still running (found by the query property test).
import 'package:orvo/core.dart';
import 'package:test/test.dart';

void main() {
  test(
    'an async definition reading itself while created is a CycleError',
    () async {
      final container = OrvoContainer();
      addTearDown(container.dispose);
      var runs = 0;
      late final AsyncDerivedDef<int> self;
      self = asyncDerived((ref) async {
        runs++;
        ref.read(self);
        return 1;
      });
      container.read(self);
      await Future<void>.delayed(Duration.zero);
      expect(runs, 1, reason: 'one node, one run');
      expect(container.read(self).error, isA<CycleError>());
    },
  );

  test(
    'reading itself after creation is allowed (its own previous value)',
    () async {
      final container = OrvoContainer();
      addTearDown(container.dispose);
      final trigger = state((ref) => 0);
      late final AsyncDerivedDef<int> pages;
      pages = asyncDerived((ref) async {
        final n = ref.watch(trigger);
        if (n == 0) return 1;
        return (ref.read(pages).valueOrNull ?? 0) + 1;
      });
      container.listen(pages, (_, _) {});
      expect(await container.read(pages.future), 1);
      container.set(trigger.to(1));
      expect(await container.read(pages.future), 2);
    },
  );

  test('a state whose initial value reads itself is a CycleError', () {
    final container = OrvoContainer();
    addTearDown(container.dispose);
    late final StateDef<int> self;
    self = state((ref) => ref.read(self) + 1);
    expect(() => container.read(self), throwsA(isA<CycleError>()));
  });
}

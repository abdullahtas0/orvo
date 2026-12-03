// Creating a definition's `.future` node runs no other async work halfway:
// a scheduled async node whose new run reads the same `.future` used to
// see it "being created" and fail with a cycle error (OV001). Found by the
// scope property test (ADR-0031); it happens without scopes too, whenever
// effects are deferred (the microtask and frame schedulers).
import 'package:orvo/core.dart';
import 'package:test/test.dart';

void main() {
  test('reading a .future for the first time while a reader of it is '
      'scheduled', () async {
    final source = asyncDerived((ref) async => 1, name: 'source');
    final flag = state((ref) => false, name: 'flag');
    final reader = asyncDerived((ref) async {
      if (!ref.watch(flag)) return 0;
      return await ref.watch(source.future) + 1;
    }, name: 'reader');
    final container = OrvoContainer(scheduler: const MicrotaskScheduler());
    addTearDown(container.dispose);
    container.listen<AsyncValue<int>>(reader, (_, _) {});
    container.read(source); // the runner exists, its future node not yet
    await Future<void>.delayed(Duration.zero);
    container.set(flag.to(true)); // reader is scheduled, not run
    expect(await container.read(source.future), 1);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(reader), isA<AsyncData<int>>());
    expect(container.read(reader).valueOrNull, 2);
  });
}

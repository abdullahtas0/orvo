// The schedulers OrvoContainer accepts are reachable from the pure Dart
// library (docs/dogfood.md D1).
import 'package:orvo/core.dart';
import 'package:test/test.dart';

final count = state((ref) => 0);

void main() {
  test('SyncScheduler runs listeners at the write', () {
    final container = OrvoContainer(scheduler: const SyncScheduler());
    addTearDown(container.dispose);
    final seen = <int>[];
    container.listen(count, (_, next) => seen.add(next));
    container.set(count.to(1));
    expect(seen, [1]);
  });

  test('MicrotaskScheduler batches writes of one turn', () async {
    final container = OrvoContainer(scheduler: const MicrotaskScheduler());
    addTearDown(container.dispose);
    final seen = <int>[];
    container.listen(count, (_, next) => seen.add(next));
    container
      ..set(count.to(1))
      ..set(count.to(2));
    expect(seen, isEmpty);
    await Future<void>.delayed(Duration.zero);
    expect(seen, [2]);
  });

  test('a custom FlushScheduler decides when effects run', () {
    final scheduler = _Manual();
    final container = OrvoContainer(scheduler: scheduler);
    addTearDown(container.dispose);
    final seen = <int>[];
    container.listen(count, (_, next) => seen.add(next));
    container.set(count.to(3));
    expect(seen, isEmpty);
    scheduler.run();
    expect(seen, [3]);
  });
}

final class _Manual implements FlushScheduler {
  void Function()? _flush;

  @override
  void schedule(void Function() flush) => _flush = flush;

  void run() => _flush?.call();
}

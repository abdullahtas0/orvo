// An async value nothing watches is marked stale, not run, when a
// dependency changes or it is invalidated; the next read or watch runs it
// once (ADR-0046, INV-67; issues #68, #69).
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/query.dart';
import 'package:orvo/testing.dart';

int stored = 0;
int storedRuns = 0;
final value = asyncDerived((ref) async {
  storedRuns++;
  return stored;
}, name: 'value');

final bump = action<int, void>(
  (ref, next) async {
    stored = next;
    ref.invalidate(value);
  },
  concurrency: Concurrency.queue,
  name: 'bump',
);

final readInAction = action<void, int>(
  (ref, _) => ref.read(value.future),
  name: 'readInAction',
);

final stored$ = query((ref) async => stored, name: 'storedQuery');

final source = state<int>((ref) => 0, name: 'source');

int asyncRuns = 0;
final loaded = asyncDerived<int>((ref) async {
  asyncRuns++;
  return ref.watch(source);
}, name: 'loaded');

int syncRuns = 0;
final doubled = derived<int>((ref) {
  syncRuns++;
  return ref.watch(source) * 2;
}, name: 'doubled');

int chainRuns = 0;
final chained = asyncDerived<int>((ref) async {
  chainRuns++;
  return await ref.watch(loaded.future) + 1;
}, name: 'chained');

Future<void> settle() async {
  for (var i = 0; i < 3; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  setUp(() {
    stored = 0;
    storedRuns = 0;
    asyncRuns = 0;
    syncRuns = 0;
    chainRuns = 0;
  });

  OrvoContainer make() {
    final container = testContainer();
    addTearDown(container.dispose);
    return container;
  }

  group('invalidate, nothing watching (#68)', () {
    test('an action reads the value another action just invalidated', () async {
      final container = make();
      expect(await container.read(value.future), 0);
      await container.run(bump, 1);
      expect(await container.run(readInAction, null), 1);
    });

    test('read(.future) after invalidate loads again', () async {
      final container = make();
      expect(await container.read(value.future), 0);
      stored = 1;
      container.invalidate(value);
      expect(await container.read(value.future), 1);
    });

    test('a sync read after invalidate starts the load', () async {
      final container = make();
      expect(await container.read(value.future), 0);
      stored = 1;
      container.invalidate(value);
      final read = container.read(value);
      expect(read, isA<AsyncLoading<int>>());
      expect((read as AsyncLoading<int>).previous?.value, 0);
      expect(await container.read(value.future), 1);
      expect(storedRuns, 2);
    });

    test('with a watcher it reloads at once', () async {
      final container = make();
      container.listen(value, (_, _) {});
      expect(await container.read(value.future), 0);
      stored = 1;
      container.invalidate(value);
      expect(await container.read(value.future), 1);
    });

    test('watched again after an unwatched invalidate, it loads', () async {
      final container = make();
      expect(await container.read(value.future), 0);
      stored = 1;
      container.invalidate(value);
      await settle();
      expect(storedRuns, 1);
      container.listen(value, (_, _) {});
      await settle();
      expect(container.read(value), isA<AsyncData<int>>());
      expect(container.read(value).valueOrNull, 1);
      expect(storedRuns, 2);
    });

    test('a query: a sync read after invalidate starts the load', () async {
      final container = make();
      expect(await container.read(stored$.future), 0);
      stored = 1;
      container.invalidate(stored$);
      expect(container.read(stored$), isA<AsyncLoading<int>>());
      expect(await container.read(stored$.future), 1);
    });

    test('two reads of a stale value run it once', () async {
      final container = make();
      expect(await container.read(value.future), 0);
      stored = 1;
      container.invalidate(value);
      container.read(value);
      final future = container.read(value.future);
      expect(await future, 1);
      expect(storedRuns, 2);
    });
  });

  group('a dependency changes, nothing watching (#69)', () {
    test('asyncDerived: not run after the last watcher left', () async {
      final container = make();
      final stop = container.listen(loaded, (_, _) {});
      await settle();
      expect(asyncRuns, 1);

      stop();
      await settle();
      container.set(source.to(1));
      await settle();
      expect(asyncRuns, 1);

      // The next read runs it, once.
      expect(container.read(loaded), isA<AsyncLoading<int>>());
      expect(await container.read(loaded.future), 1);
      expect(asyncRuns, 2);
    });

    test('derived: same sequence', () async {
      final container = make();
      final stop = container.listen(doubled, (_, _) {});
      stop();
      await settle();
      container.set(source.to(1));
      await settle();
      expect(syncRuns, 1);
    });

    test(
      'several changes, then watched: runs once with the last input',
      () async {
        final container = make();
        final stop = container.listen(loaded, (_, _) {});
        await settle();
        stop();
        await settle();
        container.set(source.to(1));
        await settle();
        container.set(source.to(2));
        await settle();
        expect(asyncRuns, 1);

        final seen = <AsyncValue<int>>[];
        container.listen(loaded, (_, next) => seen.add(next));
        await settle();
        expect(asyncRuns, 2);
        expect(container.read(loaded).valueOrNull, 2);
        expect(seen.last, isA<AsyncData<int>>());
      },
    );

    test('a change and a read in the same turn sees the new run', () async {
      final container = make();
      expect(await container.read(loaded.future), 0);
      container.set(source.to(5));
      expect(await container.read(loaded.future), 5);
    });

    test('an awaited load still restarts on a change', () async {
      final container = make();
      final future = container.read(loaded.future);
      container.set(source.to(3));
      expect(await future, 3);
    });

    test('a chain: the unwatched dependent runs when read', () async {
      final container = make();
      final stop = container.listen(chained, (_, _) {});
      await settle();
      expect((asyncRuns, chainRuns), (1, 1));
      stop();
      await settle();
      // The unwatched dependent still subscribed to `loaded` when the
      // change came: `loaded` runs this once, the dependent waits and lets
      // go of it.
      container.set(source.to(1));
      await settle();
      expect((asyncRuns, chainRuns), (2, 1));
      // Now neither runs on a change.
      container.set(source.to(2));
      await settle();
      expect((asyncRuns, chainRuns), (2, 1));
      expect(await container.read(chained.future), 3);
      expect((asyncRuns, chainRuns), (3, 2));
    });
  });
}

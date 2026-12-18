// An async value nothing watches is marked stale, not run, when a
// dependency changes or it is invalidated; the next read or watch runs it
// once (ADR-0046, INV-67; issues #68, #69).
import 'dart:async';

import 'package:orvo/collection.dart';
import 'package:orvo/query.dart';
import 'package:orvo/testing.dart';
import 'package:test/test.dart';

import '../support/property.dart';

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

/// One event turn: enough for a run of `echo` and the checks after it.
Future<void> pump() => Future<void>.delayed(Duration.zero);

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

  group('edges (review of #70)', () {
    test('watched for the first time inside a derived computation: no '
        'write during compute, and the load starts after it', () async {
      final c = OrvoContainer(scheduler: const MicrotaskScheduler());
      addTearDown(c.dispose);
      final flag = state((ref) => false);
      final d = derived(
        (ref) => ref.watch(flag) ? ref.watch(value).valueOrNull : -1,
      );
      expect(await c.read(value.future), 0);
      c.listen(d, (_, _) {});
      stored = 1;
      c.invalidate(value);
      c.set(flag.to(true));
      final e = derived((ref) => ref.watch(d));
      expect(() => c.read(e), returnsNormally);
      await settle();
      expect(c.read(d), 1);
    });

    test('a select of an unwatched value: the read after a change starts '
        'the load, the next read sees it', () async {
      final c = make();
      final p = loaded.select(_valueOf);
      final stop = c.listen(loaded, (_, _) {});
      await settle();
      expect(c.read(p), 0);
      stop();
      await settle();
      c.set(source.to(5));
      await settle();
      c.read(p);
      await settle();
      expect(c.read(p), 5);
    });

    test('a failed reload after invalidate stays visible to reads', () async {
      final c = make();
      var fail = false;
      var runs = 0;
      final failing = asyncDerived<int>((ref) async {
        runs++;
        if (fail) throw StateError('x');
        return 1;
      });
      await c.read(failing.future);
      fail = true;
      c.invalidate(failing);
      await c.read(failing.future).catchError((_) => 0);
      expect(c.read(failing), isA<AsyncError<int>>());
      expect(c.read(failing), isA<AsyncError<int>>());
      expect(runs, 2, reason: 'a read does not retry a failure');
    });

    test('invalidate during an unwatched load: a read of the future gets a '
        'load started after it', () async {
      final c = make();
      final gates = <Completer<void>>[];
      final slow = asyncDerived<int>((ref) async {
        final v = stored;
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
        return v;
      });
      final first = c.read(slow.future);
      stored = 1;
      c.invalidate(slow);
      final second = c.read(slow.future);
      for (final gate in gates) {
        gate.complete();
      }
      await settle();
      for (final gate in gates) {
        if (!gate.isCompleted) gate.complete();
      }
      expect(await second, 1);
      expect(await first, 1, reason: 'the same loading period');
    });

    test('invalidate during an unwatched load nobody reads: its result is '
        'stale, the next read loads', () async {
      final c = make();
      final gate = Completer<void>();
      var runs = 0;
      final slow = asyncDerived<int>((ref) async {
        runs++;
        final v = stored;
        if (runs == 1) await gate.future;
        return v;
      });
      c.read(slow);
      stored = 1;
      c.invalidate(slow);
      gate.complete();
      await settle();
      expect(runs, 1);
      expect(c.read(slow), isA<AsyncLoading<int>>());
      expect(await c.read(slow.future), 1);
    });

    test('loadMore on a paged list whose input changed unwatched loads its '
        'first page, not a page of the old list', () async {
      final c = make();
      final term = state((ref) => 'a');
      final list = paged<int, String>((ref, offset) async {
        final t = ref.watch(term);
        return PageResult(['$t$offset'], next: offset + 1);
      }, first: 0);
      final stop = c.listen(list, (_, _) {});
      await settle();
      stop();
      await settle();
      c.set(term.to('b'));
      await settle();
      await c.loadMore(list);
      expect(c.read(list).valueOrNull?.items, [
        'b0',
      ], reason: 'loadMore completes when that first page is in');
    });
  });

  group('edges (third review of #70)', () {
    test('invalidate during an unwatched load that then fails: the next '
        'read of the future loads again', () async {
      final c = make();
      final gate = Completer<void>();
      var runs = 0;
      final slow = asyncDerived<int>((ref) async {
        runs++;
        if (runs == 1) {
          await gate.future;
          throw StateError('old');
        }
        return stored;
      });
      c.read(slow);
      stored = 1;
      c.invalidate(slow);
      gate.complete();
      await settle();
      expect(await c.read(slow.future), 1);
      expect(runs, 2);
    });

    test('a deferred run drops what its last run watched after an await, so '
        'a released keyed value is not reused', () async {
      final c = make();
      final cell = family((int id) => derived((ref) => id * 10));
      final first = asyncDerived<int>((ref) async {
        final a = ref.watch(source);
        await Future<void>.delayed(Duration.zero);
        return a + ref.watch(cell(1));
      });
      final stop = c.listen(first, (_, _) {});
      await settle();
      expect(c.read(first).valueOrNull, 10);
      stop();
      await settle();
      c.set(source.to(1));
      await settle();
      expect(await c.read(first.future), 11);
    });
  });

  group('edges (second review of #70)', () {
    test('invalidate during an unwatched load whose result is already on '
        'its way: a read of the future still gets the new load', () async {
      final c = make();
      final gate = Completer<void>();
      var runs = 0;
      final slow = asyncDerived<int>((ref) async {
        runs++;
        final v = stored;
        if (runs == 1) await gate.future;
        return v;
      });
      c.read(slow);
      stored = 1;
      c.invalidate(slow);
      gate.complete();
      expect(await c.read(slow.future), 1);
      expect(runs, 2);
    });

    test('invalidate during an unwatched load, then a watch: the load '
        'starts again', () async {
      final c = make();
      final gate = Completer<void>();
      var runs = 0;
      final slow = asyncDerived<int>((ref) async {
        runs++;
        final v = stored;
        if (runs == 1) await gate.future;
        return v;
      });
      c.read(slow);
      stored = 1;
      c.invalidate(slow);
      final stop = c.listen(slow, (_, _) {});
      addTearDown(stop);
      gate.complete();
      await settle();
      expect(runs, 2);
      expect(c.read(slow).valueOrNull, 1);
    });

    test('a stream invalidated before its first event, unwatched: that '
        'event is stale, the next read subscribes again', () async {
      final c = make();
      final controllers = <StreamController<int>>[];
      final live = stream<int>((ref) {
        final controller = StreamController<int>();
        ref.onDispose(controller.close);
        controllers.add(controller);
        return controller.stream;
      });
      unawaited(c.read(live.future));
      c.invalidate(live);
      controllers.single.add(0);
      await settle();
      unawaited(c.read(live.future));
      expect(controllers, hasLength(2));
    });
  });

  propertyAsync(
    'INV-67: an unwatched async value runs only on a read or watch, '
    'once, and a read sees its current input',
    (random, describe) async {
      final input = state((ref) => 0);
      var runs = 0;
      final echo = asyncDerived<int>((ref) async {
        runs++;
        return ref.watch(input);
      });
      final c = OrvoContainer();
      expect(await c.read(echo.future), 0);
      final watchers = <void Function()>[];
      var current = 0;
      var stale = false; // the model: changed or invalidated, unwatched
      final steps = <String>[];
      for (var i = 0; i < 30; i++) {
        final before = runs;
        final watched = watchers.isNotEmpty;
        switch (random.nextInt(7)) {
          case 0:
            steps.add('watch');
            watchers.add(c.listen(echo, (_, _) {}));
            await pump();
            expect(runs, before + (!watched && stale ? 1 : 0), reason: 'watch');
            stale = false;
          case 1 when watchers.isNotEmpty:
            steps.add('unwatch');
            watchers.removeAt(random.nextInt(watchers.length))();
            await pump();
            expect(runs, before, reason: 'unwatch');
          case 2:
            current++;
            steps.add('set $current');
            c.set(input.to(current));
            await pump();
            expect(runs, before + (watched ? 1 : 0), reason: 'change');
            if (!watched) stale = true;
          case 3:
            steps.add('invalidate');
            c.invalidate(echo);
            await pump();
            expect(runs, before + (watched ? 1 : 0), reason: 'invalidate');
            if (!watched) stale = true;
          case 4:
            steps.add('read future');
            expect(await c.read(echo.future), current, reason: 'read future');
            expect(runs, before + (stale ? 1 : 0), reason: 'one run');
            stale = false;
          case 5:
            steps.add('read');
            final read = c.read(echo);
            expect(read is AsyncLoading<int>, stale, reason: 'read');
            await pump();
            expect(runs, before + (stale ? 1 : 0), reason: 'one run');
            stale = false;
          default:
            steps.add('wait');
            await pump();
            expect(runs, before, reason: 'wait');
        }
        describe(steps.join(', '));
        if (watchers.isNotEmpty) {
          expect(c.read(echo).valueOrNull, current, reason: 'watched value');
        }
      }
      c.dispose();
    },
  );
}

int? _valueOf(AsyncValue<int> value) => value.valueOrNull;

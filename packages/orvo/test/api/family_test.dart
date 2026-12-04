// ADR-0021: keyed definitions (`family`) and releasing unwatched keyed
// nodes (INV-33, INV-34).
import 'dart:async';

import 'package:orvo/core.dart';
import 'package:test/test.dart';

/// Lets microtasks (and the release check) run.
Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  late OrvoContainer container;
  setUp(() => container = OrvoContainer());
  tearDown(() => container.dispose());

  group('identity (INV-33)', () {
    test('equal keys are one node, other keys are separate', () {
      final counter = family((String id) => state((ref) => 0));
      container.set(counter('a').to(5));
      expect(container.read(counter('a')), 5);
      expect(container.read(counter('b')), 0);
      expect(
        identical(
          container.nodeOf(counter('a')),
          container.nodeOf(counter('a')),
        ),
        isTrue,
      );
    });

    test('record keys compare by value', () {
      var builds = 0;
      final cell = family(((int, int) at) {
        builds++;
        return derived((ref) => at.$1 * 10 + at.$2);
      });
      container.listen(cell((1, 2)), (_, _) {});
      expect(container.read(cell((1, 2))), 12);
      expect(container.read(cell((1, 2))), 12);
      expect(builds, greaterThan(0));
      expect(
        identical(
          container.nodeOf(cell((1, 2))),
          container.nodeOf(cell((1, 2))),
        ),
        isTrue,
      );
    });

    test('a derived family over a state family', () {
      final count = family((String id) => state((ref) => 1));
      final doubled = family(
        (String id) => derived((ref) => ref.watch(count(id)) * 2),
      );
      container.listen(doubled('x'), (_, _) {});
      container.set(count('x').to(4));
      expect(container.read(doubled('x')), 8);
      expect(container.read(doubled('y')), 2);
    });

    test('each key of an async family has its own value; a new key never '
        'shows data of another key (dogfood D3)', () async {
      final item = family((int id) => asyncDerived((ref) async => 'item $id'));
      container.listen(item(1), (_, _) {});
      await settle();
      expect(container.read(item(1)).valueOrNull, 'item 1');
      container.listen(item(2), (_, _) {});
      final second = container.read(item(2));
      expect(second, isA<AsyncLoading<String>>());
      expect(second.valueOrNull, isNull, reason: 'no data from item(1)');
      await settle();
      expect(container.read(item(2)).valueOrNull, 'item 2');
    });

    test('future and refresh work on a key', () async {
      var n = 0;
      final item = family(
        (int id) => asyncDerived((ref) async => '$id#${++n}'),
      );
      container.listen(item(7), (_, _) {});
      expect(await container.read(item(7).future), '7#1');
      unawaited(container.refresh(item(7)));
      expect(await container.read(item(7).future), '7#2');
    });

    test('an override replaces every key of a family', () async {
      final item = family((int id) => asyncDerived((ref) async => 'real $id'));
      final c = OrvoContainer(
        overrides: [
          item.overrideWith((id) => asyncDerived((ref) async => 'fake $id')),
        ],
      );
      addTearDown(c.dispose);
      expect(await c.read(item(3).future), 'fake 3');
    });

    test('a family of actions is rejected', () {
      final save = family((int id) => action((ref, String text) => text));
      expect(() => container.read(save(1)), throwsArgumentError);
    });
  });

  group('release (INV-34)', () {
    test('a key nobody watches any more is released at the end of the '
        'turn and rebuilt on the next read', () async {
      var computes = 0;
      final label = family(
        (int id) => derived((ref) {
          computes++;
          return 'label $id';
        }),
      );
      final stop = container.listen(label(1), (_, _) {});
      expect(computes, 1);
      stop();
      await settle();
      container.listen(label(1), (_, _) {});
      expect(computes, 2, reason: 'released, so computed again');
    });

    test('a released node is disposed (DevTools sees it go)', () async {
      final events = _Events();
      final c = OrvoContainer(observer: events);
      addTearDown(c.dispose);
      final label = family(
        (int id) => derived((ref) => 'label $id', name: 'label($id)'),
      );
      final stop = c.listen(label(1), (_, _) {});
      stop();
      await settle();
      expect(events.disposed, contains('label(1)'));
    });

    test('a watched key stays alive across turns', () async {
      var computes = 0;
      final label = family((int id) => derived((ref) => ++computes));
      container.listen(label(1), (_, _) {});
      await settle();
      await settle();
      container.read(label(1));
      expect(computes, 1);
    });

    test(
      'a key that is only read is released at the end of the turn',
      () async {
        var computes = 0;
        final label = family((int id) => derived((ref) => ++computes));
        expect(container.read(label(1)), 1);
        expect(container.read(label(1)), 1, reason: 'same turn, same node');
        await settle();
        expect(container.read(label(1)), 2);
      },
    );

    test('releasing an async key cancels its running work', () async {
      final cancelled = <int>[];
      final item = family(
        (int id) => asyncDerived((ref) {
          ref.cancelSignal.onCancel(() => cancelled.add(id));
          return Completer<String>().future; // never finishes
        }),
      );
      final stop = container.listen(item(9), (_, _) {});
      stop();
      await settle();
      expect(cancelled, [9]);
    });

    test('a key whose future is awaited is released after its load, and '
        'the awaiter gets the result (INV-32)', () async {
      final gate = Completer<String>();
      final cancelled = <int>[];
      final item = family(
        (int id) => asyncDerived((ref) {
          ref.cancelSignal.onCancel(() => cancelled.add(id));
          return gate.future;
        }),
      );
      final pending = container.read(item(4).future);
      await settle();
      expect(cancelled, isEmpty, reason: 'kept while its future is awaited');
      gate.complete('done');
      expect(await pending, 'done');
      await settle();
      await settle();
      // Released after the load: a new read starts again.
      expect(container.read(item(4)), isA<AsyncLoading<String>>());
    });

    test('a key dropped by a derived node is released, and so are the keys '
        'only it watched', () async {
      final base = family((int id) => state((ref) => id));
      final square = family(
        (int id) => derived((ref) => ref.watch(base(id)) * ref.watch(base(id))),
      );
      final selected = state((ref) => 2);
      final shown = derived((ref) => ref.watch(square(ref.watch(selected))));
      container.listen(shown, (_, _) {});
      container.set(base(2).to(5));
      expect(container.read(shown), 25);
      container.set(selected.to(3));
      expect(container.read(shown), 9);
      await settle();
      // base(2) was released with square(2): it starts from its initial
      // value again.
      expect(container.read(base(2)), 2);
    });

    test('a key watched again before the end of the turn is kept', () async {
      var computes = 0;
      final label = family((int id) => derived((ref) => ++computes));
      final stop = container.listen(label(1), (_, _) {});
      stop();
      container.listen(label(1), (_, _) {});
      await settle();
      container.read(label(1));
      expect(computes, 1);
    });

    test('a key an async node watches again after an await is not released '
        'in between (no refetch when the async node re-runs)', () async {
      var fetches = 0;
      final item = family(
        (int id) => asyncDerived((ref) async {
          fetches++;
          return 'item $id';
        }),
      );
      final ids = asyncDerived((ref) async => [1, 2, 3]);
      final shown = state((ref) => 2);
      final page = asyncDerived((ref) async {
        final count = ref.watch(shown);
        final all = await ref.watch(ids.future);
        await null; // one more hop before the keys are watched again
        return Future.wait([
          for (final id in all.take(count)) ref.watch(item(id).future),
        ]);
      });
      container.listen(page, (_, _) {});
      expect(await container.read(page.future), ['item 1', 'item 2']);
      expect(fetches, 2);
      container.set(shown.to(3)); // page re-runs: drops, then re-watches
      expect(await container.read(page.future), ['item 1', 'item 2', 'item 3']);
      await settle();
      expect(fetches, 3, reason: 'items 1 and 2 were kept');
    });

    test('global definitions are never released', () async {
      var computes = 0;
      final global = derived((ref) => ++computes);
      final stop = container.listen(global, (_, _) {});
      stop();
      await settle();
      container.read(global);
      expect(computes, 1);
    });
  });

  test('recent keys return the same definition; the cache is bounded', () {
    var builds = 0;
    final item = family((int id) {
      builds++;
      return state((ref) => id);
    });
    expect(identical(item(1), item(1)), isTrue);
    expect(builds, 1);
    // Past the bound the cache starts over, and a key is built again.
    for (var k = 2; k <= 1100; k++) {
      item(k);
    }
    item(1);
    expect(builds, 1101);
    // Behaviour is the same with a rebuilt definition: one node per key.
    final container = OrvoContainer();
    addTearDown(container.dispose);
    container.set(item(1).to(5));
    expect(container.read(item(1)), 5);
  });
}

final class _Events implements GraphObserver {
  final List<String> disposed = [];

  @override
  void onEvent(GraphEvent event) {
    if (event is NodeDisposed) disposed.add(event.node!.label);
  }
}

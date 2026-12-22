// INV-69, ADR-0048: setData and optimistic(reload: false) put a write's
// result into cached data without reloading it (#76).
import 'dart:async';

import 'package:orvo/collection.dart';
import 'package:orvo/query.dart';
import 'package:orvo/testing.dart';
import 'package:test/test.dart';

void main() {
  late OrvoContainer container;
  late FakeClock clock;

  setUp(() {
    clock = FakeClock();
    container = testContainer(clock: clock, retry: RetryPolicy.none);
    addTearDown(container.dispose);
  });

  AsyncDerivedDef<PagedList<String>> threePages(void Function() onLoad) =>
      paged<int, String>((ref, page) async {
        onLoad();
        return PageResult(['item $page'], next: page + 1);
      }, first: 0);

  test('a confirmed row change keeps the loaded pages', () async {
    var loads = 0;
    final items = threePages(() => loads++);
    container.listen(items, (_, _) {});
    await settle();
    await container.loadMore(items);
    await container.loadMore(items);
    expect(loads, 3);

    await container.optimistic(
      items,
      (list) => list.withItems(
        (rows) => [
          for (final row in rows) row == 'item 2' ? 'item 2, read' : row,
        ],
      ),
      () async => 'item 2, read',
      reload: false,
    );
    await settle();

    expect(loads, 3);
    expect(container.read(items).requireValue.items, [
      'item 0',
      'item 1',
      'item 2, read',
    ]);
  });

  test('a failed optimistic change with reload: false is undone', () async {
    final count = query<int>((ref) async => 1);
    container.listen(count, (_, _) {});
    await settle();
    await expectLater(
      container.optimistic(
        count,
        (c) => c + 1,
        () async => throw const FormatException('offline'),
        reload: false,
      ),
      throwsFormatException,
    );
    expect(container.read(count).requireValue, 1);
  });

  test('setData changes the data without a load, and it is fresh', () async {
    var loads = 0;
    final profile = query<String>((ref) async {
      loads++;
      return 'Ada';
    }, staleTime: const Duration(minutes: 1));
    final stop = container.listen(profile, (_, _) {});
    await settle();
    final before = (container.read(profile) as AsyncData<String>).updatedAt;
    clock.advance(const Duration(seconds: 30));

    expect(container.setData(profile, (name) => '$name L.'), isTrue);
    final after = container.read(profile) as AsyncData<String>;
    expect(after.value, 'Ada L.');
    expect(after.updatedAt.isAfter(before), isTrue);

    stop();
    clock.advance(const Duration(seconds: 40));
    container.listen(profile, (_, _) {});
    await settle();
    expect(loads, 1, reason: '40 s after setData is within the stale time');
    expect(container.read(profile).requireValue, 'Ada L.');
  });

  test('setData does nothing without data', () async {
    final gate = Completer<String>();
    final profile = query<String>((ref) => gate.future);
    container.listen(profile, (_, _) {});
    expect(container.setData(profile, (name) => 'x'), isFalse);
    expect(container.read(profile), isA<AsyncLoading<String>>());
    gate.complete('Ada');
    await settle();
    expect(container.read(profile).requireValue, 'Ada');
  });

  test('setData does not create a definition nothing read', () async {
    var loads = 0;
    final profile = query<String>((ref) async {
      loads++;
      return 'Ada';
    });
    expect(container.setData(profile, (name) => 'x'), isFalse);
    await settle();
    expect(loads, 0);
    // The first read creates it now and loads the real data.
    expect(container.read(profile), isA<AsyncLoading<String>>());
    await settle();
    expect(container.read(profile).requireValue, 'Ada');
  });

  test('a change made while a load is in flight is in its result, and goes '
      'with the next load', () async {
    final gates = <Completer<int>>[];
    final count = query<int>((ref) {
      final gate = Completer<int>();
      gates.add(gate);
      return gate.future;
    });
    container.listen(count, (_, _) {});
    gates[0].complete(10);
    await settle();
    final reload = container.refresh(count);
    expect(container.setData(count, (c) => c + 1), isTrue);
    expect(container.read(count).valueOrNull, 11);
    gates[1].complete(20);
    await reload;
    expect(container.read(count).requireValue, 21);
    final next = container.refresh(count);
    gates[2].complete(30);
    await next;
    expect(container.read(count).requireValue, 30);
  });

  test('setData on an error keeps the error and updates its data', () async {
    var fail = false;
    final count = query<int>((ref) async {
      if (fail) throw const FormatException('offline');
      return 1;
    });
    container.listen(count, (_, _) {});
    await settle();
    fail = true;
    await container.refresh(count);
    expect(container.setData(count, (c) => c + 1), isTrue);
    expect(
      container.read(count),
      isA<AsyncError<int>>().having((v) => v.valueOrNull, 'data', 2),
    );
  });

  test('setData in a derived computation throws (OV003)', () async {
    final count = query<int>((ref) async => 1);
    container.listen(count, (_, _) {});
    await settle();
    final bad = derived<int>((ref) {
      ref.container.setData(count, (c) => c + 1);
      return 0;
    });
    expect(() => container.read(bad), throwsA(isA<WriteDuringComputeError>()));
  });

  test('setData keeps the loaded pages of a list, also during a page '
      'load', () async {
    var loads = 0;
    final gate = Completer<void>();
    final items = paged<int, String>((ref, page) async {
      loads++;
      if (page == 2) await gate.future;
      return PageResult(['item $page'], next: page + 1);
    }, first: 0);
    container.listen(items, (_, _) {});
    await settle();
    await container.loadMore(items);
    expect(
      container.setData(
        items,
        (list) => list.withItems((rows) => [...rows.map((r) => '$r!')]),
      ),
      isTrue,
    );
    expect(container.read(items).requireValue.items, ['item 0!', 'item 1!']);
    final more = container.loadMore(items);
    container.setData(
      items,
      (list) => list.withItems((rows) => [...rows.map((r) => '$r?')]),
    );
    gate.complete();
    await more;
    expect(loads, 3);
    expect(container.read(items).requireValue.items, [
      'item 0!?',
      'item 1!?',
      'item 2?',
    ]);
  });

  test('optimisticAll with reload: false loads nothing again', () async {
    var loads = 0;
    final a = query<int>((ref) async {
      loads++;
      return 1;
    });
    final b = query<int>((ref) async {
      loads++;
      return 10;
    });
    container
      ..listen(a, (_, _) {})
      ..listen(b, (_, _) {});
    await settle();
    await container.optimisticAll(
      [a.change((v) => v + 1), b.change((v) => v + 1)],
      () async {},
      reload: false,
    );
    await settle();
    expect(loads, 2);
    expect(container.read(a).requireValue, 2);
    expect(container.read(b).requireValue, 11);
  });

  test('a rejected setData in a derived computation changes nothing', () async {
    final count = query<int>((ref) async => 1);
    container.listen(count, (_, _) {});
    await settle();
    final bad = derived<int>((ref) {
      ref.container.setData(count, (c) => c + 1);
      return 0;
    });
    expect(() => container.read(bad), throwsA(isA<WriteDuringComputeError>()));
    container.setData(count, (c) => c + 1);
    expect(container.read(count).requireValue, 2);
  });

  test(
    'setData under a waiting optimistic change counts as just loaded',
    () async {
      var loads = 0;
      final count = query<int>((ref) async {
        loads++;
        return 1;
      }, staleTime: const Duration(minutes: 1));
      final stop = container.listen(count, (_, _) {});
      await settle();
      final request = Completer<void>();
      final pending = container.optimistic(
        count,
        (c) => c + 10,
        () => request.future,
      );
      clock.advance(const Duration(seconds: 30));
      container.setData(count, (c) => c + 1);
      expect(container.read(count).requireValue, 12);
      stop();
      clock.advance(const Duration(seconds: 40));
      container.listen(count, (_, _) {});
      await settle();
      expect(loads, 1, reason: '40 s after setData is within the stale time');
      request.completeError(const FormatException('offline'));
      await expectLater(pending, throwsFormatException);
      expect(container.read(count).requireValue, 2);
    },
  );

  test('a stream error after setData keeps the written data', () async {
    final events = StreamController<int>();
    addTearDown(events.close);
    final live = stream<int>((ref) => events.stream);
    container.listen(live, (_, _) {});
    events.add(1);
    await settle();
    container.setData(live, (_) => 2);
    events.addError(const FormatException('boom'));
    await settle();
    expect(container.read(live).valueOrNull, 2);
  });

  test('a scope does not write into a parent query that depends on what it '
      'overrides', () async {
    final account = state((ref) => 'A');
    final inbox = query<String>((ref) async => 'mail of ${ref.watch(account)}');
    container.listen(inbox, (_, _) {});
    await settle();
    final scope = container.scope(overrides: [account.overrideWithValue('B')]);
    addTearDown(scope.dispose);
    expect(scope.setData(inbox, (_) => 'changed'), isFalse);
    expect(container.read(inbox).requireValue, 'mail of A');
  });

  test('a scope writes into a shared parent query', () async {
    final account = state((ref) => 'A');
    final other = state((ref) => 0);
    final inbox = query<String>((ref) async => 'mail of ${ref.watch(account)}');
    container.listen(inbox, (_, _) {});
    await settle();
    final scope = container.scope(overrides: [other.overrideWithValue(1)]);
    addTearDown(scope.dispose);
    expect(scope.setData(inbox, (_) => 'changed'), isTrue);
    expect(container.read(inbox).requireValue, 'changed');
  });
}

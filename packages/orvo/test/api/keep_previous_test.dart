// INV-70, ADR-0049: with keepPrevious: false, a change of what an async
// value watched drops the old data (#77).
import 'dart:async';

import 'package:orvo/collection.dart';
import 'package:orvo/query.dart';
import 'package:orvo/testing.dart';
import 'package:test/test.dart';

/// The arms the async guide recommends for reloading without a spinner,
/// with the error arm last.
String screen(AsyncValue<String> value) => switch (value) {
  AsyncValue(hasValue: true, :final requireValue) => requireValue,
  AsyncError() => 'error',
  _ => 'spinner',
};

void main() {
  late OrvoContainer container;

  setUp(() {
    container = testContainer(retry: RetryPolicy.none);
    addTearDown(container.dispose);
  });

  test("the next account never sees the previous one's data", () async {
    final account = state<String>((ref) => 'A');
    final inbox = query<String>((ref) async {
      final id = ref.watch(account);
      if (id == 'B') throw const FormatException('offline');
      return 'messages of $id';
    }, keepPrevious: false);
    container.listen(inbox, (_, _) {});
    await settle();
    expect(screen(container.read(inbox)), 'messages of A');

    container.set(account.to('B'));
    expect(screen(container.read(inbox)), 'spinner');
    await settle();
    expect(screen(container.read(inbox)), 'error');
    expect((container.read(inbox) as AsyncError<String>).refetch, isFalse);
  });

  test('a refresh keeps the data', () async {
    final inbox = query<String>((ref) async => 'messages', keepPrevious: false);
    container.listen(inbox, (_, _) {});
    await settle();
    final reload = container.refresh(inbox);
    expect(
      container.read(inbox),
      isA<AsyncLoading<String>>()
          .having((v) => v.valueOrNull, 'previous', 'messages')
          .having((v) => v.refetch, 'refetch', isTrue),
    );
    await reload;
  });

  test('an invalidation of a watched value keeps the data', () async {
    final inbox = query<String>((ref) async => 'messages', keepPrevious: false);
    container.listen(inbox, (_, _) {});
    await settle();
    container.invalidate(inbox);
    expect(container.read(inbox).valueOrNull, 'messages');
    await settle();
  });

  test('no value between an input change and the new data carries the old '
      'data, retries included', () async {
    final retrying = testContainer(
      retry: const RetryPolicy.exponential(minDelay: Duration(milliseconds: 1)),
    );
    addTearDown(retrying.dispose);
    final account = state<String>((ref) => 'A');
    var bLoads = 0;
    final inbox = query<String>((ref) async {
      final id = ref.watch(account);
      if (id == 'B' && ++bLoads < 3) throw const FormatException('flaky');
      return 'messages of $id';
    }, keepPrevious: false);
    final values = record(retrying, inbox);
    addTearDown(values.stop);
    await settle();
    retrying.set(account.to('B'));
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(retrying.read(inbox).valueOrNull, 'messages of B');
    final afterSwitch = values.values.skipWhile(
      (v) => v.valueOrNull != 'messages of A',
    );
    expect(
      afterSwitch.where((v) => v.valueOrNull == 'messages of A').length,
      1,
      reason: 'only the A data itself, before the switch',
    );
    expect(
      afterSwitch.whereType<AsyncLoading<String>>().length,
      greaterThan(1),
    );
  });

  test('by default the old data is kept (INV-30)', () async {
    final account = state<String>((ref) => 'A');
    final inbox = query<String>(
      (ref) async => 'messages of ${ref.watch(account)}',
    );
    container.listen(inbox, (_, _) {});
    await settle();
    container.set(account.to('B'));
    expect(
      container.read(inbox),
      isA<AsyncLoading<String>>()
          .having((v) => v.valueOrNull, 'previous', 'messages of A')
          .having((v) => v.refetch, 'refetch', isFalse),
    );
    await settle();
  });

  test('AsyncError.refetch tells a failed refresh from a failed input '
      'change', () async {
    final account = state<String>((ref) => 'A');
    var fail = false;
    final inbox = query<String>((ref) async {
      final id = ref.watch(account);
      if (fail) throw const FormatException('offline');
      return 'messages of $id';
    });
    container.listen(inbox, (_, _) {});
    await settle();
    fail = true;
    await container.refresh(inbox);
    expect(
      container.read(inbox),
      isA<AsyncError<String>>()
          .having((v) => v.refetch, 'refetch', isTrue)
          .having((v) => v.valueOrNull, 'previous', 'messages of A'),
    );
    container.set(account.to('B'));
    await settle();
    expect(
      container.read(inbox),
      isA<AsyncError<String>>().having((v) => v.refetch, 'refetch', isFalse),
    );
  });

  test('asyncDerived and paged take keepPrevious too', () async {
    final term = state<String>((ref) => 'a');
    final gate = Completer<void>();
    final one = asyncDerived<String>((ref) async {
      final t = ref.watch(term);
      if (t == 'b') await gate.future;
      return t;
    }, keepPrevious: false);
    final many = paged<int, String>(
      (ref, page) async {
        final t = ref.watch(term);
        if (t == 'b') await gate.future;
        return PageResult([t]);
      },
      first: 0,
      keepPrevious: false,
    );
    container
      ..listen(one, (_, _) {})
      ..listen(many, (_, _) {});
    await settle();
    expect(container.read(one).valueOrNull, 'a');
    expect(container.read(many).valueOrNull?.items, ['a']);
    container.set(term.to('b'));
    expect(container.read(one).hasValue, isFalse);
    expect(container.read(many).hasValue, isFalse);
    gate.complete();
    await settle();
    expect(container.read(one).valueOrNull, 'b');
    expect(container.read(many).valueOrNull?.items, ['b']);
  });

  test('an unwatched value that went stale shows no old data when read '
      '(ADR-0046)', () async {
    final account = state<String>((ref) => 'A');
    final inbox = asyncDerived<String>(
      (ref) async => 'messages of ${ref.watch(account)}',
      keepPrevious: false,
    );
    final stop = container.listen(inbox, (_, _) {});
    await settle();
    stop();
    container.set(account.to('B'));
    expect(container.read(inbox).hasValue, isFalse);
    await settle();
    expect(container.read(inbox).valueOrNull, 'messages of B');
  });

  test('a refresh after an input changed while nothing watched drops the '
      'old data', () async {
    final account = state<String>((ref) => 'A');
    final gate = Completer<void>();
    final inbox = asyncDerived<String>((ref) async {
      final id = ref.watch(account);
      if (id == 'B') await gate.future;
      return 'messages of $id';
    }, keepPrevious: false);
    final stop = container.listen(inbox, (_, _) {});
    await settle();
    stop();
    container.set(account.to('B'));
    final reload = container.refresh(inbox);
    expect(container.read(inbox).hasValue, isFalse);
    gate.complete();
    await reload;
    expect(container.read(inbox).valueOrNull, 'messages of B');
  });
}

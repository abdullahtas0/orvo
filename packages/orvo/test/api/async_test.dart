// asyncDerived and AsyncValue (Phase 0.x P3; ADR-0008, ADR-0010,
// INV-22, INV-30, INV-31). Races are driven step by step with completers.
import 'dart:async';

import 'package:orvo/core.dart';
import 'package:test/test.dart';

Future<void> settle() => Future<void>.delayed(Duration.zero);

final DateTime t0 = DateTime.utc(2026, 12, 1, 12);

void main() {
  late OrvoContainer container;
  setUp(() => container = OrvoContainer(clock: () => t0));
  tearDown(() => container.dispose());

  test('starts loading, then holds the data with the clock time', () async {
    final greeting = asyncDerived((ref) async => 'hello');
    expect(container.read(greeting), const AsyncLoading<String>());
    await settle();
    final value = container.read(greeting);
    expect(value, isA<AsyncData<String>>());
    expect((value as AsyncData<String>).value, 'hello');
    expect(value.updatedAt, t0);
  });

  test(
    'INV-30: a dependency change keeps the old data while loading',
    () async {
      final id = state((ref) => 1);
      final completers = <int, Completer<String>>{};
      final user = asyncDerived((ref) {
        final current = ref.watch(id);
        return (completers[current] = Completer<String>()).future;
      });
      container.read(user);
      completers[1]!.complete('one');
      await settle();

      container.set(id.to(2));
      final refreshing = container.read(user);
      expect(refreshing.isLoading, isTrue);
      expect(refreshing.isRefreshing, isTrue);
      expect(refreshing.valueOrNull, 'one');

      completers[2]!.complete('two');
      await settle();
      expect(container.read(user).valueOrNull, 'two');
    },
  );

  test('INV-22: a slow older run never overwrites a newer result', () async {
    final id = state((ref) => 1);
    final completers = <int, Completer<String>>{};
    final user = asyncDerived((ref) {
      final current = ref.watch(id);
      return (completers[current] = Completer<String>()).future;
    });
    container.read(user);
    container.set(id.to(2));
    // The newer run finishes first, the older one afterwards.
    completers[2]!.complete('two');
    await settle();
    completers[1]!.complete('one (stale)');
    await settle();
    expect(container.read(user).valueOrNull, 'two');
  });

  test('a superseded run gets its cancel signal; so does dispose', () async {
    final id = state((ref) => 1);
    final signals = <CancelSignal>[];
    final work = asyncDerived((ref) {
      ref.watch(id);
      signals.add(ref.cancelSignal);
      return Completer<int>().future;
    });
    container.read(work);
    container.set(id.to(2));
    expect(signals[0].isCancelled, isTrue);
    expect(signals[1].isCancelled, isFalse);
    container.dispose();
    expect(signals[1].isCancelled, isTrue);
  });

  test(
    'INV-31: an error keeps the previous data and the graph recovers',
    () async {
      final id = state((ref) => 1);
      final user = asyncDerived((ref) async {
        final current = ref.watch(id);
        if (current == 2) throw StateError('not found');
        return 'user $current';
      });
      // Watched: an unwatched value waits for the next read (INV-67).
      container.listen(user, (_, _) {});
      await settle();
      container.set(id.to(2));
      await settle();
      final failed = container.read(user);
      expect(failed, isA<AsyncError<String>>());
      expect(failed.error, isA<StateError>());
      expect(failed.valueOrNull, 'user 1');

      container.set(id.to(3));
      await settle();
      expect(container.read(user).valueOrNull, 'user 3');
    },
  );

  test('a synchronous throw becomes an AsyncError', () async {
    final bad = asyncDerived<int>((ref) => throw ArgumentError('sync'));
    container.read(bad);
    await settle();
    expect(container.read(bad).error, isA<ArgumentError>());
  });

  test('reads after an await are dependencies too', () async {
    final a = state((ref) => 1);
    final b = state((ref) => 10);
    var runs = 0;
    final sum = asyncDerived((ref) async {
      runs++;
      final first = ref.watch(a);
      await Future<void>.delayed(Duration.zero);
      return first + ref.watch(b); // read after the await
    });
    container.listen(sum, (_, _) {});
    await settle();
    await settle();
    expect(container.read(sum).valueOrNull, 11);

    container.set(b.to(20));
    await settle();
    await settle();
    expect(runs, 2, reason: 'b was watched after the await');
    expect(container.read(sum).valueOrNull, 21);
  });

  test('a stale run\'s reads after an await are not dependencies', () async {
    final a = state((ref) => 1);
    final b = state((ref) => 10);
    final gate = Completer<void>();
    var runs = 0;
    final work = asyncDerived((ref) async {
      runs++;
      final current = ref.watch(a);
      if (current == 1) {
        await gate.future;
        ref.watch(b); // run 1 is stale by now
      }
      return current;
    });
    container.read(work);
    container.set(a.to(2)); // run 2 supersedes run 1
    await settle();
    gate.complete();
    await settle();
    container.set(b.to(99));
    await settle();
    expect(runs, 2, reason: 'b was only read by the stale run');
  });

  test('refresh runs the work again and keeps the data meanwhile', () async {
    var calls = 0;
    final counterFromServer = asyncDerived((ref) async => ++calls);
    container.read(counterFromServer);
    await settle();
    unawaited(container.refresh(counterFromServer));
    expect(container.read(counterFromServer).isRefreshing, isTrue);
    await settle();
    expect(container.read(counterFromServer).valueOrNull, 2);
  });

  test('listeners see loading, then data', () async {
    final value = asyncDerived((ref) async => 42);
    final seen = <AsyncValue<int>>[];
    container.listen(value, (_, next) => seen.add(next), fireImmediately: true);
    await settle();
    expect(seen.map((v) => v.runtimeType.toString()), [
      'AsyncLoading<int>',
      'AsyncData<int>',
    ]);
  });

  test('overrideWith replaces the work', () async {
    final remote = asyncDerived((ref) async => 'real');
    final c = OrvoContainer(overrides: [remote.overrideWith((ref) => 'fake')]);
    addTearDown(c.dispose);
    c.read(remote);
    await settle();
    expect(c.read(remote).valueOrNull, 'fake');
  });

  group('AsyncValue equality (ADR-0008)', () {
    test('data ignores updatedAt, error ignores the stack trace', () {
      expect(
        AsyncData(1, updatedAt: t0),
        AsyncData(1, updatedAt: t0.add(const Duration(days: 1))),
      );
      final error = StateError('x');
      expect(
        AsyncError<int>(error, StackTrace.empty),
        AsyncError<int>(error, StackTrace.current),
      );
      expect(const AsyncIdle<int>(), const AsyncIdle<int>());
      expect(const AsyncIdle<int>().hasValue, isFalse);
    });
  });

  test('CancelSignal runs callbacks once, also when added late', () {
    final signal = CancelSignal();
    final calls = <String>[];
    signal.onCancel(() => calls.add('early'));
    signal
      ..cancel()
      ..cancel();
    signal.onCancel(() => calls.add('late'));
    expect(calls, ['early', 'late']);
    expect(signal.whenCancelled, completes);
  });

  test('ADR-0015: the result of a load is linked to the write that started '
      'it, across the await', () async {
    final events = <GraphEvent>[];
    final c = OrvoContainer(observer: _Collect(events));
    addTearDown(c.dispose);
    final id = state((ref) => 1, name: 'id');
    final user = asyncDerived((ref) async {
      final current = ref.watch(id);
      await Future<void>.delayed(Duration.zero);
      return 'user $current';
    }, name: 'user');
    c.listen(user, (_, _) {});
    await settle();
    await settle();
    events.clear();

    c.set(id.to(2));
    await settle();
    await settle();

    final writes = events.whereType<SourceWritten>().toList();
    final idWrite = writes.firstWhere((w) => w.node!.label == 'id');
    final userWrites = writes.where((w) => w.node!.label == 'user').toList();
    // Loading (inside the run) and data (after the await).
    expect(userWrites, hasLength(2));
    for (final w in userWrites) {
      expect(w.causedBy, idWrite.writeId);
      expect(w.writer?.label, 'async(user)');
    }
  });
}

final class _Collect implements GraphObserver {
  _Collect(this.events);
  final List<GraphEvent> events;

  @override
  void onEvent(GraphEvent event) => events.add(event);
}

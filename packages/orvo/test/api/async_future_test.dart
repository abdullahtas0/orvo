// ADR-0020 / INV-32: awaiting an async node's result with `def.future`.
import 'dart:async';

import 'package:orvo/core.dart';
import 'package:test/test.dart';

Future<void> settle() => Future<void>.delayed(Duration.zero);

/// A controllable async source: each run waits for [complete] or [fail].
final class Gate<T> {
  final List<Completer<T>> runs = [];

  Future<T> next() {
    final c = Completer<T>();
    runs.add(c);
    return c.future;
  }

  void complete(T value, [int run = -1]) =>
      runs[run < 0 ? runs.length + run : run].complete(value);
  void fail(Object error, [int run = -1]) =>
      runs[run < 0 ? runs.length + run : run].completeError(error);
}

void main() {
  group('with a deferring scheduler', deferredSchedulerTests);

  late OrvoContainer container;
  setUp(() => container = OrvoContainer());
  tearDown(() => container.dispose());

  test('an async node awaits another async node', () async {
    final ids = asyncDerived((ref) async => [1, 2, 3], name: 'ids');
    final doubled = asyncDerived(
      (ref) async => [for (final id in await ref.watch(ids.future)) id * 2],
      name: 'doubled',
    );
    expect(container.read(doubled), isA<AsyncLoading<List<int>>>());
    await settle();
    await settle();
    expect(container.read(doubled).valueOrNull, [2, 4, 6]);
  });

  test('refreshing the source re-runs the dependent, which keeps its '
      'previous data while loading (INV-30)', () async {
    var version = 0;
    final source = asyncDerived((ref) async => ++version);
    final runs = <int>[];
    final dependent = asyncDerived((ref) async {
      final v = await ref.watch(source.future);
      runs.add(v);
      return 'v$v';
    });
    container.listen(dependent, (_, _) {});
    await settle();
    await settle();
    expect(container.read(dependent).valueOrNull, 'v1');

    unawaited(container.refresh(source));
    final loading = container.read(dependent);
    expect(loading, isA<AsyncLoading<String>>());
    expect(loading.valueOrNull, 'v1');
    await settle();
    await settle();
    expect(container.read(dependent).valueOrNull, 'v2');
    expect(runs, [1, 2]);
  });

  test('a state change upstream flows through the awaited source', () async {
    final page = state((ref) => 1);
    final source = asyncDerived((ref) async => ref.watch(page) * 10);
    final dependent = asyncDerived(
      (ref) async => (await ref.watch(source.future)) + 1,
    );
    container.listen(dependent, (_, _) {});
    await settle();
    await settle();
    expect(container.read(dependent).valueOrNull, 11);
    container.set(page.to(2));
    await settle();
    await settle();
    expect(container.read(dependent).valueOrNull, 21);
  });

  test("the source's error becomes the dependent's error (INV-31)", () async {
    final source = asyncDerived<int>((ref) async => throw StateError('down'));
    final dependent = asyncDerived(
      (ref) async => await ref.watch(source.future) + 1,
    );
    container.listen(dependent, (_, _) {});
    await settle();
    await settle();
    final value = container.read(dependent);
    expect(value, isA<AsyncError<int>>());
    expect(value.error, isA<StateError>());
  });

  test('INV-32: the future of a loading period completes with the latest '
      'run, even when earlier runs were superseded', () async {
    final gate = Gate<int>();
    final input = state((ref) => 0);
    final source = asyncDerived((ref) {
      ref.watch(input);
      return gate.next();
    });
    container.listen(source, (_, _) {});
    final first = container.read(source.future);
    container.set(input.to(1)); // supersedes run 0
    expect(gate.runs, hasLength(2));
    expect(
      identical(container.read(source.future), first),
      isTrue,
      reason: 'same loading period, same future',
    );
    gate.complete(99, 0); // stale result: ignored
    gate.complete(7, 1);
    expect(await first, 7);
  });

  test('a new loading period gives a new future; a settled one is '
      'already complete', () async {
    var n = 0;
    final source = asyncDerived((ref) async => ++n);
    container.listen(source, (_, _) {});
    final first = container.read(source.future);
    expect(await first, 1);
    expect(identical(container.read(source.future), first), isTrue);
    unawaited(container.refresh(source));
    final second = container.read(source.future);
    expect(identical(second, first), isFalse);
    expect(await second, 2);
  });

  test('a widget-style caller can await a refresh', () async {
    var n = 0;
    final source = asyncDerived((ref) async => ++n);
    container.listen(source, (_, _) {});
    await container.read(source.future);
    unawaited(container.refresh(source));
    expect(await container.read(source.future), 2);
  });

  test('a failure nobody awaits is not reported to the zone', () async {
    final errors = <Object>[];
    await runZonedGuarded(() async {
      final c = OrvoContainer();
      final source = asyncDerived<int>((ref) async => throw StateError('x'));
      c.listen(source, (_, _) {});
      unawaited(c.read(source.future)); // created, never awaited
      await settle();
      await settle();
      expect(c.read(source), isA<AsyncError<int>>());
      c.dispose();
    }, (error, _) => errors.add(error));
    expect(errors, isEmpty);
  });

  test('INV-32: disposing the container completes a pending future with '
      'DisposedNodeError', () async {
    final c = OrvoContainer();
    final source = asyncDerived((ref) => Completer<int>().future);
    final pending = c.read(source.future);
    c.dispose();
    await expectLater(pending, throwsA(isA<DisposedNodeError>()));
  });

  test('the dependent run is cancelled when the source reloads; the '
      'source run is not cancelled by its consumers', () async {
    final gate = Gate<int>();
    var sourceCancelled = 0;
    final source = asyncDerived((ref) {
      ref.cancelSignal.onCancel(() => sourceCancelled++);
      return gate.next();
    });
    final input = state((ref) => 0);
    final cancelled = <int>[];
    final dependent = asyncDerived((ref) async {
      final i = ref.watch(input);
      ref.cancelSignal.onCancel(() => cancelled.add(i));
      return await ref.watch(source.future) + i;
    });
    container.listen(dependent, (_, _) {});
    container.set(input.to(1)); // dependent re-runs, source keeps running
    expect(cancelled, [0]);
    expect(sourceCancelled, 0);
    gate.complete(10);
    await settle();
    await settle();
    expect(container.read(dependent).valueOrNull, 11);
  });

  test('an override of the async definition applies to its future', () async {
    final source = asyncDerived((ref) async => 1);
    final c = OrvoContainer(
      overrides: [source.overrideWith((ref) async => 42)],
    );
    addTearDown(c.dispose);
    expect(await c.read(source.future), 42);
  });

  test('several async nodes combine with a record .wait (ADR-0009, 1.0 '
      'decision)', () async {
    final user = asyncDerived((ref) async => 'ada');
    final settings = asyncDerived((ref) async => 3);
    final combined = asyncDerived((ref) async {
      final (name, level) = await (
        ref.watch(user.future),
        ref.watch(settings.future),
      ).wait;
      return '$name:$level';
    });
    container.listen(combined, (_, _) {});
    expect(await container.read(combined.future), 'ada:3');

    final failing = asyncDerived<int>((ref) async => throw StateError('x'));
    final both = asyncDerived((ref) async {
      final (name, value) = await (
        ref.watch(user.future),
        ref.watch(failing.future),
      ).wait;
      return '$name$value';
    });
    container.listen(both, (_, _) {});
    await settle();
    await settle();
    expect(
      container.read(both).error,
      isA<ParallelWaitError<Object?, Object?>>(),
    );
  });

  test('the future definition is stable and named after its source', () {
    final source = asyncDerived((ref) async => 1, name: 'user');
    expect(identical(source.future, source.future), isTrue);
    expect(source.future.name, 'user.future');
  });
}

// Reads are never deferred (ADR-0007), also for async nodes: with a
// deferring scheduler (Flutter's runs effects in a microtask), a read right
// after a change must already see the new run, not the previous result.
void deferredSchedulerTests() {
  late OrvoContainer container;
  setUp(() => container = OrvoContainer(scheduler: const MicrotaskScheduler()));
  tearDown(() => container.dispose());

  test('reading the future right after refresh awaits the new run', () async {
    var n = 0;
    final source = asyncDerived((ref) async => ++n);
    container.listen(source, (_, _) {});
    expect(await container.read(source.future), 1);
    unawaited(container.refresh(source));
    expect(await container.read(source.future), 2);
  });

  test('reading right after a dependency changed shows loading, then the '
      'new result through the future', () async {
    final query = state((ref) => 'a');
    final results = asyncDerived(
      (ref) async => 'results for ${ref.watch(query)}',
    );
    container.listen(results, (_, _) {});
    expect(await container.read(results.future), 'results for a');
    container.set(query.to('b'));
    expect(container.read(results), isA<AsyncLoading<String>>());
    expect(await container.read(results.future), 'results for b');
  });

  test('reading a dependent right after its upstream was refreshed awaits '
      'the new upstream run (transitive)', () async {
    var n = 0;
    final ids = asyncDerived((ref) async => ++n);
    final stories = asyncDerived(
      (ref) async => 'stories for ${await ref.watch(ids.future)}',
    );
    container.listen(stories, (_, _) {});
    expect(await container.read(stories.future), 'stories for 1');
    unawaited(container.refresh(ids));
    expect(container.read(stories), isA<AsyncLoading<String>>());
    expect(await container.read(stories.future), 'stories for 2');
  });

  test('a chain of three async nodes catches up from the top', () async {
    final input = state((ref) => 1);
    final a = asyncDerived((ref) async => ref.watch(input));
    final b = asyncDerived((ref) async => await ref.watch(a.future) * 10);
    final c = asyncDerived((ref) async => await ref.watch(b.future) + 1);
    container.listen(c, (_, _) {});
    expect(await container.read(c.future), 11);
    container.set(input.to(2));
    expect(await container.read(c.future), 21);
  });

  test('catching up runs the upstream first even when the downstream was '
      'created first (it reads the upstream only after an await)', () async {
    final input = state((ref) => 1);
    final a = asyncDerived((ref) async => ref.watch(input), name: 'a');
    final b = asyncDerived((ref) async {
      await null;
      return await ref.watch(a.future) * 10;
    }, name: 'b');
    container.listen(b, (_, _) {});
    expect(await container.read(b.future), 10);
    container.set(input.to(2));
    expect(await container.read(b.future), 20);
  });

  test('upstream reached only through a derived node is caught up '
      'first', () async {
    final input = state((ref) => 1);
    final a = asyncDerived((ref) async => ref.watch(input), name: 'a');
    // Only settled data counts; loading is -1.
    final settled = derived(
      (ref) => switch (ref.watch(a)) {
        AsyncData(:final value) => value,
        _ => -1,
      },
    );
    final b = asyncDerived((ref) async {
      await null; // b is created before a
      return ref.watch(settled) * 10;
    }, name: 'b');
    container.listen(b, (_, _) {});
    await settle();
    await settle();
    expect(container.read(b).valueOrNull, 10);
    container.set(input.to(3));
    // a started loading, so settled is -1 and b is running again.
    expect(container.read(b), isA<AsyncLoading<int>>());
  });

  test('a derived value over an async node is current right after a '
      'change', () async {
    final query = state((ref) => 'a');
    final results = asyncDerived((ref) async => ref.watch(query));
    final loading = derived((ref) => ref.watch(results).isLoading);
    container.listen(loading, (_, _) {});
    await container.read(results.future);
    expect(container.read(loading), isFalse);
    container.set(query.to('b'));
    expect(container.read(loading), isTrue);
  });
}

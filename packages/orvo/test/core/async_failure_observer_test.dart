// INV-68, ADR-0047: failed async work reaches the observer (#75).
import 'dart:async';

import 'package:orvo/collection.dart';
import 'package:orvo/query.dart';
import 'package:orvo/testing.dart';
import 'package:test/test.dart';

final class Failures implements GraphObserver {
  final events = <ComputationFailed>[];

  List<Object> get errors => [for (final e in events) e.error];

  @override
  void onEvent(GraphEvent event) {
    if (event is ComputationFailed) events.add(event);
  }
}

void main() {
  late Failures failures;
  late OrvoContainer container;

  setUp(() {
    failures = Failures();
    container = testContainer(observer: failures, retry: RetryPolicy.none);
    addTearDown(container.dispose);
  });

  test('derived', () {
    final def = derived<int>((ref) => throw const FormatException('boom'));
    expect(() => container.read(def), throwsFormatException);
    expect(failures.errors, hasLength(1));
    expect(failures.events.single.source, FailureSource.computation);
    expect(failures.events.single.willRetry, isFalse);
  });

  test('query', () async {
    final def = query<int>(
      (ref) async => throw const FormatException('boom'),
      name: 'inbox',
    );
    container.listen(def, (_, _) {});
    await settle();
    expect(container.read(def), isA<AsyncError<int>>());
    expect(failures.errors, hasLength(1));
    final event = failures.events.single;
    expect(event.source, FailureSource.load);
    expect(event.willRetry, isFalse);
    expect(event.error, isFormatException);
    expect(event.node!.label, 'inbox');
  });

  test('action', () async {
    final def = task<void>((ref) async => throw const FormatException('boom'));
    await container.trigger(def);
    expect(container.read(def), isA<AsyncError<void>>());
    expect(failures.errors, hasLength(1));
    expect(failures.events.single.source, FailureSource.action);
  });

  test('next page of a paged list', () async {
    final def = paged<int, int>(
      (ref, page) async => page == 0
          ? const PageResult([1], next: 1)
          : throw const FormatException('boom'),
      first: 0,
    );
    container.listen(def, (_, _) {});
    await settle();
    await container.loadMore(def);
    expect(container.read(def).requireValue.loadMoreError, isFormatException);
    expect(failures.errors, hasLength(1));
    expect(failures.events.single.source, FailureSource.page);
  });

  test('plain asyncDerived', () async {
    final def = asyncDerived<int>(
      (ref) async => throw const FormatException('boom'),
    );
    container.listen(def, (_, _) {});
    await settle();
    expect(failures.events.single.source, FailureSource.load);
  });

  test('a retried query reports every attempt, the last without '
      'willRetry', () async {
    final retrying = testContainer(observer: failures);
    addTearDown(retrying.dispose);
    final def = query<int>(
      (ref) async => throw const FormatException('flaky'),
      retry: const RetryPolicy.exponential(
        maxRetries: 2,
        minDelay: Duration(milliseconds: 1),
      ),
    );
    retrying.listen(def, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(retrying.read(def), isA<AsyncError<int>>());
    expect([for (final e in failures.events) e.willRetry], [true, true, false]);
    expect([for (final e in failures.events) e.retryCount], [0, 1, 2]);
  });

  test('a load that recovers after a retry reports only the failed '
      'attempt', () async {
    final retrying = testContainer(observer: failures);
    addTearDown(retrying.dispose);
    var loads = 0;
    final def = query<int>(
      (ref) async {
        if (++loads == 1) throw const FormatException('flaky');
        return 1;
      },
      retry: const RetryPolicy.exponential(minDelay: Duration(milliseconds: 1)),
    );
    retrying.listen(def, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(retrying.read(def), isA<AsyncData<int>>());
    expect(failures.events, hasLength(1));
    expect(failures.events.single.willRetry, isTrue);
  });

  test('a superseded load is not reported', () async {
    final input = state<int>((ref) => 0);
    final gates = <int, Completer<int>>{};
    final def = query<int>((ref) {
      final i = ref.watch(input);
      return (gates[i] = Completer<int>()).future;
    });
    container.listen(def, (_, _) {});
    await settle();
    container.set(input.to(1));
    await settle();
    gates[0]!.completeError(const FormatException('old'));
    gates[1]!.complete(1);
    await settle();
    expect(container.read(def), isA<AsyncData<int>>());
    expect(failures.events, isEmpty);
  });

  test('a cancelled action run is not reported', () async {
    final gates = <Completer<void>>[];
    final def = task<void>((ref) {
      final gate = Completer<void>();
      gates.add(gate);
      return gate.future;
    }, concurrency: Concurrency.restart);
    final first = container.attemptTrigger(def);
    await settle();
    final second = container.trigger(def);
    await settle();
    gates[0].completeError(const FormatException('old'));
    gates[1].complete();
    expect(await first, isA<ActionSkipped<void>>());
    await second;
    expect(failures.events, isEmpty);
  });

  test('a stream error', () async {
    final def = stream<int>(
      (ref) => Stream<int>.error(const FormatException('boom')),
    );
    container.listen(def, (_, _) {});
    await settle();
    expect(container.read(def), isA<AsyncError<int>>());
    expect(failures.events.single.source, FailureSource.load);
  });

  test('a stream that ends without an event', () async {
    final def = stream<int>((ref) => const Stream<int>.empty());
    container.listen(def, (_, _) {});
    await settle();
    expect(failures.events.single.error, isStateError);
  });

  test('a sensitive query is reported as sensitive', () async {
    final def = query<int>(
      (ref) async => throw const FormatException('secret'),
      sensitive: true,
    );
    container.listen(def, (_, _) {});
    await settle();
    expect(failures.events.single.node!.sensitive, isTrue);
  });

  test('a next page failure has no retry count of its own', () async {
    final retrying = testContainer(observer: failures);
    addTearDown(retrying.dispose);
    var firstLoads = 0;
    final def = paged<int, int>(
      (ref, page) async {
        if (page == 0) {
          if (++firstLoads == 1) throw const FormatException('flaky');
          return const PageResult([1], next: 1);
        }
        throw const FormatException('boom');
      },
      first: 0,
      retry: const RetryPolicy.exponential(minDelay: Duration(milliseconds: 1)),
    );
    retrying.listen(def, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await retrying.loadMore(def);
    final page = failures.events.last;
    expect(page.source, FailureSource.page);
    expect(page.retryCount, 0);
  });
}

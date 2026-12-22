// INV-71, ADR-0050: a paged list's first page is retried, and an unwatched
// list is released after its cache time (#78).
import 'package:orvo/collection.dart';
import 'package:orvo/query.dart';
import 'package:orvo/testing.dart';
import 'package:test/test.dart';

void main() {
  test('the container retry policy covers the first page of a list', () async {
    final container = testContainer(
      retry: const RetryPolicy.exponential(minDelay: Duration(milliseconds: 1)),
    );
    addTearDown(container.dispose);
    var queryLoads = 0;
    var pagedLoads = 0;
    final one = query<int>((ref) async {
      if (++queryLoads == 1) throw const FormatException('flaky');
      return 1;
    });
    final many = paged<int, int>((ref, page) async {
      if (++pagedLoads == 1) throw const FormatException('flaky');
      return const PageResult([1]);
    }, first: 0);
    container
      ..listen(one, (_, _) {})
      ..listen(many, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(container.read(one), isA<AsyncData<int>>());
    expect(container.read(many).hasValue, isTrue);
    expect(pagedLoads, 2);
  });

  test('without a container policy, the default exponential policy '
      'retries', () async {
    final container = testContainer();
    addTearDown(container.dispose);
    var loads = 0;
    final many = paged<int, int>((ref, page) async {
      if (++loads == 1) throw const FormatException('flaky');
      return const PageResult([1]);
    }, first: 0);
    final values = record(container, many);
    addTearDown(values.stop);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      values.values.whereType<AsyncLoading<PagedList<int>>>().last.retryCount,
      1,
    );
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(container.read(many).hasValue, isTrue);
  });

  test('an unwatched list is released after the default cache time', () async {
    final container = testContainer(
      queryDefaults: const QueryDefaults(cacheTime: Duration.zero),
    );
    addTearDown(container.dispose);
    final one = query<int>((ref) async => 1);
    final many = paged<int, int>(
      (ref, page) async => const PageResult([1]),
      first: 0,
    );
    final stops = [
      container.listen(one, (_, _) {}),
      container.listen(many, (_, _) {}),
    ];
    await settle();
    for (final stop in stops) {
      stop();
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(container.read(one).hasValue, isFalse);
    expect(container.read(many).hasValue, isFalse);
  });

  test('its own retry policy overrides the container one', () async {
    final container = testContainer(
      retry: const RetryPolicy.exponential(minDelay: Duration(milliseconds: 1)),
    );
    addTearDown(container.dispose);
    var loads = 0;
    final many = paged<int, int>(
      (ref, page) async {
        loads++;
        throw const FormatException('down');
      },
      first: 0,
      retry: RetryPolicy.none,
    );
    container.listen(many, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(container.read(many), isA<AsyncError<PagedList<int>>>());
    expect(loads, 1);
  });

  test('keepAlive keeps an unwatched list', () async {
    final container = testContainer(
      queryDefaults: const QueryDefaults(cacheTime: Duration.zero),
    );
    addTearDown(container.dispose);
    var loads = 0;
    final many = paged<int, int>(
      (ref, page) async {
        loads++;
        return const PageResult([1]);
      },
      first: 0,
      keepAlive: true,
    );
    final stop = container.listen(many, (_, _) {});
    await settle();
    stop();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(many).hasValue, isTrue);
    expect(loads, 1);
  });

  test('a list in a family is kept for its cache time', () async {
    final container = testContainer();
    addTearDown(container.dispose);
    var loads = 0;
    final lists = family(
      (String term) => paged<int, String>(
        (ref, page) async {
          loads++;
          return PageResult([term]);
        },
        first: 0,
        cacheTime: const Duration(milliseconds: 40),
      ),
    );
    final stop = container.listen(lists('a'), (_, _) {});
    await settle();
    stop();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(container.read(lists('a')).hasValue, isTrue);
    expect(loads, 1);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(container.read(lists('a')).hasValue, isFalse);
  });

  test('a failed next page is not retried by itself', () async {
    final container = testContainer(
      retry: const RetryPolicy.exponential(minDelay: Duration(milliseconds: 1)),
    );
    addTearDown(container.dispose);
    var pageLoads = 0;
    final many = paged<int, int>((ref, page) async {
      if (page == 0) return const PageResult([1], next: 1);
      pageLoads++;
      throw const FormatException('flaky');
    }, first: 0);
    container.listen(many, (_, _) {});
    await settle();
    await container.loadMore(many);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(pageLoads, 1);
    expect(container.read(many).requireValue.loadMoreError, isFormatException);
  });

  test('a retry waits for the next watcher (INV-37)', () async {
    // A wide margin: on the web, settle() can take tens of milliseconds.
    final container = testContainer(
      retry: const RetryPolicy.exponential(
        minDelay: Duration(milliseconds: 300),
      ),
    );
    addTearDown(container.dispose);
    var loads = 0;
    final many = paged<int, int>((ref, page) async {
      if (++loads == 1) throw const FormatException('flaky');
      return const PageResult([1]);
    }, first: 0);
    final stop = container.listen(many, (_, _) {});
    await settle();
    expect(container.read(many), isA<AsyncLoading<PagedList<int>>>());
    stop();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(loads, 1, reason: 'no request while nothing watches it');
    expect(container.read(many), isA<AsyncLoading<PagedList<int>>>());
    container.listen(many, (_, _) {});
    await settle();
    expect(loads, 2);
    expect(container.read(many).hasValue, isTrue);
  });

  test('becoming visible does not reload a list (no freshness, '
      'ADR-0026)', () async {
    final container = testContainer();
    addTearDown(container.dispose);
    var loads = 0;
    final many = paged<int, int>((ref, page) async {
      loads++;
      return const PageResult([1]);
    }, first: 0);
    container.listen(many, (_, _) {});
    await settle();
    container.lifecycle.handle(RawLifecycleState.hidden);
    container.lifecycle.handle(RawLifecycleState.resumed);
    await settle();
    expect(loads, 1);
  });
}

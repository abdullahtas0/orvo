// ADR-0023: the same server-data scenarios run against orvo's `query`,
// riverpod 3.5.0, cached_query 3.7.1 and fquery_core 3.1.0, in real time
// with short durations (cached_query and fquery_core read DateTime.now()
// for staleness, so fake time does not move them:
// cached_query@3.7.1:lib/src/query/query_controller.dart:88,
// fquery_core@3.1.0:lib/src/observer.dart:310).
//
// Each scenario asserts what every library does today. A competitor's
// expectation that changes means its behavior changed: re-check the source
// reference next to it and update packages/orvo/benchmark/RESULTS.md.
//
// Configuration, the same for all four where the library supports it:
// stale time 300 ms, cache time 1 s, 3 retries 50 ms apart, backend latency
// 20 ms.
import 'dart:async';

import 'package:cached_query/cached_query.dart' as cq;
import 'package:fquery_core/fquery_core.dart' as fq;
import 'package:orvo/core.dart' as orvo;
import 'package:orvo/query.dart' as orvo;
import 'package:riverpod/riverpod.dart' as rp;
import 'package:test/test.dart';

const latency = Duration(milliseconds: 20);
const staleTime = Duration(milliseconds: 300);
const cacheTime = Duration(seconds: 1);
const retryDelay = Duration(milliseconds: 50);
const retries = 3;

Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

/// A backend that counts calls and can fail the next ones.
final class Backend {
  final List<String> calls = [];
  int failNext = 0;

  Future<String> get(String key) async {
    calls.add(key);
    final fail = failNext > 0;
    if (fail) failNext--;
    await Future<void>.delayed(latency);
    if (fail) throw const FormatException('down');
    return '$key#${calls.length}';
  }
}

/// One library behind the operations the scenarios need.
abstract class QueryLib {
  QueryLib(this.backend);

  final Backend backend;

  /// Starts watching [key]; the returned function stops.
  void Function() watch(String key);

  /// The latest data for [key], or null.
  String? data(String key);

  void invalidate(String key);

  /// Whether the library refetches when the device comes back online.
  bool get hasReconnect;
  void setOnline(bool online);

  Future<void> dispose();
}

final class OrvoLib extends QueryLib {
  OrvoLib(super.backend) {
    item = orvo.family(
      (String key) => orvo.query(
        (ref) => backend.get(key),
        staleTime: staleTime,
        cacheTime: cacheTime,
        retry: orvo.RetryPolicy((n, _) => n < retries ? retryDelay : null),
      ),
    );
  }

  final container = orvo.OrvoContainer();
  late final orvo.Family<String, orvo.AsyncDerivedDef<String>> item;

  @override
  void Function() watch(String key) => container.listen(item(key), (_, _) {});
  @override
  String? data(String key) => container.read(item(key)).valueOrNull;
  @override
  void invalidate(String key) => container.invalidate(item(key));
  @override
  bool get hasReconnect => true;
  @override
  void setOnline(bool online) => container.set(orvo.online.to(online));
  @override
  Future<void> dispose() async => container.dispose();
}

final class RiverpodLib extends QueryLib {
  RiverpodLib(super.backend);

  final container = rp.ProviderContainer(
    retry: (n, _) => n < retries ? retryDelay : null,
  );
  late final item = rp.FutureProvider.autoDispose.family<String, String>(
    (ref, key) => backend.get(key),
  );

  @override
  void Function() watch(String key) =>
      container.listen(item(key), (_, _) {}).close;
  @override
  String? data(String key) => container.read(item(key)).value;
  @override
  void invalidate(String key) => container.invalidate(item(key));
  // No connectivity trigger (riverpod #1038, open).
  @override
  bool get hasReconnect => false;
  @override
  void setOnline(bool online) {}
  @override
  Future<void> dispose() async => container.dispose();
}

final class CachedQueryLib extends QueryLib {
  CachedQueryLib(super.backend) {
    cache.config(connectionStream: connection.stream);
  }

  final cache = cq.CachedQuery.asNewInstance();
  final connection = StreamController<cq.ConnectionStatus>.broadcast();
  final _queries = <String, cq.Query<String>>{};

  cq.Query<String> _query(String key) => _queries[key] ??= cq.Query<String>(
    key: key,
    cache: cache,
    queryFn: () => backend.get(key),
    config: cq.QueryConfig(
      staleDuration: staleTime,
      cacheDuration: cacheTime,
      retryConfig: cq.RetryConfig(
        maxRetries: retries,
        delay: (_) => retryDelay,
      ),
    ),
  );

  @override
  void Function() watch(String key) => _query(key).stream.listen((_) {}).cancel;
  @override
  String? data(String key) => _query(key).state.data;
  @override
  void invalidate(String key) => cache.invalidateCache(key: key);
  @override
  bool get hasReconnect => true;
  @override
  void setOnline(bool online) => connection.add(
    online ? cq.ConnectionStatus.connected : cq.ConnectionStatus.disconnected,
  );
  @override
  Future<void> dispose() async {
    await connection.close();
    cache.deleteCache();
  }
}

final class FqueryLib extends QueryLib {
  FqueryLib(super.backend);

  final cache = fq.QueryCache();

  @override
  void Function() watch(String key) {
    // What fquery's useQuery hook does: one observer per widget,
    // initialize on mount, dispose on unmount
    // (fquery@3.1.0:lib/src/hooks/use_query.dart:121-128).
    final observer = fq.QueryObserver<String, Exception>(
      cache: cache,
      queryKey: fq.QueryKey<String, Exception>([key]),
      queryFn: () => backend.get(key),
      staleDuration: staleTime,
      cacheDuration: cacheTime,
      retryCount: retries,
      retryDelay: retryDelay,
    )..initialize();
    return observer.dispose;
  }

  @override
  String? data(String key) =>
      cache.queries[fq.QueryKey<String, Exception>([key])]?.data as String?;
  @override
  void invalidate(String key) =>
      cache.invalidateQueries<String, Exception>([key], exact: true);
  // No lifecycle or connectivity trigger in fquery_core or fquery 3.1.0.
  @override
  bool get hasReconnect => false;
  @override
  void setOnline(bool online) {}
  @override
  Future<void> dispose() async {}
}

final libs = <String, QueryLib Function(Backend)>{
  'orvo': OrvoLib.new,
  'riverpod': RiverpodLib.new,
  'cached_query': CachedQueryLib.new,
  'fquery': FqueryLib.new,
};

/// What each library does in each scenario, as asserted below.
const expected = <String, Map<String, Object>>{
  // Three watchers of the same key at once: backend calls.
  'dedupe': {'orvo': 1, 'riverpod': 1, 'cached_query': 1, 'fquery': 1},
  // Watched again 100 ms after the last watcher left, data still fresh.
  // riverpod has no stale time (riverpod #1664): an autoDispose provider
  // is disposed and loads again.
  'fresh rewatch': {'orvo': 1, 'riverpod': 2, 'cached_query': 1, 'fquery': 1},
  // Watched again after the stale time: all load again.
  'stale rewatch': {'orvo': 2, 'riverpod': 2, 'cached_query': 2, 'fquery': 2},
  // Stale and watched, the device comes back online.
  'reconnect': {
    'orvo': 2,
    'riverpod': 'no trigger',
    'cached_query': 2,
    'fquery': 'no trigger',
  },
  // Invalidated while watched.
  'invalidate': {'orvo': 2, 'riverpod': 2, 'cached_query': 2, 'fquery': 2},
  // The first load fails, the only watcher leaves 10 ms later, then 500 ms
  // pass: calls in that time.
  'retry unwatched': {'orvo': 1, 'riverpod': 1, 'cached_query': 4, 'fquery': 1},
};

void main() {
  for (final MapEntry(key: name, value: create) in libs.entries) {
    group(name, () {
      late Backend backend;
      late QueryLib lib;
      setUp(() {
        backend = Backend();
        lib = create(backend);
      });
      tearDown(() => lib.dispose());

      Future<void> check(String scenario, Object actual) async {
        expect(actual, expected[scenario]![name], reason: scenario);
      }

      test('dedupe', () async {
        lib.watch('a');
        lib.watch('a');
        lib.watch('a');
        await wait(100);
        await check('dedupe', backend.calls.length);
        expect(lib.data('a'), 'a#1');
      });

      test('fresh rewatch', () async {
        final stop = lib.watch('a');
        await wait(60);
        stop();
        await wait(100);
        lib.watch('a');
        await wait(60);
        await check('fresh rewatch', backend.calls.length);
      });

      test('stale rewatch', () async {
        final stop = lib.watch('a');
        await wait(60);
        stop();
        await wait(staleTime.inMilliseconds + 100);
        lib.watch('a');
        await wait(60);
        await check('stale rewatch', backend.calls.length);
      });

      test('reconnect', () async {
        lib.setOnline(true);
        lib.watch('a');
        await wait(60);
        lib.setOnline(false);
        await wait(staleTime.inMilliseconds + 50);
        lib.setOnline(true);
        await wait(60);
        await check(
          'reconnect',
          lib.hasReconnect ? backend.calls.length : 'no trigger',
        );
      });

      test('invalidate', () async {
        lib.watch('a');
        await wait(60);
        lib.invalidate('a');
        await wait(60);
        await check('invalidate', backend.calls.length);
        expect(lib.data('a'), 'a#2');
      });

      test('retry unwatched', () async {
        backend.failNext = 10;
        final stop = lib.watch('a');
        await wait(latency.inMilliseconds + 10); // failed, retry pending
        stop();
        await wait(500);
        await check('retry unwatched', backend.calls.length);
      });
    });
  }
}

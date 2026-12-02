// Query workloads (ADR-0023) through each library's public API: orvo's
// `family` + `query`, riverpod's `FutureProvider.autoDispose.family` with
// `ref.keepAlive()`, cached_query's `Query` and fquery_core's
// `QueryObserver` (one observer per watcher, as fquery's useQuery does).
//
//   dart compile exe bin/query_bench.dart -o /tmp/qb && /tmp/qb [--json=FILE]
//
// With --guard (CI), exit code 1 if orvo makes a different number of
// backend calls than [expectedCalls], or if an orvo time is more than
// [guardLimit] times riverpod's measured in the same run. Like
// tool/ci_bench.dart, the limit is generous: it catches a lost fast path or
// an accidental O(n^2), not a few percent.
//
// The backend answers on the next microtask, so the times are the
// libraries' own work. Every workload runs once to warm up, then [rounds]
// times; cells show the median and the spread of the rounds, and the
// number of backend calls of the last round.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cached_query/cached_query.dart' as cq;
import 'package:fquery_core/fquery_core.dart' as fq;
import 'package:orvo/core.dart' as orvo;
import 'package:orvo/query.dart' as orvo;
import 'package:riverpod/riverpod.dart' as rp;

const int rounds = 7;
// 1000, not 10k: fquery_core subscribes every observer to the whole cache
// and notifies all of them on every change, so loading 10k keys runs about
// 10^8 callbacks in one burst of microtasks and did not finish in minutes.
const int keys = 1000;
const int watchers = 1000;
const int invalidated = 1000;
const staleTime = Duration(minutes: 1);

/// orvo time / riverpod time must stay under this with --guard (locally
/// about 1.0 to 2.0 for the cache hit, 0.5 for invalidation).
const double guardLimit = 5;

/// Backend calls orvo must make in each workload.
const expectedCalls = [0, repeats, invalidated];

/// Passes of the short workloads (cache hit, concurrent watchers) per
/// round.
const int repeats = 20;

int calls = 0;
Future<String> fetch(int key) {
  calls++;
  return Future.value('item $key');
}

/// Yields to the event loop until [done] holds (at most 10 s).
Future<void> until(bool Function() done) async {
  final limit = DateTime.now().add(const Duration(seconds: 10));
  while (!done()) {
    if (DateTime.now().isAfter(limit)) throw StateError('did not settle');
    await Future<void>.delayed(Duration.zero);
  }
}

/// One library: watch a key (returning a stop function), read its data,
/// invalidate it.
abstract class Lib {
  void Function() watch(int key);
  String? data(int key);
  void invalidate(int key);
  void dispose();
}

final class OrvoLib implements Lib {
  final container = orvo.OrvoContainer();
  final item = orvo.family(
    (int key) => orvo.query((ref) => fetch(key), staleTime: staleTime),
  );
  @override
  void Function() watch(int key) => container.listen(item(key), (_, _) {});
  @override
  String? data(int key) => container.read(item(key)).valueOrNull;
  @override
  void invalidate(int key) => container.invalidate(item(key));
  @override
  void dispose() => container.dispose();
}

final class RiverpodLib implements Lib {
  final container = rp.ProviderContainer();
  final item = rp.FutureProvider.autoDispose.family<String, int>((ref, key) {
    ref.keepAlive(); // riverpod has no stale time: kept means never refetched
    return fetch(key);
  });
  @override
  void Function() watch(int key) =>
      container.listen(item(key), (_, _) {}).close;
  @override
  String? data(int key) => container.read(item(key)).value;
  @override
  void invalidate(int key) => container.invalidate(item(key));
  @override
  void dispose() => container.dispose();
}

final class CachedQueryLib implements Lib {
  final cache = cq.CachedQuery.asNewInstance();
  final _queries = <int, cq.Query<String>>{};
  cq.Query<String> _query(int key) => _queries[key] ??= cq.Query<String>(
    key: key,
    cache: cache,
    queryFn: () => fetch(key),
    config: cq.QueryConfig(staleDuration: staleTime),
  );
  @override
  void Function() watch(int key) => _query(key).stream.listen((_) {}).cancel;
  @override
  String? data(int key) => _query(key).state.data;
  @override
  void invalidate(int key) => cache.invalidateCache(key: key);
  @override
  void dispose() => cache.deleteCache();
}

final class FqueryLib implements Lib {
  final cache = fq.QueryCache();
  @override
  void Function() watch(int key) {
    final observer = fq.QueryObserver<String, Exception>(
      cache: cache,
      queryKey: fq.QueryKey<String, Exception>([key]),
      queryFn: () => fetch(key),
      staleDuration: staleTime,
    )..initialize();
    return observer.dispose;
  }

  @override
  String? data(int key) =>
      cache.queries[fq.QueryKey<String, Exception>([key])]?.data as String?;
  @override
  void invalidate(int key) =>
      cache.invalidateQueries<String, Exception>([key], exact: true);
  @override
  void dispose() {}
}

final libs = <String, Lib Function()>{
  'orvo': OrvoLib.new,
  'riverpod 3.5.0': RiverpodLib.new,
  'cached_query 3.7.1': CachedQueryLib.new,
  'fquery_core 3.1.0': FqueryLib.new,
};

/// 1000 keys loaded, nobody watching, all watched again while fresh: the
/// time to watch them again, with no backend call.
Future<Duration> cacheHit(Lib lib) async {
  final stops = [for (var k = 0; k < keys; k++) lib.watch(k)];
  await until(() => lib.data(keys - 1) != null);
  for (final stop in stops) {
    stop();
  }
  calls = 0;
  // Repeated: one pass is under a millisecond, too short to time on a
  // shared CI runner (a guard failed on noise, riverpod at ±353%).
  var time = Duration.zero;
  for (var r = 0; r < repeats; r++) {
    final sw = Stopwatch()..start();
    final again = [for (var k = 0; k < keys; k++) lib.watch(k)];
    await until(() => lib.data(keys - 1) != null);
    time += sw.elapsed;
    for (final stop in again) {
      stop();
    }
  }
  return time;
}

/// 1000 watchers of one key start at once: the time until it has data.
Future<Duration> concurrent(Lib lib) async {
  calls = 0;
  // Repeated with a new key each time (see cacheHit): one call per key.
  var time = Duration.zero;
  for (var r = 0; r < repeats; r++) {
    final sw = Stopwatch()..start();
    final stops = [for (var i = 0; i < watchers; i++) lib.watch(r)];
    await until(() => lib.data(r) != null);
    time += sw.elapsed;
    for (final stop in stops) {
      stop();
    }
  }
  return time;
}

/// 1000 watched keys invalidated: the time until all have new data.
Future<Duration> invalidate(Lib lib) async {
  final stops = [for (var k = 0; k < invalidated; k++) lib.watch(k)];
  await until(() => lib.data(invalidated - 1) != null);
  calls = 0;
  final sw = Stopwatch()..start();
  for (var k = 0; k < invalidated; k++) {
    lib.invalidate(k);
  }
  await until(() => calls >= invalidated);
  // And landed: every key has data again.
  await until(() {
    for (var k = 0; k < invalidated; k++) {
      if (lib.data(k) == null) return false;
    }
    return true;
  });
  final time = sw.elapsed;
  for (final stop in stops) {
    stop();
  }
  return time;
}

typedef Cell = ({double median, double spread, int calls});

Future<Cell> measure(
  Lib Function() create,
  Future<Duration> Function(Lib) workload,
) async {
  final times = <double>[];
  var lastCalls = 0;
  for (var round = 0; round <= rounds; round++) {
    final lib = create();
    stderr.write('.');
    final time = await workload(lib).timeout(const Duration(seconds: 30));
    lastCalls = calls;
    lib.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    if (round > 0) times.add(time.inMicroseconds / 1000); // round 0: warm-up
  }
  times.sort();
  final median = times[times.length ~/ 2];
  final spread = median == 0 ? 0.0 : (times.last - times.first) / 2 / median;
  return (median: median, spread: spread, calls: lastCalls);
}

Future<void> main(List<String> args) async {
  final workloads = <String, Future<Duration> Function(Lib)>{
    'Watch 1000 fresh keys again (cache hit), 20 times': cacheHit,
    '1000 watchers of one key start at once, 20 keys': concurrent,
    'Invalidate 1000 watched keys, until all reloaded': invalidate,
  };
  final json = <String, Object>{};
  final failures = <String>[];
  var index = 0;
  print('| Workload | ${libs.keys.join(' | ')} |');
  print('|---|${'---|' * libs.length}');
  for (final MapEntry(key: name, value: workload) in workloads.entries) {
    final cells = <String>[];
    final row = <String, Object>{};
    for (final MapEntry(key: lib, value: create) in libs.entries) {
      stderr.write('$name / $lib ');
      final c = await measure(create, workload);
      stderr.writeln();
      cells.add(
        '${c.median.toStringAsFixed(2)} ms ±${(c.spread * 100).round()}%, '
        '${c.calls} call${c.calls == 1 ? '' : 's'}',
      );
      row[lib] = {'medianMs': c.median, 'spread': c.spread, 'calls': c.calls};
    }
    json[name] = row;
    final orvoCell = row['orvo']! as Map<String, Object>;
    final riverpodCell = row['riverpod 3.5.0']! as Map<String, Object>;
    if (orvoCell['calls'] != expectedCalls[index]) {
      failures.add(
        '$name: orvo made ${orvoCell['calls']} calls, '
        'expected ${expectedCalls[index]}',
      );
    }
    final ratio =
        (orvoCell['medianMs']! as double) /
        (riverpodCell['medianMs']! as double);
    if (ratio > guardLimit) {
      failures.add(
        '$name: orvo / riverpod = ${ratio.toStringAsFixed(2)}, '
        'limit $guardLimit',
      );
    }
    index++;
    print('| $name | ${cells.join(' | ')} |');
  }
  final out = args.where((a) => a.startsWith('--json=')).firstOrNull;
  if (out != null) {
    File(out.substring(7)).writeAsStringSync(jsonEncode(json));
  }
  if (args.contains('--guard') && failures.isNotEmpty) {
    stderr.writeln(failures.join('\n'));
    exit(1);
  }
  exit(0); // cached_query and fquery keep cache timers alive
}

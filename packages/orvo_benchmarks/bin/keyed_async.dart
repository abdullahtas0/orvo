// Keyed data and async chains, through each library's public API: orvo's
// `family` and `def.future` against riverpod's `Provider.autoDispose.family`
// and `FutureProvider` with `ref.watch(provider.future)`. preact_signals and
// MobX have no equivalent of either, so they are not in this table.
//
//   dart compile exe bin/keyed_async.dart -o /tmp/ka && /tmp/ka [--json=FILE]
//
// Every workload runs once to warm up, then [rounds] times; cells show the
// median and the spread of the rounds.
import 'dart:convert';
import 'dart:io';

import 'package:orvo/core.dart' as orvo;
import 'package:riverpod/legacy.dart' as rp_legacy;
import 'package:riverpod/riverpod.dart' as rp;

const int rounds = 7;
const int keys = 10000;
const int chainRuns = 2000;

Future<void> nextEvent() => Future<void>.delayed(Duration.zero);

// --- Keyed: watch 10k keys, write their shared input, release them ----------

typedef KeyedTimes = ({Duration watch, Duration propagate, Duration release});

Future<KeyedTimes> orvoKeyed() async {
  final base = orvo.state((ref) => 0);
  final item = orvo.family(
    (int k) => orvo.derived((ref) => ref.watch(base) + k),
  );
  final container = orvo.OrvoContainer();
  var sink = 0;
  final sw = Stopwatch()..start();
  final stops = [
    for (var k = 0; k < keys; k++)
      container.listen(item(k), (_, v) => sink += v, fireImmediately: true),
  ];
  final watch = sw.elapsed;
  sw.reset();
  container.set(base.to(1));
  final propagate = sw.elapsed;
  sw.reset();
  for (final stop in stops) {
    stop();
  }
  await nextEvent(); // keyed nodes are released after the current event
  final release = sw.elapsed;
  if (sink == 0) throw StateError('unreachable');
  container.dispose();
  return (watch: watch, propagate: propagate, release: release);
}

Future<KeyedTimes> riverpodKeyed() async {
  final base = rp_legacy.StateProvider<int>((ref) => 0);
  final item = rp.Provider.autoDispose.family<int, int>(
    (ref, k) => ref.watch(base) + k,
  );
  final container = rp.ProviderContainer();
  var sink = 0;
  final sw = Stopwatch()..start();
  final subs = [
    for (var k = 0; k < keys; k++)
      container.listen<int>(
        item(k),
        (_, v) => sink += v,
        fireImmediately: true,
      ),
  ];
  final watch = sw.elapsed;
  sw.reset();
  container.read(base.notifier).state = 1;
  // riverpod recomputes dependents lazily; reading each key forces the work
  // orvo's synchronous listeners did inside `set`.
  for (var k = 0; k < keys; k++) {
    sink += container.read(item(k));
  }
  final propagate = sw.elapsed;
  sw.reset();
  for (final sub in subs) {
    sub.close();
  }
  await nextEvent(); // autoDispose disposes asynchronously
  final release = sw.elapsed;
  if (sink == 0) throw StateError('unreachable');
  container.dispose();
  return (watch: watch, propagate: propagate, release: release);
}

// --- Async chain: source -> a -> b -> c, each awaiting the previous ---------

Future<Duration> orvoChain() async {
  final source = orvo.state((ref) => 0);
  final a = orvo.asyncDerived((ref) async => ref.watch(source));
  final b = orvo.asyncDerived((ref) async => await ref.watch(a.future) + 1);
  final c = orvo.asyncDerived((ref) async => await ref.watch(b.future) + 1);
  final container = orvo.OrvoContainer();
  container.listen(c, (_, _) {});
  await container.read(c.future);
  final sw = Stopwatch()..start();
  for (var i = 1; i <= chainRuns; i++) {
    container.set(source.to(i));
    if (await container.read(c.future) != i + 2) throw StateError('orvo $i');
  }
  sw.stop();
  container.dispose();
  return sw.elapsed;
}

Future<Duration> riverpodChain() async {
  final source = rp_legacy.StateProvider<int>((ref) => 0);
  final a = rp.FutureProvider<int>((ref) async => ref.watch(source));
  final b = rp.FutureProvider<int>(
    (ref) async => await ref.watch(a.future) + 1,
  );
  final c = rp.FutureProvider<int>(
    (ref) async => await ref.watch(b.future) + 1,
  );
  final container = rp.ProviderContainer();
  container.listen(c, (_, _) {});
  await container.read(c.future);
  final sw = Stopwatch()..start();
  for (var i = 1; i <= chainRuns; i++) {
    container.read(source.notifier).state = i;
    if (await container.read(c.future) != i + 2) {
      throw StateError('riverpod $i');
    }
  }
  sw.stop();
  container.dispose();
  return sw.elapsed;
}

// --- Harness -----------------------------------------------------------------

typedef Stats = ({Duration median, Duration min, Duration max});

Future<Stats> measure(Future<Duration> Function() once) async {
  await once();
  final times = [for (var r = 0; r < rounds; r++) await once()]..sort();
  return (median: times[rounds ~/ 2], min: times.first, max: times.last);
}

String fmt(Duration d) => d.inMicroseconds >= 10000
    ? '${(d.inMicroseconds / 1000).toStringAsFixed(1)} ms'
    : '${d.inMicroseconds} µs';

String cell(Stats s) {
  final spread = s.median.inMicroseconds == 0
      ? 0
      : (s.max - s.min).inMicroseconds * 100 / s.median.inMicroseconds;
  return '${fmt(s.median)} ±${spread.toStringAsFixed(0)}%';
}

Map<String, int> json(Stats s) => {
  'median_us': s.median.inMicroseconds,
  'min_us': s.min.inMicroseconds,
  'max_us': s.max.inMicroseconds,
};

Future<void> main(List<String> args) async {
  final results = <String, Map<String, Map<String, int>>>{};
  final rows = <String>[];

  Future<void> row(
    String label,
    Future<Duration> Function() orvoOnce,
    Future<Duration> Function() riverpodOnce,
  ) async {
    final o = await measure(orvoOnce);
    final r = await measure(riverpodOnce);
    results[label] = {'orvo': json(o), 'riverpod 3.5.0': json(r)};
    rows.add('| $label | ${cell(o)} | ${cell(r)} |');
  }

  for (final (label, pick) in <(String, Duration Function(KeyedTimes))>[
    ('Watch 10k keys', (t) => t.watch),
    ('Write their input, 10k keys update', (t) => t.propagate),
    ('Stop watching 10k keys, until released', (t) => t.release),
  ]) {
    await row(
      label,
      () async => pick(await orvoKeyed()),
      () async => pick(await riverpodKeyed()),
    );
  }
  await row('Async chain of 3, 2000 updates awaited', orvoChain, riverpodChain);

  print(
    'Environment: ${Platform.operatingSystemVersion}, '
    'Dart ${Platform.version.split(' ').first}, '
    '${Platform.numberOfProcessors} cores',
  );
  print('');
  print('| Workload | orvo | riverpod 3.5.0 |');
  print('|---|---|---|');
  rows.forEach(print);

  final jsonArg = args.where((a) => a.startsWith('--json=')).firstOrNull;
  if (jsonArg != null) {
    await File(jsonArg.substring(7)).writeAsString(
      const JsonEncoder.withIndent('  ')
          .convert({'rounds': rounds, 'results': results}),
    );
  }
}

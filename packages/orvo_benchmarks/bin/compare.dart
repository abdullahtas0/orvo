// Performance comparison. Compile AOT for stable numbers:
//
//   dart compile exe bin/compare.dart -o /tmp/compare && /tmp/compare
//
// Every workload runs once to warm up, then [rounds] times. Each cell shows
// the median and the spread of the rounds, (max - min) / median, so a noisy
// number is visible as such. Each round builds a fresh library instance.
//
//   --json=FILE  also writes every round's statistics as JSON (CI artifact)
import 'dart:convert';
import 'dart:io';

import 'package:orvo_benchmarks/libs.dart';

const int rounds = 7;

/// A diamond with ten middle nodes; each op writes the source and reads the
/// join synchronously.
Future<Duration> diamondWriteRead(ReactiveLib lib) async {
  final a = lib.source(0);
  final middles = [
    for (var i = 0; i < 10; i++) lib.derived((read) => read(a) + i),
  ];
  final join = lib.derived((read) {
    var sum = 0;
    for (final m in middles) {
      sum += read(m);
    }
    return sum;
  });
  lib.read(join);
  const ops = 100000;
  final sw = Stopwatch()..start();
  var sink = 0;
  for (var i = 1; i <= ops; i++) {
    lib.write(a, i);
    sink += lib.read(join);
  }
  sw.stop();
  if (sink == 0) throw StateError('unreachable');
  return sw.elapsed;
}

/// A chain of 1000 derived nodes; each op writes the head and reads the tail.
Future<Duration> deepChain(ReactiveLib lib) async {
  final head = lib.source(0);
  var last = head;
  for (var i = 0; i < 1000; i++) {
    final previous = last;
    last = lib.derived((read) => read(previous) + 1);
  }
  final tail = last;
  lib.read(tail);
  const ops = 2000;
  final sw = Stopwatch()..start();
  for (var i = 1; i <= ops; i++) {
    lib.write(head, i);
    if (lib.read(tail) != i + 1000) throw StateError('wrong value');
  }
  sw.stop();
  return sw.elapsed;
}

/// Creates 10,000 sources and 10,000 derived nodes and reads them all.
Future<Duration> create10k(ReactiveLib lib) async {
  final sw = Stopwatch()..start();
  final sources = [for (var i = 0; i < 10000; i++) lib.source(i)];
  final derived = [
    for (var i = 0; i < 10000; i++)
      lib.derived((read) => read(sources[i]) + read(sources[(i + 1) % 10000])),
  ];
  var sink = 0;
  for (final d in derived) {
    sink += lib.read(d);
  }
  sw.stop();
  if (sink == 0) throw StateError('unreachable');
  return sw.elapsed;
}

/// 100 listeners on one derived node; 10,000 writes in one synchronous turn,
/// then wait until all notifications are delivered. Reports listener calls.
Future<(Duration, int)> writeBurst(
  ReactiveLib lib, {
  bool batched = false,
}) async {
  final a = lib.source(0);
  final doubled = lib.derived((read) => read(a) * 2);
  var calls = 0;
  var last = 0;
  for (var i = 0; i < 100; i++) {
    lib.listen(doubled, (value) {
      calls++;
      last = value;
    });
  }
  final sw = Stopwatch()..start();
  void writes() {
    for (var i = 1; i <= 10000; i++) {
      lib.write(a, i);
    }
  }

  batched ? lib.batch(writes) : writes();
  await lib.settle();
  sw.stop();
  if (last != 20000) throw StateError('${lib.name}: last value $last');
  return (sw.elapsed, calls);
}

/// Median, minimum and maximum of a workload's rounds.
typedef Stats = ({Duration median, Duration min, Duration max});

Future<Stats> measure(
  ReactiveLib Function() create,
  Future<Duration> Function(ReactiveLib) workload,
) async {
  Future<Duration> once() async {
    final lib = create();
    try {
      return await workload(lib);
    } finally {
      lib.dispose();
    }
  }

  await once();
  final times = [for (var r = 0; r < rounds; r++) await once()]..sort();
  return (median: times[rounds ~/ 2], min: times.first, max: times.last);
}

/// The statistics of every cell, written with --json.
final Map<String, Map<String, Map<String, int>>> results = {};

void record(String workload, String lib, Stats stats, [int? calls]) {
  (results[workload] ??= {})[lib] = {
    'median_us': stats.median.inMicroseconds,
    'min_us': stats.min.inMicroseconds,
    'max_us': stats.max.inMicroseconds,
    'listener_calls': ?calls,
  };
}

String cell(Stats s) {
  final spread = s.median.inMicroseconds == 0
      ? 0
      : (s.max - s.min).inMicroseconds * 100 / s.median.inMicroseconds;
  return '${fmt(s.median)} ±${spread.toStringAsFixed(0)}%';
}

String fmt(Duration d) => d.inMicroseconds >= 10000
    ? '${(d.inMicroseconds / 1000).toStringAsFixed(1)} ms'
    : '${d.inMicroseconds} µs';

Future<void> main(List<String> args) async {
  final libs = allLibs();
  final names = [for (final c in libs) (c()..dispose()).name];
  print(
    'Environment: ${Platform.operatingSystemVersion}, '
    'Dart ${Platform.version.split(' ').first}, '
    '${Platform.numberOfProcessors} cores',
  );
  print('');
  print('| Workload | ${names.join(' | ')} |');
  print('|---|${'---|' * names.length}');

  for (final (label, workload)
      in <(String, Future<Duration> Function(ReactiveLib))>[
        ('Diamond (10 middles), 100k write+read', diamondWriteRead),
        ('Chain of 1000, 2k write+read', deepChain),
        ('Create + read 10k sources and 10k derived', create10k),
      ]) {
    final cells = <String>[];
    for (final (i, c) in libs.indexed) {
      final stats = await measure(c, workload);
      record(label, names[i], stats);
      cells.add(cell(stats));
    }
    print('| $label | ${cells.join(' | ')} |');
  }

  for (final batched in [false, true]) {
    final label = batched
        ? '10k writes in a batch, 100 listeners'
        : '10k writes in one turn, 100 listeners';
    final cells = <String>[];
    for (final (i, create) in libs.indexed) {
      final probe = create();
      final supported = !batched || probe.hasBatch;
      probe.dispose();
      if (!supported) {
        cells.add('n/a (no batch API)');
        continue;
      }
      var calls = 0;
      final stats = await measure(create, (lib) async {
        final (t, c) = await writeBurst(lib, batched: batched);
        calls = c;
        return t;
      });
      record(label, names[i], stats, calls);
      cells.add('${cell(stats)}, $calls listener calls');
    }
    print('| $label | ${cells.join(' | ')} |');
  }

  final jsonArg = args.where((a) => a.startsWith('--json=')).firstOrNull;
  if (jsonArg != null) {
    await File(jsonArg.substring(7)).writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'environment': {
          'os': Platform.operatingSystemVersion,
          'dart': Platform.version.split(' ').first,
          'cores': Platform.numberOfProcessors,
        },
        'rounds': rounds,
        'results': results,
      }),
    );
  }
}

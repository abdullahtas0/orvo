// Subtree scopes (ADR-0031): a list of rows, each in its own scope that
// overrides the row's item, next to riverpod 3.5.0's scoped providers
// (`ProviderContainer(parent:, overrides:)` with `dependencies:`). AOT:
//
//   dart compile exe bin/scopes.dart -o /tmp/scopes && /tmp/scopes [--json=FILE]
//
// Each row watches three values, like a row widget would:
// - `isSelected`: reads the app's selection and the row's item, so it is
//   computed per row (riverpod: `dependencies: [currentItem]`);
// - `label`: reads only the row's item;
// - `total`: reads only app state, so every row must share one value.
//
// Workloads, 1000 rows:
// - mount: create the scopes and start watching;
// - select: change the selection 100 times, every row's value current
//   after each change (riverpod recomputes lazily: each row is read);
// - unmount: stop watching and dispose the scopes.
//
// Correctness gate, checked for both libraries before timing: values match,
// and `total` is computed once for all rows (and once more when its input
// changes), so neither library recomputes shared work per row.
//
// Every workload runs once to warm up, then [rounds] times; cells show the
// median and the spread of the rounds.
import 'dart:convert';
import 'dart:io';

import 'package:orvo/core.dart' as orvo;
import 'package:riverpod/legacy.dart' as rp_legacy;
import 'package:riverpod/riverpod.dart' as rp;

const int rounds = 7;
const int rows = 1000;
const int selections = 100;

typedef Times = ({Duration mount, Duration select, Duration unmount});

int totalOf(List<int> values) {
  var sum = 0;
  for (final v in values) {
    sum += v;
  }
  return sum;
}

// --- orvo ---------------------------------------------------------------

final class OrvoRows {
  int totalRuns = 0;
  late final values = orvo.state((ref) => List.generate(100, (i) => i));
  final selected = orvo.state((ref) => -1);
  final currentItem = orvo.state<int>(
    (ref) => throw StateError('set by the row scope'),
  );
  late final isSelected = orvo.derived(
    (ref) => ref.watch(selected) == ref.watch(currentItem),
  );
  late final label = orvo.derived((ref) => 'item ${ref.watch(currentItem)}');
  late final total = orvo.derived((ref) {
    totalRuns++;
    return totalOf(ref.watch(values));
  });
}

Times orvoRun({bool check = false}) {
  final d = OrvoRows();
  final root = orvo.OrvoContainer();
  var sink = 0;
  final sw = Stopwatch()..start();
  final scopes = <orvo.OrvoContainer>[];
  final stops = <void Function()>[];
  for (var i = 0; i < rows; i++) {
    final scope = root.scope(overrides: [d.currentItem.overrideWithValue(i)]);
    scopes.add(scope);
    stops
      ..add(
        scope.listen<bool>(
          d.isSelected,
          (_, v) => sink += v ? 1 : 0,
          fireImmediately: true,
        ),
      )
      ..add(
        scope.listen<String>(
          d.label,
          (_, v) => sink += v.length,
          fireImmediately: true,
        ),
      )
      ..add(
        scope.listen<int>(d.total, (_, v) => sink += v, fireImmediately: true),
      );
  }
  final mount = sw.elapsed;
  sw.reset();
  for (var s = 0; s < selections; s++) {
    root.set(d.selected.to(s * 7 % rows));
  }
  final select = sw.elapsed;
  if (check) {
    final want = (selections - 1) * 7 % rows;
    for (var i = 0; i < rows; i++) {
      if (scopes[i].read(d.isSelected) != (i == want)) {
        throw StateError('orvo: row $i isSelected is wrong');
      }
      if (scopes[i].read(d.label) != 'item $i') {
        throw StateError('orvo: row $i label is wrong');
      }
    }
    if (d.totalRuns != 1) {
      throw StateError('orvo: total computed ${d.totalRuns} times, not once');
    }
    root.set(d.values.to(List.generate(100, (i) => i * 2)));
    for (final scope in scopes) {
      if (scope.read(d.total) != 9900) throw StateError('orvo: total wrong');
    }
    if (d.totalRuns != 2) {
      throw StateError('orvo: total recomputed ${d.totalRuns - 1} times');
    }
  }
  sw.reset();
  for (final stop in stops) {
    stop();
  }
  for (final scope in scopes) {
    scope.dispose();
  }
  final unmount = sw.elapsed;
  root.dispose();
  if (sink == 0) throw StateError('unreachable');
  return (mount: mount, select: select, unmount: unmount);
}

// --- riverpod -----------------------------------------------------------

final class RiverpodRows {
  int totalRuns = 0;
  final values = rp_legacy.StateProvider<List<int>>(
    (ref) => List.generate(100, (i) => i),
  );
  final selected = rp_legacy.StateProvider<int>((ref) => -1);
  final currentItem = rp.Provider<int>(
    (ref) => throw UnimplementedError('set by the row scope'),
    dependencies: const [],
  );
  late final isSelected = rp.Provider<bool>(
    (ref) => ref.watch(selected) == ref.watch(currentItem),
    dependencies: [currentItem],
  );
  late final label = rp.Provider<String>(
    (ref) => 'item ${ref.watch(currentItem)}',
    dependencies: [currentItem],
  );
  late final total = rp.Provider<int>((ref) {
    totalRuns++;
    return totalOf(ref.watch(values));
  });
}

Times riverpodRun({bool check = false}) {
  final d = RiverpodRows();
  final root = rp.ProviderContainer();
  var sink = 0;
  final sw = Stopwatch()..start();
  final scopes = <rp.ProviderContainer>[];
  final subs = <rp.ProviderSubscription<Object?>>[];
  for (var i = 0; i < rows; i++) {
    final scope = rp.ProviderContainer(
      parent: root,
      overrides: [d.currentItem.overrideWithValue(i)],
    );
    scopes.add(scope);
    subs
      ..add(
        scope.listen<bool>(
          d.isSelected,
          (_, v) => sink += v ? 1 : 0,
          fireImmediately: true,
        ),
      )
      ..add(
        scope.listen<String>(
          d.label,
          (_, v) => sink += v.length,
          fireImmediately: true,
        ),
      )
      ..add(
        scope.listen<int>(d.total, (_, v) => sink += v, fireImmediately: true),
      );
  }
  final mount = sw.elapsed;
  sw.reset();
  for (var s = 0; s < selections; s++) {
    root.read(d.selected.notifier).state = s * 7 % rows;
    // riverpod recomputes lazily; reading each row does the work orvo's
    // listeners did inside `set`.
    for (final scope in scopes) {
      sink += scope.read(d.isSelected) ? 1 : 0;
    }
  }
  final select = sw.elapsed;
  if (check) {
    final want = (selections - 1) * 7 % rows;
    for (var i = 0; i < rows; i++) {
      if (scopes[i].read(d.isSelected) != (i == want)) {
        throw StateError('riverpod: row $i isSelected is wrong');
      }
      if (scopes[i].read(d.label) != 'item $i') {
        throw StateError('riverpod: row $i label is wrong');
      }
    }
    if (d.totalRuns != 1) {
      throw StateError('riverpod: total computed ${d.totalRuns} times');
    }
    root.read(d.values.notifier).state = List.generate(100, (i) => i * 2);
    for (final scope in scopes) {
      if (scope.read(d.total) != 9900) {
        throw StateError('riverpod: total wrong');
      }
    }
    if (d.totalRuns != 2) {
      throw StateError('riverpod: total recomputed ${d.totalRuns - 1} times');
    }
  }
  sw.reset();
  for (final sub in subs) {
    sub.close();
  }
  for (final scope in scopes) {
    scope.dispose();
  }
  final unmount = sw.elapsed;
  root.dispose();
  if (sink == 0) throw StateError('unreachable');
  return (mount: mount, select: select, unmount: unmount);
}

// --- report -------------------------------------------------------------

typedef Stats = ({Duration median, Duration min, Duration max});

Stats stats(List<Duration> times) {
  times.sort();
  return (median: times[rounds ~/ 2], min: times.first, max: times.last);
}

String fmt(Duration d) => d.inMicroseconds >= 1000
    ? '${(d.inMicroseconds / 1000).toStringAsFixed(2)} ms'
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
  // The gate: both libraries compute the same values and share `total`.
  orvoRun(check: true);
  riverpodRun(check: true);
  orvoRun();
  riverpodRun();
  final o = <Times>[for (var r = 0; r < rounds; r++) orvoRun()];
  final r = <Times>[for (var i = 0; i < rounds; i++) riverpodRun()];
  final results = <String, Object>{};
  final table = <String>[];
  for (final (label, pick) in <(String, Duration Function(Times))>[
    ('Mount $rows row scopes', (t) => t.mount),
    ('Select $selections times, $rows rows current', (t) => t.select),
    ('Unmount $rows row scopes', (t) => t.unmount),
  ]) {
    final so = stats([for (final t in o) pick(t)]);
    final sr = stats([for (final t in r) pick(t)]);
    results[label] = {'orvo': json(so), 'riverpod 3.5.0': json(sr)};
    table.add('| $label | ${cell(so)} | ${cell(sr)} |');
  }
  print(
    'Correctness gate passed: same values, and the shared value computed '
    'once for all $rows rows, by both.',
  );
  print('');
  print('| Workload | orvo | riverpod 3.5.0 |');
  print('|---|---|---|');
  table.forEach(print);
  final jsonArg = args.where((a) => a.startsWith('--json=')).firstOrNull;
  if (jsonArg != null) {
    await File(jsonArg.substring(7))
        .writeAsString(const JsonEncoder.withIndent('  ').convert(results));
  }
}

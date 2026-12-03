// Runs the timing and memory benchmarks the way CI does, prints Markdown
// tables, and checks orvo against preact_signals measured on the same
// machine in the same run:
//
//   dart run tool/ci_bench.dart [--out=DIR]
//
// Absolute times on shared CI runners vary a lot between runs, so nothing
// here gates on them. The guard compares ratios to a library measured
// alongside, with generous limits; it catches a large regression (an
// accidental O(n^2), a lost fast path), not a few percent. Exit code 1 if a
// ratio is over its limit.
import 'dart:convert';
import 'dart:io';

/// orvo (sync) time / preact_signals time must stay under this.
const timeLimit = 1.6;

/// orvo bytes per node / preact_signals bytes per node must stay under this.
const memoryLimit = 2.0;

/// Workloads whose time is compared (labels as compare.dart prints them).
const guarded = ['Diamond', 'Chain of 1000'];

/// keyed_async.dart rows guarded against riverpod: orvo / riverpod must stay
/// under [keyedLimit] (locally about 0.04 and 0.5).
const keyedGuarded = ['Stop watching 10k keys', 'Async chain of 3'];
const keyedLimit = 1.0;

/// scopes.dart rows guarded against riverpod's scoped providers: orvo /
/// riverpod must stay under [scopesLimit] (locally about 0.03 and 0.3).
/// Mounting is about level with riverpod, so it is not guarded.
const scopesGuarded = ['Select 100 times', 'Unmount 1000 row scopes'];
const scopesLimit = 1.0;

Future<void> main(List<String> args) async {
  final outArg = args.where((a) => a.startsWith('--out=')).firstOrNull;
  final out = Directory(
    outArg?.substring(6) ?? '${Directory.systemTemp.path}/orvo_bench',
  );
  await out.create(recursive: true);

  final compare = await _compile('bin/compare.dart', '${out.path}/compare');
  final memory = await _compile('bin/memory.dart', '${out.path}/memory');
  final keyed = await _compile(
    'bin/keyed_async.dart',
    '${out.path}/keyed_async',
  );
  final scopes = await _compile('bin/scopes.dart', '${out.path}/scopes');

  final compareRun = await Process.run(compare, [
    '--json=${out.path}/compare.json',
  ]);
  if (compareRun.exitCode != 0) {
    stderr.write(compareRun.stderr);
    exit(compareRun.exitCode);
  }
  final compareText = compareRun.stdout as String;
  await File('${out.path}/compare.md').writeAsString(compareText);

  final failures = <String>[];
  final buffer = StringBuffer()
    ..writeln('## Benchmarks (AOT, ${Platform.operatingSystem})')
    ..writeln()
    ..writeln(compareText.trim())
    ..writeln();

  // Time ratios.
  buffer
    ..writeln('| Guard | orvo / signals | Limit | |')
    ..writeln('|---|---|---|---|');
  final rows = _parseRows(compareText);
  for (final label in guarded) {
    final row = rows.entries.firstWhere((e) => e.key.startsWith(label));
    final orvo = _micros(row.value[0]);
    final signals = _micros(row.value[2]);
    final ratio = orvo / signals;
    final ok = ratio <= timeLimit;
    if (!ok) failures.add('$label: ${ratio.toStringAsFixed(2)} > $timeLimit');
    buffer.writeln(
      '| ${row.key} | ${ratio.toStringAsFixed(2)} | $timeLimit | '
      '${ok ? 'ok' : 'OVER'} |',
    );
  }

  // Keyed data and async chains, against riverpod.
  final keyedRun = await Process.run(keyed, [
    '--json=${out.path}/keyed_async.json',
  ]);
  if (keyedRun.exitCode != 0) {
    stderr.write(keyedRun.stderr);
    exit(keyedRun.exitCode);
  }
  final keyedText = keyedRun.stdout as String;
  final keyedRows = _parseRows(keyedText);
  final keyedGuards = StringBuffer();
  for (final label in keyedGuarded) {
    final row = keyedRows.entries.firstWhere((e) => e.key.startsWith(label));
    final ratio = _micros(row.value[0]) / _micros(row.value[1]);
    final ok = ratio <= keyedLimit;
    if (!ok) failures.add('$label: ${ratio.toStringAsFixed(2)} > $keyedLimit');
    keyedGuards.writeln(
      '| ${row.key} (orvo / riverpod) | ${ratio.toStringAsFixed(2)} | '
      '$keyedLimit | ${ok ? 'ok' : 'OVER'} |',
    );
  }

  // Subtree scopes, against riverpod's scoped providers (ADR-0031).
  final scopesRun = await Process.run(scopes, [
    '--json=${out.path}/scopes.json',
  ]);
  if (scopesRun.exitCode != 0) {
    stderr.write(scopesRun.stderr);
    exit(scopesRun.exitCode);
  }
  final scopesText = scopesRun.stdout as String;
  final scopesRows = _parseRows(scopesText);
  for (final label in scopesGuarded) {
    final row = scopesRows.entries.firstWhere((e) => e.key.startsWith(label));
    final ratio = _micros(row.value[0]) / _micros(row.value[1]);
    final ok = ratio <= scopesLimit;
    if (!ok) failures.add('$label: ${ratio.toStringAsFixed(2)} > $scopesLimit');
    keyedGuards.writeln(
      '| ${row.key} (orvo / riverpod) | ${ratio.toStringAsFixed(2)} | '
      '$scopesLimit | ${ok ? 'ok' : 'OVER'} |',
    );
  }

  // Peak memory per node (10k sources + 10k derived), baseline subtracted.
  final baseline = await _peakRss(memory, 'baseline');
  final perNode = <String, double>{};
  for (final (index, name) in [
    // Indices into allLibs() (lib/libs.dart).
    (0, 'orvo'),
    (2, 'preact_signals'),
    (3, 'alien_signals'),
    (4, 'riverpod'),
    (5, 'mobx'),
  ]) {
    final peak = await _peakRss(memory, '$index');
    perNode[name] = (peak - baseline) / 20000;
  }
  await File('${out.path}/memory.json').writeAsString(
    const JsonEncoder.withIndent('  ').convert({
      'nodes': 20000,
      'bytes_per_node': {
        for (final MapEntry(:key, :value) in perNode.entries)
          key: value.round(),
      },
    }),
  );
  final memoryRatio = perNode['orvo']! / perNode['preact_signals']!;
  final memoryOk = memoryRatio <= memoryLimit;
  if (!memoryOk) {
    failures.add('memory: ${memoryRatio.toStringAsFixed(2)} > $memoryLimit');
  }
  buffer
    ..writeln(
      '| Memory per node | ${memoryRatio.toStringAsFixed(2)} | '
      '$memoryLimit | ${memoryOk ? 'ok' : 'OVER'} |',
    )
    ..write(keyedGuards)
    ..writeln()
    ..writeln(keyedText.trim().split('\n').skip(2).join('\n'))
    ..writeln()
    ..writeln(scopesText.trim().split('\n').skip(2).join('\n'))
    ..writeln()
    ..writeln('| Peak memory per node (20k nodes) | Bytes |')
    ..writeln('|---|---|');
  for (final MapEntry(:key, :value) in perNode.entries) {
    buffer.writeln('| $key | ${value.round()} |');
  }

  final report = buffer.toString();
  stdout.write(report);
  await File('${out.path}/report.md').writeAsString(report);
  final summary = Platform.environment['GITHUB_STEP_SUMMARY'];
  if (summary != null) {
    await File(summary).writeAsString(report, mode: FileMode.append);
  }
  if (failures.isNotEmpty) {
    stderr.writeln('Benchmark guard failed:\n  ${failures.join('\n  ')}');
    exit(1);
  }
}

Future<String> _compile(String source, String output) async {
  final result = await Process.run(Platform.resolvedExecutable, [
    'compile',
    'exe',
    source,
    '-o',
    output,
  ]);
  if (result.exitCode != 0) {
    stderr
      ..write(result.stdout)
      ..write(result.stderr);
    exit(result.exitCode);
  }
  return output;
}

/// Peak resident set size in bytes of running [exe] with [arg], measured by
/// /usr/bin/time (GNU on Linux reports KiB, BSD on macOS reports bytes).
Future<int> _peakRss(String exe, String arg) async {
  final linux = Platform.isLinux;
  final result = await Process.run('/usr/bin/time', [
    linux ? '-v' : '-l',
    exe,
    arg,
  ]);
  if (result.exitCode != 0) {
    stderr.write(result.stderr);
    exit(result.exitCode);
  }
  final text = result.stderr as String;
  if (linux) {
    final m = RegExp(r'Maximum resident set size \(kbytes\): (\d+)')
        .firstMatch(text);
    return int.parse(m!.group(1)!) * 1024;
  }
  final m = RegExp(r'(\d+)\s+maximum resident set size').firstMatch(text);
  return int.parse(m!.group(1)!);
}

/// Table rows of compare.dart's output: label -> cells.
Map<String, List<String>> _parseRows(String text) => {
  for (final line in text.split('\n'))
    if (line.startsWith('| ') && !line.startsWith('| Workload'))
      line.split('|').map((c) => c.trim()).toList()[1]: line
          .split('|')
          .map((c) => c.trim())
          .toList()
          .sublist(2)
          .where((c) => c.isNotEmpty)
          .toList(),
};

/// "57.5 ms", "1315 µs" or "43.9 ms, 1000000 listener calls" in µs.
double _micros(String cell) {
  final m = RegExp(r'([\d.]+) (ms|µs)').firstMatch(cell)!;
  final value = double.parse(m.group(1)!);
  return m.group(2) == 'ms' ? value * 1000 : value;
}

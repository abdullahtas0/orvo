// A small property-based test runner.
//
// Each property runs once per seed. Seeds are consecutive integers starting
// at [baseSeed], so a failure is reproduced by running a single seed:
//
//   flutter test --dart-define=ORVO_SEED=1234 --dart-define=ORVO_RUNS=1
//
// --dart-define works on the VM, dart2js and dart2wasm alike (unlike
// Platform.environment, which needs dart:io).
library;

import 'dart:math';

import 'package:test/test.dart';

import 'seeded_random.dart';

/// Number of seeds per property. Override with --dart-define=ORVO_RUNS=n.
const int propertyRuns = int.fromEnvironment('ORVO_RUNS', defaultValue: 200);

/// First seed. Override with --dart-define=ORVO_SEED=n.
const int baseSeed = int.fromEnvironment('ORVO_SEED', defaultValue: 1);

/// Thrown when a property fails, carrying everything needed to reproduce it.
final class PropertyFailure implements Exception {
  PropertyFailure(this.seed, this.cause, this.context);

  final int seed;
  final Object cause;

  /// Optional description of the generated input (for example, the graph).
  final String? context;

  @override
  String toString() {
    final buffer = StringBuffer()
      ..writeln('Property failed for seed $seed.')
      ..writeln(
        'Reproduce: flutter test --dart-define=ORVO_SEED=$seed '
        '--dart-define=ORVO_RUNS=1',
      )
      ..writeln('Cause: $cause');
    if (context != null) {
      buffer
        ..writeln('Input:')
        ..writeln(context);
    }
    return buffer.toString();
  }
}

/// Runs [body] for [runs] seeds starting at [firstSeed]. The body receives a
/// seeded [Random] and may call `describe` to attach the generated input to a
/// failure report. Returns normally if every seed passes, otherwise throws a
/// [PropertyFailure] for the first failing seed.
void checkProperty(
  void Function(Random random, void Function(String) describe) body, {
  int runs = propertyRuns,
  int firstSeed = baseSeed,
}) {
  for (var seed = firstSeed; seed < firstSeed + runs; seed++) {
    String? context;
    try {
      body(SeededRandom(seed), (text) => context = text);
    } on Object catch (error) {
      throw PropertyFailure(seed, error, context);
    }
  }
}

/// Registers a property as a test.
void property(
  String description,
  void Function(Random random, void Function(String) describe) body, {
  int runs = propertyRuns,
}) {
  test('$description [$runs seeds from $baseSeed]', () {
    checkProperty(body, runs: runs);
  });
}

/// Like [checkProperty], for asynchronous bodies (futures, microtasks and
/// zero-duration timers).
Future<void> checkPropertyAsync(
  Future<void> Function(Random random, void Function(String) describe) body, {
  int runs = propertyRuns,
  int firstSeed = baseSeed,
}) async {
  for (var seed = firstSeed; seed < firstSeed + runs; seed++) {
    String? context;
    try {
      await body(SeededRandom(seed), (text) => context = text);
    } on Object catch (error) {
      throw PropertyFailure(seed, error, context);
    }
  }
}

/// Registers an asynchronous property as a test.
void propertyAsync(
  String description,
  Future<void> Function(Random random, void Function(String) describe) body, {
  int runs = propertyRuns,
}) {
  test('$description [$runs seeds from $baseSeed]', () async {
    await checkPropertyAsync(body, runs: runs);
  });
}

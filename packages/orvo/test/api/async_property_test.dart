// Property-based tests for the async and keyed-node invariants
// (INV-22, INV-30..34). Each seed drives a random script: dependency
// changes start runs, runs finish in random order with data or errors,
// futures are read along the way, keys are watched and dropped.
import 'dart:async';

import 'package:orvo/core.dart';
import 'package:test/test.dart';

import '../support/property.dart';

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  propertyAsync('INV-22, INV-30, INV-31, INV-32: only the latest run lands, '
      'previous data is kept, errors surface, futures always complete', (
    random,
    describe,
  ) async {
    final input = state((ref) => 0);
    final runs = <Completer<int>>[];
    final source = asyncDerived((ref) {
      ref.watch(input);
      final run = Completer<int>();
      runs.add(run);
      return run.future;
    });
    final container = OrvoContainer(scheduler: const MicrotaskScheduler());
    final seen = <AsyncValue<int>>[];
    container.listen(
      source,
      (_, next) => seen.add(next),
      fireImmediately: true,
    );

    final futures = <Future<int>>[];
    final steps = <String>[];
    int? lastData;
    for (var i = 0; i < 25; i++) {
      switch (random.nextInt(5)) {
        case 0:
          steps.add('change');
          container.set(input.to(i + 1));
        case 1 || 2:
          final open = [
            for (var r = 0; r < runs.length; r++)
              if (!runs[r].isCompleted) r,
          ];
          if (open.isEmpty) break;
          final r = open[random.nextInt(open.length)];
          final latest = r == runs.length - 1;
          if (random.nextInt(4) == 0) {
            steps.add('fail $r');
            runs[r].completeError(StateError('run $r'));
            await settle();
            if (latest) {
              final value = container.read(source);
              expect(value, isA<AsyncError<int>>(), reason: 'INV-31');
              expect('${value.error}', contains('run $r'), reason: 'INV-31');
            }
          } else {
            steps.add('finish $r');
            runs[r].complete(r);
            await settle();
            if (latest) {
              expect(container.read(source).valueOrNull, r);
              lastData = r;
            }
          }
        case 3:
          steps.add('read future');
          futures.add(container.read(source.future));
        default:
          steps.add('settle');
          await settle();
      }
      describe(steps.join(', '));
      final now = container.read(source);
      if (now is! AsyncData<int> && lastData != null) {
        expect(
          now.valueOrNull,
          lastData,
          reason: 'previous data kept (INV-30)',
        );
      }
    }
    // Every data value a listener ever saw came from the latest run at that
    // moment: run indexes only grow (INV-22).
    final dataSeen = [
      for (final value in seen)
        if (value case AsyncData(:final value)) value,
    ];
    for (var i = 1; i < dataSeen.length; i++) {
      expect(dataSeen[i], greaterThan(dataSeen[i - 1]), reason: 'INV-22');
    }
    // Finish everything still running: every future read completes (INV-32).
    for (final run in runs) {
      if (!run.isCompleted) run.complete(-1);
    }
    await settle();
    for (final future in futures) {
      await future
          .then<void>((_) {}, onError: (_) {})
          .timeout(const Duration(seconds: 1));
    }
    container.dispose();
  }, runs: propertyRuns * 3 ~/ 4);

  propertyAsync('INV-32: disposing completes a pending future', (
    random,
    describe,
  ) async {
    final container = OrvoContainer();
    final source = asyncDerived((ref) => Completer<int>().future);
    final pending = container.read(source.future);
    for (var i = 0; i < random.nextInt(3); i++) {
      await settle();
    }
    container.dispose();
    await expectLater(pending, throwsA(isA<DisposedNodeError>()));
  }, runs: propertyRuns ~/ 4);

  propertyAsync('INV-33, INV-34: one node per key; after the event, exactly '
      'the watched keys are alive', (random, describe) async {
    final created = <String>[];
    final disposed = <String>[];
    final container = OrvoContainer(observer: _Log(created, disposed));
    final cell = family(
      ((int, String) key) => derived(
        (ref) => '${key.$1}${key.$2}',
        name: 'cell(${key.$1}${key.$2})',
      ),
    );
    (int, String) randomKey() => (random.nextInt(3), 'ab'[random.nextInt(2)]);
    final listeners = <(int, String), List<void Function()>>{};
    final steps = <String>[];
    for (var i = 0; i < 30; i++) {
      final key = randomKey();
      switch (random.nextInt(4)) {
        case 0:
          steps.add('watch $key');
          (listeners[key] ??= []).add(container.listen(cell(key), (_, _) {}));
        case 1:
          final stops = listeners[key];
          if (stops == null || stops.isEmpty) break;
          steps.add('unwatch $key');
          stops.removeLast()();
        case 2:
          steps.add('read $key');
          expect(container.read(cell(key)), '${key.$1}${key.$2}');
          expect(
            identical(container.nodeOf(cell(key)), container.nodeOf(cell(key))),
            isTrue,
            reason: 'INV-33',
          );
        default:
          steps.add('settle');
          await settle();
          // Alive: created more times than disposed (a key can be released
          // and built again).
          final live = <String>{
            for (final name in created.toSet())
              if (created.where((n) => n == name).length >
                  disposed.where((n) => n == name).length)
                name,
          };
          final watched = {
            for (final MapEntry(:key, :value) in listeners.entries)
              if (value.isNotEmpty) 'cell(${key.$1}${key.$2})',
          };
          describe(steps.join(', '));
          expect(live, watched, reason: 'INV-34');
      }
    }
    container.dispose();
  }, runs: propertyRuns * 3 ~/ 4);
}

final class _Log implements GraphObserver {
  _Log(this.created, this.disposed);

  final List<String> created;
  final List<String> disposed;

  @override
  void onEvent(GraphEvent event) {
    final label = switch (event) {
      NodeCreated(:final node) => node?.label,
      NodeDisposed(:final node) => node?.label,
      _ => null,
    };
    if (label == null || !label.startsWith('cell(')) return;
    if (event is NodeCreated) created.add(label);
    if (event is NodeDisposed) disposed.add(label);
  }
}

// Property-based tests for the invariants that had only scenario tests
// (docs/INVARIANTS.md): random inputs per seed, checked against a simple
// model. Reproduce a failing seed with
//   flutter test --dart-define=ORVO_SEED=<seed> --dart-define=ORVO_RUNS=1
import 'package:orvo/core.dart';
import 'package:orvo/src/core/graph.dart';
import 'package:test/test.dart';

import '../support/property.dart';

/// Runs effects only when [run] is called: one call is one flush.
final class ManualScheduler implements FlushScheduler {
  void Function()? _flush;

  @override
  void schedule(void Function() flush) => _flush = flush;

  bool get pending => _flush != null;

  void run() {
    final flush = _flush;
    _flush = null;
    flush?.call();
  }
}

void main() {
  // INV-04: a cycle that appears at run time is reported as a CycleError,
  // never as a wrong value or a stack overflow, and the graph recovers when
  // the cycle goes away.
  property('INV-04: run-time cycles are reported and the graph recovers', (
    random,
    describe,
  ) {
    final length = 2 + random.nextInt(8);
    final backTo = random.nextInt(length);
    describe('chain of $length, the last node points back to $backTo');
    final closed = state((ref) => false);
    final base = state((ref) => random.nextInt(100));
    final chain = <DerivedDef<int>>[];
    for (var i = 0; i < length; i++) {
      chain.add(
        derived((ref) {
          if (i == length - 1) {
            return ref.watch(closed)
                ? ref.watch(chain[backTo]) + 1
                : ref.watch(base) + 1;
          }
          return ref.watch(chain[i + 1]) + 1;
        }, name: 'n$i'),
      );
    }
    final container = OrvoContainer();
    final expected = container.read(base) + length;
    expect(container.read(chain.first), expected);
    container.set(closed.to(true));
    expect(() => container.read(chain.first), throwsA(isA<CycleError>()));
    container.set(closed.to(false));
    expect(container.read(chain.first), expected);
    container.dispose();
  });

  // INV-05: with a custom equality, a listener is notified exactly when the
  // value changes under that equality, and a derived node with an equality
  // stops propagation when its result is equal.
  property('INV-05: notifications follow the declared equality', (
    random,
    describe,
  ) {
    final modulus = 2 + random.nextInt(5);
    final writes = [for (var i = 0; i < 30; i++) random.nextInt(20)];
    describe('mod $modulus, writes $writes');
    bool sameClass(int a, int b) => a % modulus == b % modulus;
    final source = state((ref) => 0, equals: sameClass);
    final parity = derived(
      (ref) => ref.watch(source).isEven,
      equals: (a, b) => a == b,
    );
    var downstream = 0;
    final after = derived((ref) {
      downstream++;
      return ref.watch(parity);
    });
    final container = OrvoContainer();
    final seen = <int>[];
    container
      ..listen(source, (_, next) => seen.add(next))
      ..listen(after, (_, _) {});
    var model = 0;
    final expectedSeen = <int>[];
    var expectedDownstream = 1;
    var lastParity = true;
    for (final w in writes) {
      container.set(source.to(w));
      if (!sameClass(model, w)) {
        model = w;
        expectedSeen.add(w);
        if (w.isEven != lastParity) {
          lastParity = w.isEven;
          expectedDownstream++;
        }
      }
    }
    expect(seen, expectedSeen);
    expect(downstream, expectedDownstream);
    container.dispose();
  });

  // INV-10..13 in the core: with random writes, effects that throw at
  // random, and flushes run by hand,
  // - each effect runs at most once per flush (INV-11),
  // - after a flush nothing is pending (INV-12),
  // - every effect whose dependency changed runs in that flush even if
  //   another effect threw, and a failing effect runs again later (INV-13),
  // - effects only run in flushes, never during a write (INV-10 in the
  //   core: a build is a write context that must not run effects).
  property('INV-10..13: flushes run every due effect once and leave nothing '
      'pending, whatever throws', (random, describe) {
    final scheduler = ManualScheduler();
    final graph = Graph(scheduler: scheduler);
    final sourceCount = 2 + random.nextInt(5);
    final sources = [for (var i = 0; i < sourceCount; i++) graph.source(0)];
    final effectCount = 1 + random.nextInt(6);
    final reads = <List<int>>[];
    final throwOn = <int>[];
    final runs = List.filled(effectCount, 0);
    final lastSeen = List<List<int>?>.filled(effectCount, null);
    for (var e = 0; e < effectCount; e++) {
      final picked = {
        for (var k = 0; k < 1 + random.nextInt(sourceCount); k++)
          random.nextInt(sourceCount),
      }.toList();
      reads.add(picked);
      throwOn.add(random.nextInt(4)); // throws when the sum % 4 == this
      graph.effect(() {
        runs[e]++;
        final values = [for (final s in picked) sources[s].value];
        lastSeen[e] = values;
        if (values.fold(0, (a, b) => a + b) % 4 == throwOn[e] &&
            values.any((v) => v != 0)) {
          throw StateError('effect $e fails on $values');
        }
      });
    }
    describe('reads $reads, throwOn $throwOn');
    expect(scheduler.pending, isFalse);
    _lastModel = List.filled(sourceCount, 0);
    for (var turn = 0; turn < 20; turn++) {
      final changed = <int>{};
      final model = [for (final s in sources) s.peek()];
      for (var w = 0; w < 1 + random.nextInt(4); w++) {
        final s = random.nextInt(sourceCount);
        final v = random.nextInt(5);
        sources[s].value = v;
        if (model[s] != v) changed.add(s);
        model[s] = v;
      }
      final before = List.of(runs);
      final valuesBefore = List.of(_lastModel);
      expect(runs, before, reason: 'no effect runs during a write (INV-10)');
      try {
        scheduler.run();
      } on Object {
        // Errors are reported after every due effect ran (INV-12).
      }
      expect(scheduler.pending, isFalse, reason: 'nothing pending (INV-12)');
      _lastModel = List.of(model);
      for (var e = 0; e < effectCount; e++) {
        final delta = runs[e] - before[e];
        expect(delta, lessThanOrEqualTo(1), reason: 'once per flush (INV-11)');
        final due = reads[e].any(
          (s) => changed.contains(s) && model[s] != valuesBefore[s],
        );
        final current = [for (final s in reads[e]) model[s]];
        if (delta == 1) expect(lastSeen[e], current);
        if (due && !_listEquals(lastSeen[e]!, current)) {
          fail('effect $e is stale after the flush (INV-13)');
        }
      }
    }
  });

  // INV-20: after a container is disposed, every operation throws and no
  // computation runs.
  property('INV-20: nothing runs after dispose', (random, describe) {
    var computes = 0;
    final s = state((ref) => 1);
    final d = derived((ref) {
      computes++;
      return ref.watch(s) * 2;
    });
    final a = action((ref, int x) {
      computes++;
      return x;
    });
    final container = OrvoContainer();
    final seen = <int>[];
    container.listen(d, (_, next) => seen.add(next));
    for (var i = 0; i < random.nextInt(5); i++) {
      container.set(s.to(random.nextInt(10)));
    }
    container.dispose();
    final computesAtDispose = computes;
    final seenAtDispose = seen.length;
    final ops = <void Function()>[
      () => container.read(d),
      () => container.read(s),
      () => container.set(s.to(99)),
      () => container.listen(d, (_, _) {}),
      () => container.read(derived((ref) => ++computes)),
    ];
    final order = [for (var i = 0; i < 8; i++) random.nextInt(ops.length)];
    describe('ops after dispose: $order');
    for (final i in order) {
      expect(ops[i], throwsA(anything));
    }
    // `run` never throws; `runOrThrow` reports the reason.
    expect(container.run(a, 1), completion(isNull));
    expect(
      container.runOrThrow(a, 1),
      throwsA(
        isA<ActionCancelled>().having(
          (e) => e.reason,
          'reason',
          ActionCancelReason.disposed,
        ),
      ),
    );
    expect(computes, computesAtDispose);
    expect(seen, hasLength(seenAtDispose));
  });

  // INV-50 and INV-51: every effective write is reported, and the value of
  // a sensitive node never reaches an observer or a snapshot, whatever the
  // value describer does.
  property('INV-50/51: writes are reported; sensitive values never leak', (
    random,
    describe,
  ) {
    final events = <GraphEvent>[];
    final container = OrvoContainer(
      observer: _Collect(events),
      describeValue: (value) => '$value', // shows everything it is given
    );
    final count = 2 + random.nextInt(6);
    final sensitive = [for (var i = 0; i < count; i++) random.nextBool()];
    final defs = [
      for (var i = 0; i < count; i++)
        state(
          (ref) => sensitive[i] ? 'secret-$i-0' : 'plain-$i-0',
          name: 's$i',
          sensitive: sensitive[i],
        ),
    ];
    // A derived node over sensitive input is itself declared sensitive.
    final joined = [
      for (var j = 0; j < 1 + random.nextInt(3); j++)
        () {
          final picked = {for (var k = 0; k < 2; k++) random.nextInt(count)}
              .toList();
          return derived(
            (ref) => [for (final p in picked) ref.watch(defs[p])].join('+'),
            name: 'd$j',
            sensitive: picked.any((p) => sensitive[p]),
          );
        }(),
    ];
    describe('sensitive $sensitive');
    for (final d in joined) {
      container.listen(d, (_, _) {});
    }
    final writes = List.filled(count, 0);
    for (var w = 0; w < 20; w++) {
      final i = random.nextInt(count);
      final value = '${sensitive[i] ? 'secret' : 'plain'}-$i-${w + 1}';
      container.set(defs[i].to(value));
      writes[i]++;
    }
    final texts = [
      for (final e in events)
        switch (e) {
          SourceWritten(:final value) => value,
          NodeChanged(:final value) => value,
          _ => '$e',
        },
      for (final node in container.inspect().nodes) '${node.value}',
    ];
    for (final text in texts) {
      expect(text, isNot(contains('secret')), reason: 'INV-51');
    }
    for (var i = 0; i < count; i++) {
      final reported = events.whereType<SourceWritten>().where(
        (e) => e.node?.label == 's$i',
      );
      expect(reported, hasLength(writes[i]), reason: 'INV-50: s$i');
      if (!sensitive[i] && writes[i] > 0) {
        expect(reported.last.value, startsWith('plain-$i-'));
      }
    }
    container.dispose();
  });

  // INV-23 and INV-24: for any sequence of raw lifecycle states (in any
  // order, with skips, as platforms deliver them), hidden and visible
  // alternate, hidden comes before suspension, hidden runs exactly when the
  // app stops being visible, and the same sequence always gives the same
  // transitions.
  property('INV-23/24: lifecycle transitions are deterministic and hidden '
      'always runs before the app stops being visible', (random, describe) {
    final raw = [
      for (var i = 0; i < 1 + random.nextInt(25); i++)
        RawLifecycleState.values[random.nextInt(
          RawLifecycleState.values.length,
        )],
    ];
    describe('raw: ${raw.map((r) => r.name).join(' ')}');
    List<LifecycleTransition> replay() {
      final controller = LifecycleController(Graph());
      final log = <LifecycleTransition>[];
      for (final t in LifecycleTransition.values) {
        controller.on(t, () => log.add(t));
      }
      raw.forEach(controller.handle);
      return log;
    }

    final log = replay();
    expect(replay(), log, reason: 'deterministic (INV-23)');

    var visible = true;
    var suspended = false;
    var expectedHidden = 0;
    for (final r in raw) {
      final next = AppLifecycle.fromRaw(r);
      if (visible && !next.visible) expectedHidden++;
      visible = next.visible;
      suspended = next.suspended;
    }
    expect(
      log.where((t) => t == LifecycleTransition.hidden),
      hasLength(expectedHidden),
      reason: 'hidden runs every time the app stops being visible (INV-24)',
    );
    var shown = true;
    var hiddenSinceShown = false;
    for (final t in log) {
      switch (t) {
        case LifecycleTransition.hidden:
          expect(shown, isTrue, reason: 'hidden only after visible');
          shown = false;
          hiddenSinceShown = true;
        case LifecycleTransition.visible:
          expect(shown, isFalse, reason: 'visible only after hidden');
          shown = true;
          hiddenSinceShown = false;
        case LifecycleTransition.suspended:
          expect(hiddenSinceShown, isTrue, reason: 'saved before suspension');
        case LifecycleTransition.resumedFromSuspension:
          break;
      }
    }
    expect(shown, visible);
    expect(suspended, isA<bool>());
  });
}

/// The source values after the previous turn (INV-10..13 property).
List<int> _lastModel = const [];

bool _listEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

final class _Collect implements GraphObserver {
  _Collect(this.events);

  final List<GraphEvent> events;

  @override
  void onEvent(GraphEvent event) => events.add(event);
}

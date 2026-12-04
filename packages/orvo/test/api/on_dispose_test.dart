// ADR-0039: ref.onDispose and a public container.isDisposed. Scenario
// tests, and a property test for INV-59: every value a computation built
// is released exactly once, and only when it is replaced or its node goes.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:test/test.dart';

import '../support/property.dart';

void main() {
  late OrvoContainer c;
  setUp(() => c = OrvoContainer());
  tearDown(() => c.dispose());

  group('derived', () {
    test('runs before it computes again, and on container dispose', () {
      final log = <String>[];
      final source = state((ref) => 0);
      final service = derived((ref) {
        final v = ref.watch(source);
        ref.onDispose(() => log.add('dispose $v'));
        return 'service $v';
      });
      final container = OrvoContainer();
      container.listen(service, (_, _) {});
      expect(container.read(service), 'service 0');
      container.set(source.to(1));
      expect(container.read(service), 'service 1');
      expect(log, ['dispose 0']);
      container.dispose();
      expect(log, ['dispose 0', 'dispose 1']);
    });

    test('runs when a keyed node is released', () async {
      final log = <int>[];
      final item = family(
        (int id) => derived((ref) {
          ref.onDispose(() => log.add(id));
          return id;
        }),
      );
      final stop = c.listen(item(1), (_, _) {});
      expect(log, isEmpty);
      stop();
      await Future<void>.delayed(Duration.zero);
      expect(log, [1]);
    });

    test('several callbacks run in order; an error does not stop the '
        'others and goes to the zone', () async {
      final log = <String>[];
      final errors = <Object>[];
      await runZonedGuarded(() async {
        final container = OrvoContainer();
        final d = derived((ref) {
          ref
            ..onDispose(() => log.add('a'))
            ..onDispose(() => throw StateError('b'))
            ..onDispose(() => log.add('c'));
          return 0;
        });
        container.read(d);
        container.dispose();
      }, (e, _) => errors.add(e));
      expect(log, ['a', 'c']);
      expect(errors, [isStateError]);
    });

    test('in a scope: with the scope', () {
      final log = <String>[];
      final id = state((ref) => 'root');
      final greeting = derived((ref) {
        final who = ref.watch(id);
        ref.onDispose(() => log.add(who));
        return 'hi $who';
      });
      final scope = c.scope(overrides: [id.overrideWithValue('scoped')]);
      expect(scope.read(greeting), 'hi scoped');
      scope.dispose();
      expect(log, ['scoped']);
    });
  });

  test('state initial value: runs when the container is disposed', () {
    final log = <String>[];
    final controller = state((ref) {
      ref.onDispose(() => log.add('closed'));
      return StreamController<int>();
    });
    final container = OrvoContainer();
    container.read(controller);
    container.set(controller.to(StreamController<int>()));
    expect(log, isEmpty); // a write is not a new initial value
    container.dispose();
    expect(log, ['closed']);
  });

  group('async work', () {
    test('runs when the next run starts, and on dispose', () async {
      final log = <String>[];
      final source = state((ref) => 0);
      final load = asyncDerived((ref) async {
        final v = ref.watch(source);
        ref.onDispose(() => log.add('run $v'));
        await Future<void>.delayed(Duration.zero);
        return v;
      });
      final container = OrvoContainer();
      container.listen(load, (_, _) {});
      await container.read(load.future);
      container.set(source.to(1));
      await container.read(load.future);
      expect(log, ['run 0']);
      container.dispose();
      expect(log, ['run 0', 'run 1']);
    });

    test('registered after the run was superseded: runs at once', () async {
      final log = <String>[];
      final source = state((ref) => 0);
      final gate = Completer<void>();
      final load = asyncDerived((ref) async {
        final v = ref.watch(source);
        if (v == 0) await gate.future;
        ref.onDispose(() => log.add('run $v'));
        return v;
      });
      c.listen(load, (_, _) {});
      c.set(source.to(1));
      await c.read(load.future);
      expect(log, isEmpty);
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(log, ['run 0']);
    });
  });

  test('action: when the run ends', () async {
    final log = <String>[];
    final upload = action((ref, String name) async {
      ref.onDispose(() => log.add('cleanup $name'));
      await Future<void>.delayed(Duration.zero);
      log.add('done $name');
    });
    await c.run(upload, 'a');
    expect(log, ['done a', 'cleanup a']);
  });

  test('container: when it is disposed', () {
    final log = <String>[];
    final container = OrvoContainer()..onDispose(() => log.add('bye'));
    final scope = container.scope()..onDispose(() => log.add('scope'));
    expect(container.isDisposed, isFalse);
    container.dispose();
    expect(container.isDisposed, isTrue);
    expect(scope.isDisposed, isTrue);
    expect(log, containsAll(['bye', 'scope']));
    container.onDispose(() => log.add('late'));
    expect(log.last, 'late');
  });

  property('INV-59: what a computation built is released exactly once, '
      'when it is replaced or its node goes', (random, describe) {
    FakeAsync().run((async) {
      // Each computation builds a resource; its onDispose releases it.
      final live = <String, int>{}; // resource -> times released
      var made = 0;
      final sources = [for (var i = 0; i < 3; i++) state((ref) => 0)];
      final derivedNodes = [
        for (var i = 0; i < 3; i++)
          derived((ref) {
            final v =
                ref.watch(sources[i % 3]) + ref.watch(sources[(i + 1) % 3]);
            final r = 'd$i#${made++}';
            live[r] = 0;
            ref.onDispose(() => live[r] = live[r]! + 1);
            return v;
          }),
      ];
      final keyed = family(
        (int k) => derived((ref) {
          final r = 'k$k#${made++}';
          live[r] = 0;
          ref.onDispose(() => live[r] = live[r]! + 1);
          return ref.watch(sources[k % 3]);
        }),
      );
      final asyncs = [
        for (var i = 0; i < 2; i++)
          asyncDerived((ref) async {
            final v = ref.watch(sources[i]);
            final r = 'a$i#${made++}';
            live[r] = 0;
            ref.onDispose(() => live[r] = live[r]! + 1);
            await Future<void>.delayed(Duration(milliseconds: v % 3));
            return v;
          }),
      ];
      final container = OrvoContainer();
      final stops = <void Function()>[];
      final steps = <String>[];
      // The resource each node holds now (its latest computation).
      bool current(String r) {
        final prefix = r.substring(0, r.indexOf('#'));
        final n = int.parse(r.substring(r.indexOf('#') + 1));
        return !live.keys.any(
          (o) =>
              o.startsWith('$prefix#') &&
              int.parse(o.substring(o.indexOf('#') + 1)) > n,
        );
      }

      for (var step = 0; step < 30; step++) {
        switch (random.nextInt(5)) {
          case 0:
            final i = random.nextInt(3);
            steps.add('set $i');
            container.update(sources[i], (v) => v + 1);
          case 1:
            final i = random.nextInt(3);
            steps.add('listen d$i');
            stops.add(container.listen(derivedNodes[i], (_, _) {}));
          case 2:
            final k = random.nextInt(3);
            steps.add('listen k$k');
            stops.add(container.listen(keyed(k), (_, _) {}));
          case 3:
            final i = random.nextInt(2);
            steps.add('listen a$i');
            stops.add(container.listen(asyncs[i], (_, _) {}));
          default:
            if (stops.isNotEmpty) {
              steps.add('stop');
              stops.removeAt(random.nextInt(stops.length))();
            }
        }
        async.elapse(const Duration(milliseconds: 2));
        describe(steps.join(', '));
        for (final MapEntry(key: r, value: times) in live.entries) {
          expect(times, lessThanOrEqualTo(1), reason: '$r released twice');
          // A resource that is not its node's latest one was replaced, so
          // it is released (async work: at the start of the next run).
          if (!current(r)) {
            expect(times, 1, reason: '$r replaced, not released');
          }
        }
      }
      container.dispose();
      async.flushMicrotasks();
      for (final MapEntry(key: r, value: times) in live.entries) {
        expect(times, 1, reason: '$r after dispose');
      }
    });
  });
}

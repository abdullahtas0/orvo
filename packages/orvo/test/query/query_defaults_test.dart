// ADR-0044: container-wide query defaults and invalidate(restartLoading:).
// Scenario tests, and a property test for INV-64: a query's setting is its
// own when given, the container's default otherwise.
@Tags(['flutter'])
library;

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo/query.dart';
import 'package:orvo/testing.dart';

import '../support/property.dart' show baseSeed, propertyRuns;
import '../support/seeded_random.dart';

void main() {
  group('QueryDefaults', () {
    test('turn the refetch triggers off for every query that does not set '
        'its own', () {
      FakeAsync().run((async) {
        final requests = <String>[];
        final bookings = query((ref) async => requests.add('bookings'));
        final profile = query(
          (ref) async => requests.add('profile'),
          refetchOnVisible: true, // its own setting wins
        );
        final c = OrvoContainer(
          retry: RetryPolicy.none,
          queryDefaults: const QueryDefaults(
            refetchOnVisible: false,
            refetchOnReconnect: false,
          ),
        );
        c
          ..listen(bookings, (_, _) {})
          ..listen(profile, (_, _) {});
        async.flushMicrotasks();
        requests.clear();
        simulateLifecycle(c, LifecycleScript.mobileToBackground);
        simulateLifecycle(c, LifecycleScript.mobileToForeground);
        c.set(online.to(false));
        c.set(online.to(true));
        async.flushMicrotasks();
        expect(requests, ['profile']);
        c.dispose();
      });
    });

    test('stale time and cache time', () {
      FakeAsync().run((async) {
        var loads = 0;
        final q = query((ref) async => ++loads);
        final c = OrvoContainer(
          retry: RetryPolicy.none,
          queryDefaults: const QueryDefaults(
            staleTime: Duration(minutes: 1),
            cacheTime: Duration(seconds: 10),
          ),
        );
        final stop = c.listen(q, (_, _) {});
        async.flushMicrotasks();
        stop();
        async.elapse(const Duration(seconds: 5));
        c.listen(q, (_, _) {})(); // fresh, cached: no load
        async.flushMicrotasks();
        expect(loads, 1);
        async.elapse(const Duration(seconds: 11)); // released
        c.listen(q, (_, _) {});
        async.flushMicrotasks();
        expect(loads, 2);
        c.dispose();
      });
    });

    test('scopes use the root defaults', () {
      FakeAsync().run((async) {
        var loads = 0;
        final q = query((ref) async => ++loads);
        final c = testContainer(
          retry: RetryPolicy.none,
          queryDefaults: const QueryDefaults(staleTime: Duration(hours: 1)),
        );
        final scope = c.scope();
        scope.listen(q, (_, _) {})();
        async.flushMicrotasks();
        scope.listen(q, (_, _) {});
        async.flushMicrotasks();
        expect(loads, 1);
        c.dispose();
      });
    });

    testWidgets('OrvoScope(queryDefaults:) is root only', (tester) async {
      await tester.pumpWidget(
        const OrvoScope(
          child: OrvoScope(
            queryDefaults: QueryDefaults(refetchOnVisible: false),
            child: SizedBox(),
          ),
        ),
      );
      expect(tester.takeException(), isA<NestedScopeError>());
    });
  });

  group('invalidate(restartLoading: false)', () {
    test('a load in flight is not restarted and counts as the reload', () {
      FakeAsync().run((async) {
        final started = <int>[];
        final cancelled = <int>[];
        var n = 0;
        final list = query((ref) async {
          final run = ++n;
          started.add(run);
          ref.cancelSignal.onCancel(() => cancelled.add(run));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          return run;
        });
        final c = OrvoContainer(retry: RetryPolicy.none);
        c.listen(list, (_, _) {});
        async.elapse(const Duration(milliseconds: 150));
        unawaited(c.refresh(list)); // the app came back: a trigger loads
        async.elapse(const Duration(milliseconds: 20));
        c.invalidate(list, restartLoading: false); // the channel reconnects
        async.elapse(const Duration(milliseconds: 200));
        expect(started, [1, 2]);
        expect(cancelled, isNot(contains(2))); // run 2 was not cut short
        expect(c.read(list).valueOrNull, 2);
        // The mark is gone: watching again does not reload.
        c.listen(list, (_, _) {});
        async.flushMicrotasks();
        expect(started, [1, 2]);
        c.dispose();
      });
    });

    test('by default the load restarts', () {
      FakeAsync().run((async) {
        final started = <int>[];
        var n = 0;
        final list = query((ref) async {
          started.add(++n);
          await Future<void>.delayed(const Duration(milliseconds: 100));
          return n;
        });
        final c = OrvoContainer(retry: RetryPolicy.none);
        c.listen(list, (_, _) {});
        async.elapse(const Duration(milliseconds: 20));
        c.invalidate(list);
        async.elapse(const Duration(milliseconds: 200));
        expect(started, [1, 2]);
        c.dispose();
      });
    });

    test('not loading: reloads as usual', () {
      FakeAsync().run((async) {
        var loads = 0;
        final list = query((ref) async => ++loads);
        final c = OrvoContainer(retry: RetryPolicy.none);
        c.listen(list, (_, _) {});
        async.flushMicrotasks();
        c.invalidate(list, restartLoading: false);
        async.flushMicrotasks();
        expect(loads, 2);
        c.dispose();
      });
    });
  });

  test('INV-64: a setting is the query\'s own when given, the default '
      'otherwise', () {
    for (var seed = baseSeed; seed < baseSeed + propertyRuns; seed++) {
      final random = SeededRandom(seed);
      bool? pick() => switch (random.nextInt(3)) {
        0 => null,
        1 => true,
        _ => false,
      };
      final own = pick();
      final byDefault = random.nextBool();
      FakeAsync().run((async) {
        var loads = 0;
        final q = query((ref) async => ++loads, refetchOnVisible: own);
        final c = OrvoContainer(
          retry: RetryPolicy.none,
          queryDefaults: QueryDefaults(refetchOnVisible: byDefault),
        );
        c.listen(q, (_, _) {});
        async.flushMicrotasks();
        simulateLifecycle(c, LifecycleScript.mobileToBackground);
        simulateLifecycle(c, LifecycleScript.mobileToForeground);
        async.flushMicrotasks();
        final expected = (own ?? byDefault) ? 2 : 1;
        expect(
          loads,
          expected,
          reason: 'seed $seed: own $own, default $byDefault',
        );
        c.dispose();
      });
    }
  });
}

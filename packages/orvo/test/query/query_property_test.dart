// ADR-0023, property-based: random sequences of watching, time passing,
// hiding and showing the app, going offline and online, invalidating and
// failing requests, in fake time. After every step:
// - INV-35: at most one request in flight per key;
// - INV-36: no request starts while the key's data is fresh;
// - INV-37: no request starts for an unwatched key, and none while the
//   app is hidden (no polling, no trigger).
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:orvo/query.dart';
import 'package:test/test.dart';

import '../support/property.dart';

void main() {
  property('INV-35/36/37: one request at a time, never for fresh data, '
      'never unwatched or hidden', (random, describe) {
    FakeAsync().run((async) {
      final start = DateTime.utc(2026);
      final container = OrvoContainer(
        clock: () => start.add(async.elapsed),
        scheduler: const MicrotaskScheduler(),
      );
      const staleTime = Duration(seconds: 30);
      const cacheTime = Duration(seconds: 20);
      final unwatchedSince = <int, Duration>{};
      final inFlight = <int, int>{};
      final lastSuccess = <int, DateTime>{};
      final invalidated = <int>{};
      final retryExpected = <int>{};
      final failuresInARow = <int, int>{};
      final watchers = <int, List<void Function()>>{};
      var failNext = 0;
      var hidden = false;
      final steps = <String>[];
      // Recorded, not thrown: a throw inside the fetch would just be a failed
      // load, caught (and retried) by the query.
      final violations = <String>[];

      // Counted before `listen` is called: listening starts the first load
      // synchronously, before `listen` returns.
      final watchCount = <int, int>{};
      bool watched(int id) => (watchCount[id] ?? 0) > 0;

      late final Family<int, AsyncDerivedDef<String>> item;
      item = family(
        (int id) => query(
          (ref) {
            final now = start.add(async.elapsed);
            final last = lastSuccess[id];
            final fresh =
                last != null &&
                now.difference(last) < staleTime &&
                !invalidated.contains(id);
            // A retry after a failure is allowed whatever the age of earlier
            // data, and while hidden: it continues a load that started while
            // stale and visible. The model expects one after each of the
            // first three failures in a row (the default policy).
            final retrying = retryExpected.remove(id);
            if (!retrying) failuresInARow[id] = 0;
            if (fresh && !retrying) {
              violations.add('INV-36: request for fresh key $id');
            }
            if (!watched(id)) {
              violations.add('INV-37: request for unwatched key $id');
            }
            if (hidden && !retrying) {
              violations.add('INV-37: request while hidden');
            }
            final n = inFlight[id] = (inFlight[id] ?? 0) + 1;
            if (n > 1) {
              violations.add('INV-35: $n requests for key $id');
            }
            final result = Completer<String>();
            final shouldFail = failNext > 0;
            if (shouldFail) failNext--;
            final timer = Timer(const Duration(milliseconds: 100), () {
              inFlight[id] = inFlight[id]! - 1;
              if (shouldFail) {
                final n = failuresInARow[id] = (failuresInARow[id] ?? 0) + 1;
                if (n <= 3) retryExpected.add(id);
                result.completeError(const FormatException('down'));
              } else {
                lastSuccess[id] = start.add(async.elapsed);
                invalidated.remove(id);
                result.complete('item $id');
              }
            });
            ref.cancelSignal.onCancel(() {
              if (result.isCompleted || !timer.isActive) return;
              timer.cancel();
              inFlight[id] = inFlight[id]! - 1;
              result.completeError(StateError('cancelled'));
            });
            return result.future;
          },
          staleTime: staleTime,
          cacheTime: cacheTime,
        ),
      );

      for (var i = 0; i < 60; i++) {
        final id = random.nextInt(3);
        final op = random.nextInt(9);
        switch (op) {
          case 0 || 1 when !hidden:
            steps.add('watch $id');
            // Unwatched for its cache time: released, so its data is gone
            // and the new node loads again.
            final since = unwatchedSince.remove(id);
            if (since != null && async.elapsed - since >= cacheTime) {
              lastSuccess.remove(id);
              retryExpected.remove(id);
            }
            watchCount[id] = (watchCount[id] ?? 0) + 1;
            (watchers[id] ??= []).add(container.listen(item(id), (_, _) {}));
          case 2:
            final list = watchers[id];
            if (list == null || list.isEmpty) break;
            steps.add('unwatch $id');
            list.removeLast()();
            watchCount[id] = watchCount[id]! - 1;
            if (watchCount[id] == 0) unwatchedSince[id] = async.elapsed;
          case 3 || 4:
            final seconds = random.nextInt(45);
            steps.add('wait ${seconds}s');
            // After the current event, a key still unwatched has its load
            // or retry cancelled; the next watcher starts over. Watched
            // again in the same event, it keeps going.
            for (final key in [0, 1, 2]) {
              if (!watched(key)) retryExpected.remove(key);
            }
            async.elapse(Duration(seconds: seconds));
          case 5:
            hidden = !hidden;
            steps.add(hidden ? 'hide' : 'show');
            container.lifecycle.handle(
              hidden ? RawLifecycleState.hidden : RawLifecycleState.resumed,
            );
          case 6 when !hidden:
            final on = random.nextBool();
            steps.add(on ? 'online' : 'offline');
            container.set(online.to(on));
          case 7 when !hidden:
            steps.add('invalidate $id');
            invalidated.add(id);
            // A watched key starts over: the next request is not a retry.
            if (watched(id)) retryExpected.remove(id);
            container.invalidate(item(id));
          case 8:
            steps.add('fail next');
            failNext++;
          default:
            break;
        }
        async.flushMicrotasks();
        if (violations.isNotEmpty) {
          fail('${violations.first}\nafter: ${steps.join(', ')}');
        }
      }
      describe(steps.join(', '));
      container.dispose();
      async.flushMicrotasks();
    });
  });
}

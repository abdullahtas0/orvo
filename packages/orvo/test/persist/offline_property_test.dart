// ADR-0030, property-based, in fake time: random enqueues, the connection
// going and coming, the server answering or failing late, time passing, and
// the app restarting (a new container on the same store). After every step:
// - INV-47: nothing is sent while offline;
// - one call in flight at most;
// - a call reaches the server only after every call queued before it
//   succeeded (order, at least once).
// At the end, online with a healthy server, every queued call has
// succeeded, in queue order: nothing was lost.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:orvo/persist.dart';
import 'package:orvo/query.dart';

import '../support/property.dart';

void main() {
  property('INV-47: in order, never offline, nothing lost across restarts', (
    random,
    _,
  ) {
    final steps = <String>[];
    FakeAsync().run((async) {
      final store = MemoryPersistStore();
      var isOnline = true;
      final inFlight = <(int, Completer<void>)>[];
      final succeeded = <int>[];
      final enqueued = <int>[];
      // Recorded, not thrown: a throw in the action is just a failed call.
      final violations = <String>[];

      late final ActionDef<int, void> send;
      send = action((ref, int n) {
        if (!isOnline) violations.add('sent $n while offline');
        if (inFlight.isNotEmpty) violations.add('two in flight');
        // Order: everything queued before n has succeeded.
        final before = enqueued.sublist(0, enqueued.indexOf(n));
        if (!before.every(succeeded.contains)) {
          violations.add('$n before $before succeeded');
        }
        final c = Completer<void>();
        inFlight.add((n, c));
        return c.future.then((_) => succeeded.add(n));
      }, name: 'send');
      final queue = offlineQueue(
        key: 'q',
        actions: [
          send.queued(
            id: 'send',
            codec: PersistCodec(encode: (n) => '$n', decode: int.parse),
          ),
        ],
        retry: const RetryPolicy.exponential(maxRetries: 100),
      );

      OrvoContainer open() {
        final c = OrvoContainer(
          overrides: [persistStore.overrideWithValue(store)],
        );
        c.set(online.to(isOnline));
        c.read(queue.status);
        return c;
      }

      var c = open();
      var next = 0;
      for (var step = 0; step < 40; step++) {
        switch (random.nextInt(7)) {
          case 0 || 1:
            final n = next++;
            enqueued.add(n);
            steps.add('enqueue $n');
            c.enqueue(queue, send, n);
          case 2:
            isOnline = !isOnline;
            steps.add(isOnline ? 'online' : 'offline');
            c.set(online.to(isOnline));
          case 3 when inFlight.isNotEmpty:
            final (n, done) = inFlight.removeAt(0);
            if (random.nextInt(3) == 0) {
              steps.add('fail $n');
              done.completeError(Exception('timeout'));
            } else {
              steps.add('ok $n');
              done.complete();
            }
          case 4:
            final ms = random.nextInt(3000);
            steps.add('wait $ms');
            async.elapse(Duration(milliseconds: ms));
          case 5:
            steps.add('restart');
            // A call in flight is lost with the process: it neither
            // succeeds nor fails here, so it is still queued.
            inFlight.clear();
            c.dispose();
            async.flushMicrotasks();
            c = open();
          default:
            steps.add('nothing');
        }
        async.flushMicrotasks();
        if (violations.isNotEmpty) throw StateError('$violations; $steps');
      }
      // The end: online, a healthy server.
      isOnline = true;
      c.set(online.to(true));
      for (var i = 0; i < 1000; i++) {
        async.flushMicrotasks();
        if (inFlight.isNotEmpty) {
          inFlight.removeAt(0).$2.complete();
          continue;
        }
        if (c.read(queue.status).pending.isEmpty) break;
        async.elapse(const Duration(seconds: 30));
      }
      if (violations.isNotEmpty) throw StateError('$violations; $steps');
      final distinct = <int>[];
      for (final n in succeeded) {
        if (!distinct.contains(n)) distinct.add(n);
      }
      if (distinct.join(',') != enqueued.join(',')) {
        throw StateError('succeeded $succeeded, enqueued $enqueued; $steps');
      }
      c.dispose();
      async.flushMicrotasks();
    });
  });
}

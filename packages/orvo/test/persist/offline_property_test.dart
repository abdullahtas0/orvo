// ADR-0030, property-based, in fake time: random enqueues, the connection
// going and coming, the server answering or failing late, the store failing
// to read, time passing, and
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
  for (final slow in [false, true]) {
    _run(slow: slow);
  }
}

/// A session's view of the store on disk. With `slow`, `read` answers after
/// a random time. The first [failures] reads fail. A session that ended reads and writes nothing more, as a
/// killed app would not.
final class _SessionStore implements PersistStore {
  _SessionStore(this.disk, this.delay, this.failures);

  final Map<String, String> disk;
  final Duration? delay;
  int failures;
  bool killed = false;

  @override
  FutureOr<String?> read(String key) {
    final wait = delay;
    if (wait == null) return _answer(key);
    return Future.delayed(wait, () => _answer(key));
  }

  String? _answer(String key) {
    if (failures-- > 0) throw Exception('locked');
    return disk[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (!killed) disk[key] = value;
  }
}

void _run({required bool slow}) {
  property('INV-47: in order, never offline, nothing lost across restarts'
      '${slow ? ' (a store that reads asynchronously)' : ''}', (random, _) {
    final steps = <String>[];
    // The failed reads are reported to the zone.
    (Object, StackTrace)? failure;
    runZonedGuarded(
      () => FakeAsync().run((async) {
        final disk = <String, String>{};
        late _SessionStore store;
        // Calls whose enqueue has not completed: not promised to survive.
        final unconfirmed = <int>{};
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
          store = _SessionStore(
            disk,
            slow ? Duration(milliseconds: random.nextInt(1500)) : null,
            random.nextInt(3) == 0 ? 1 + random.nextInt(3) : 0,
          );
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
              unconfirmed.add(n);
              c
                  .enqueue(queue, send, n)
                  .then<void>(
                    (_) => unconfirmed.remove(n),
                    // The session ended before its calls could be stored.
                    onError: (Object e) {
                      if (e is! DisposedNodeError) violations.add('$n: $e');
                    },
                  );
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
              if (!slow && store.failures < 0 && unconfirmed.isNotEmpty) {
                violations.add('$unconfirmed not stored at once');
              }
              enqueued.removeWhere(unconfirmed.contains);
              unconfirmed.clear();
              store.killed = true;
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
          final status = c.read(queue.status);
          final isDone = status.pending.isEmpty && status.lastError == null;
          if (isDone && i > 1) break;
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
      }),
      (error, stackTrace) {
        if (error is! PersistError) failure ??= (error, stackTrace);
      },
    );
    if (failure case (final error, final stackTrace)?) {
      Error.throwWithStackTrace(error, stackTrace);
    }
  });
}

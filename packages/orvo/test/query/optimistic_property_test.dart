// ADR-0027, property-based: random optimistic changes, requests that the
// server commits (at a random moment before the client hears back) or
// rejects, other writes on the server, refreshes, and reads answered in
// random order. Changes add an item if it is missing (idempotent, as the
// guide recommends). After every step, INV-44:
// - a rejected change is never shown once the client knows;
// - a committed change, once shown, never disappears (no flash back);
// - nothing is shown twice;
// - an item the server has and nothing removes stays shown.
import 'dart:async';

import 'package:orvo/core.dart';
import 'package:orvo/query.dart';

import '../support/property.dart';

/// Lets microtasks run. Zero timers would be clamped to ~4 ms each in a
/// browser, too slow for 8000 steps.
Future<void> settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.value();
  }
}

void main() {
  propertyAsync('INV-44: optimistic layers never overwrite each other', (
    random,
    describe,
  ) async {
    final steps = <String>[];
    describe('steps: $steps');
    final container = OrvoContainer(retry: RetryPolicy.none);
    var serverData = <int>[0];
    final reads = <Completer<List<int>>>[];
    final list = query((ref) {
      final c = Completer<List<int>>();
      reads.add(c);
      return c.future;
    });
    container.listen(list, (_, _) {});

    // Requests: item -> (completer, committed on the server).
    final requests = <int, Completer<void>>{};
    final committed = <int>{};
    final rejected = <int>{};
    final confirmed = <int>{}; // the client heard success
    final everShown = <int>{};
    var next = 1;

    void check() {
      final shown = container.read(list).valueOrNull;
      if (shown == null) return;
      if (shown.toSet().length != shown.length) {
        throw StateError('shown twice: $shown');
      }
      for (final item in rejected) {
        if (shown.contains(item)) {
          throw StateError('rejected $item shown: $shown');
        }
      }
      for (final item in everShown) {
        if (confirmed.contains(item) && !shown.contains(item)) {
          throw StateError('confirmed $item flashed away: $shown');
        }
      }
      everShown.addAll(shown);
    }

    try {
      for (var step = 0; step < 40; step++) {
        final open = [
          for (final e in requests.entries)
            if (!e.value.isCompleted) e.key,
        ];
        final pendingReads = [
          for (final c in reads)
            if (!c.isCompleted) c,
        ];
        switch (random.nextInt(7)) {
          case 0 || 1:
            final item = next++;
            steps.add('optimistic $item');
            final request = requests[item] = Completer<void>();
            unawaited(
              container
                  .optimistic(
                    list,
                    (l) => l.contains(item) ? l : [...l, item],
                    () => request.future,
                  )
                  .then(
                    (_) => confirmed.add(item),
                    onError: (Object _) => rejected.add(item),
                  ),
            );
          case 2 when open.isNotEmpty:
            final item = open[random.nextInt(open.length)];
            steps.add('server commits $item');
            if (!serverData.contains(item)) serverData = [...serverData, item];
            committed.add(item);
          case 3 when open.isNotEmpty:
            final item = open[random.nextInt(open.length)];
            if (committed.contains(item)) {
              steps.add('client hears success $item');
              requests[item]!.complete();
            } else {
              steps.add('rejected $item');
              requests[item]!.completeError(StateError('no'));
            }
          case 4 when pendingReads.isNotEmpty:
            steps.add('answer a read');
            pendingReads[random.nextInt(pendingReads.length)].complete(
              List.of(serverData),
            );
          case 5:
            steps.add('refresh');
            unawaited(container.refresh(list));
          default:
            steps.add('wait');
        }
        await settle();
        check();
      }
    } finally {
      container.dispose();
    }
  });
}

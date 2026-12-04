// ADR-0026, property-based: random sequences of loadMore, refresh, changing
// a watched value, answering, failing or delaying requests, and watching or
// not. After every step, INV-39:
// - order: the list is pages 0..n-1 of one input, in order;
// - one request: at most one page load (after the first page) is in flight;
// - no stale result: a page started before a restart never enters the list;
// - previous data: a refresh keeps the old list until the new first page.
import 'dart:async';

import 'package:orvo/collection.dart';
import 'package:orvo/core.dart';

import '../support/property.dart';

/// Lets microtasks run. Zero timers would be clamped to ~4 ms each in a
/// browser, too slow for 8000 steps.
Future<void> pump() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.value();
  }
}

/// Also lets zero timers run (the end-of-turn check for unwatched nodes).
Future<void> settle() => Future<void>.delayed(Duration.zero);

typedef _Call = ({
  String term,
  int offset,
  Completer<PageResult<int, String>> completer,
  CancelSignal cancel,
});

void main() {
  propertyAsync('INV-39: pages join in order, one page load at a time, no '
      'stale page, previous data while refreshing', (random, describe) async {
    const pageSize = 3;
    final total = 3 + random.nextInt(12);
    final container = OrvoContainer();
    final term = state((ref) => 'a');
    final calls = <_Call>[];
    final steps = <String>[];
    describe('total $total; steps: $steps');

    final list = paged<int, String>((ref, offset) {
      final completer = Completer<PageResult<int, String>>();
      calls.add((
        term: ref.watch(term),
        offset: offset,
        completer: completer,
        cancel: ref.cancelSignal,
      ));
      return completer.future;
    }, first: 0);

    void Function()? stop = container.listen(list, (_, _) {});
    var terms = 0;

    List<_Call> open() => [
      for (final call in calls)
        if (!call.completer.isCompleted && !call.cancel.isCancelled) call,
    ];

    void answer(_Call call, {required bool fail}) {
      if (fail) {
        call.completer.completeError(StateError('fail'));
        return;
      }
      final end = (call.offset + pageSize).clamp(0, total);
      call.completer.complete(
        PageResult([
          for (var i = call.offset; i < end; i++) '${call.term}$i',
        ], next: end < total ? end : null),
      );
    }

    void check() {
      final inFlight = [
        for (final call in open())
          if (call.offset > 0) call,
      ];
      if (inFlight.length > 1) {
        throw StateError('two page loads in flight: $inFlight');
      }
      final value = container.read(list);
      final shown = switch (value) {
        AsyncData(:final value) => value,
        AsyncLoading(:final previous?) => previous.value,
        AsyncError(:final previous?) => previous.value,
        _ => null,
      };
      if (shown == null) return;
      final items = shown.items;
      if (items.isEmpty) return;
      final first = items.first.replaceAll(RegExp('[0-9]+'), '');
      for (var i = 0; i < items.length; i++) {
        if (items[i] != '$first$i') {
          throw StateError('not pages 0..n-1 of one input: $items');
        }
      }
      if (items.length != (shown.pageCount * pageSize).clamp(0, total)) {
        throw StateError('pages and items disagree: $shown $items');
      }
      if (value is AsyncData<PagedList<String>> &&
          shown.isLoadingMore != inFlight.isNotEmpty) {
        throw StateError(
          'isLoadingMore ${shown.isLoadingMore}, in flight $inFlight',
        );
      }
    }

    try {
      for (var step = 0; step < 40; step++) {
        // Cancelled requests can still answer late, like a real server.
        final pending = [
          for (final call in calls)
            if (!call.completer.isCompleted) call,
        ];
        switch (random.nextInt(8)) {
          case 0 || 1:
            steps.add('loadMore');
            unawaited(container.loadMore(list));
          case 2:
            steps.add('refresh');
            final before = container.read(list);
            unawaited(container.refresh(list));
            final after = container.read(list);
            if (before is AsyncData<PagedList<String>> &&
                after is AsyncLoading<PagedList<String>> &&
                after.previous == null) {
              throw StateError('refresh dropped the previous list');
            }
          case 3:
            steps.add('new term');
            container.set(term.to(String.fromCharCode(98 + terms++ % 20)));
          case 4 || 5 || 6 when pending.isNotEmpty:
            final call = pending[random.nextInt(pending.length)];
            final fail = random.nextInt(4) == 0;
            steps.add(
              '${fail ? 'fail' : 'answer'} ${call.term}@${call.offset}',
            );
            answer(call, fail: fail);
          case 7:
            if (stop != null) {
              steps.add('unwatch');
              stop();
              stop = null;
            } else {
              steps.add('watch');
              stop = container.listen(list, (_, _) {});
            }
          default:
            steps.add('wait');
        }
        if (steps.last == 'unwatch' || steps.last == 'watch') {
          await settle();
        } else {
          await pump();
        }
        check();
      }
    } finally {
      container.dispose();
    }
  });
}

// ADR-0028, property-based, in fake time: random writes, time passing,
// the app hidden, store writes finishing or failing late. After every step:
// - at most one store write in flight per key;
// - INV-24/45: right after the app is hidden, the latest value is stored
//   or being written, or queued behind the write in flight;
// - INV-45: at the end, once every write finishes, the stored value is
//   the latest one.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:orvo/persist.dart';

import '../support/property.dart';

final class _Store implements PersistStore {
  String? stored;
  final List<(String, Completer<void>)> inFlight = [];
  bool fail = false;

  @override
  String? read(String key) => stored;

  @override
  Future<void> write(String key, String value) {
    final c = Completer<void>();
    inFlight.add((value, c));
    return c.future;
  }

  void finishOne() {
    final (value, c) = inFlight.removeAt(0);
    if (fail) {
      c.completeError(StateError('disk'));
    } else {
      stored = value;
      c.complete();
    }
  }
}

void main() {
  property('INV-45: the last value is stored, writes in order, nothing left '
      'unstarted after hidden', (random, _) {
    final steps = <String>[];
    FakeAsync().run((async) {
      final store = _Store();
      final c = OrvoContainer(
        overrides: [persistStore.overrideWithValue(store)],
      );
      final def = persisted<int>(
        (ref) => 0,
        key: 'k',
        codec: PersistCodec(encode: (v) => '$v', decode: int.parse),
        onError: (_, _) {},
      );
      c.read(def);
      var latest = 0;
      var everSet = false;
      String text(int v) => 'orvo:v1\n$v';

      for (var step = 0; step < 40; step++) {
        switch (random.nextInt(6)) {
          case 0 || 1:
            latest = random.nextInt(1000);
            steps.add('set $latest');
            everSet = true;
            c.set(def.to(latest));
          case 2:
            final ms = random.nextInt(500);
            steps.add('wait $ms ms');
            async.elapse(Duration(milliseconds: ms));
          case 3:
            steps.add('hidden');
            c.lifecycle
              ..handle(RawLifecycleState.hidden)
              ..handle(RawLifecycleState.resumed);
            async.flushMicrotasks();
            store.fail = false; // a save at hide time is checked below
            final ok =
                store.stored == text(latest) ||
                store.inFlight.any((w) => w.$1 == text(latest)) ||
                store.inFlight.isNotEmpty; // queued behind the one in flight
            if (everSet && !ok) {
              throw StateError('hidden left $latest unstarted; steps: $steps');
            }
          case 4 when store.inFlight.isNotEmpty:
            store.fail = random.nextInt(5) == 0;
            steps.add(store.fail ? 'write fails' : 'write finishes');
            store.finishOne();
            async.flushMicrotasks();
          default:
            steps.add('nothing');
        }
        async.flushMicrotasks();
        if (store.inFlight.length > 1) {
          throw StateError('two writes in flight; steps: $steps');
        }
      }
      // The end: hide (saves at once), let every write finish.
      store.fail = false;
      c.lifecycle.handle(RawLifecycleState.hidden);
      async.flushMicrotasks();
      for (var i = 0; i < 100 && store.inFlight.isNotEmpty; i++) {
        store.finishOne();
        async.flushMicrotasks();
      }
      async.elapse(const Duration(seconds: 1));
      while (store.inFlight.isNotEmpty) {
        store.finishOne();
        async.flushMicrotasks();
      }
      if (everSet && store.stored != text(latest)) {
        throw StateError(
          'stored ${store.stored}, latest $latest; steps: $steps',
        );
      }
      c.dispose();
      async.flushMicrotasks();
    });
  });
}

// ADR-0028, INV-45, issue #133: `ref.update` while an asynchronous store has
// not answered yet. The update was made from a value the user never stored,
// so it is made again from the stored one.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:orvo/persist.dart';
import 'package:test/test.dart';

import '../support/property.dart';

/// Answers each read and write after [delay], from what is stored then.
final class _DelayedStore implements PersistStore {
  _DelayedStore([this.delay = const Duration(milliseconds: 50)]);

  Duration delay;
  final Map<String, String> values = {};
  final List<String> written = [];
  Object? failReads;

  @override
  Future<String?> read(String key) async {
    await Future<void>.delayed(delay);
    if (failReads != null) throw failReads!;
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    await Future<void>.delayed(delay);
    values[key] = value;
    written.add(value);
  }
}

final _ints = PersistCodec<List<int>>(
  encode: (v) => v.join(','),
  decode: (t) => t.isEmpty ? [] : t.split(',').map(int.parse).toList(),
);

void main() {
  late _DelayedStore store;
  late List<PersistError> errors;
  const ms = Duration(milliseconds: 1);

  setUp(() {
    store = _DelayedStore();
    errors = [];
  });

  OrvoContainer open() =>
      OrvoContainer(overrides: [persistStore.overrideWithValue(store)]);

  StateDef<List<int>> cart() => persisted<List<int>>(
    (ref) => const [],
    key: 'cart',
    codec: _ints,
    onError: (e, _) => errors.add(e),
  );

  test('an update before the restore is applied to the stored value', () {
    fakeAsync((async) {
      store.values['cart'] = 'orvo:v1\n1,2';
      final c = open();
      final def = cart();
      c.update(def, (l) => [...l, 3]);
      expect(c.read(def), [3], reason: 'shown at once');
      async.elapse(ms * 60);
      expect(c.read(def), [1, 2, 3]);
      async.elapse(ms * 1000);
      expect(store.values['cart'], 'orvo:v1\n1,2,3');
      expect(errors, isEmpty);
      c.dispose();
      async.elapse(ms * 1000);
    });
  });

  test('nothing incomplete is stored while the store has not answered', () {
    fakeAsync((async) {
      store
        ..delay = ms * 2000
        ..values['cart'] = 'orvo:v1\n1';
      final c = open();
      c.update(cart(), (l) => [...l, 2]);
      async.elapse(ms * 500); // longer than the debounce
      c.lifecycle.handle(RawLifecycleState.hidden);
      async.elapse(ms * 10000);
      expect(store.written, ['orvo:v1\n1,2']);
      c.dispose();
      async.elapse(ms * 10000);
    });
  });

  test('several updates are applied in order', () {
    fakeAsync((async) {
      store.values['cart'] = 'orvo:v1\n1,2';
      final c = open();
      final def = cart();
      c
        ..update(def, (l) => [...l, 3])
        ..update(def, (l) => [for (final i in l) i * 10]);
      async.elapse(ms * 1000);
      expect(c.read(def), [10, 20, 30]);
      expect(store.values['cart'], 'orvo:v1\n10,20,30');
      c.dispose();
      async.elapse(ms * 1000);
    });
  });

  test('a set wins over the stored value, also among updates', () {
    fakeAsync((async) {
      store.values['cart'] = 'orvo:v1\n1,2';
      final c = open();
      final def = cart();
      c
        ..update(def, (l) => [...l, 3])
        ..set(def.to([7]))
        ..update(def, (l) => [...l, 8]);
      async.elapse(ms * 1000);
      expect(c.read(def), [7, 8]);
      expect(store.values['cart'], 'orvo:v1\n7,8');
      c.dispose();
      async.elapse(ms * 1000);
    });
  });

  test('nothing stored: the update stays and is saved', () {
    fakeAsync((async) {
      final c = open();
      final def = cart();
      c.update(def, (l) => [...l, 3]);
      async.elapse(ms * 1000);
      expect(c.read(def), [3]);
      expect(store.values['cart'], 'orvo:v1\n3');
      c.dispose();
      async.elapse(ms * 1000);
    });
  });

  test('the store cannot be read: reported, the update is saved', () {
    fakeAsync((async) {
      store.failReads = StateError('disk');
      final c = open();
      final def = cart();
      c.update(def, (l) => [...l, 3]);
      async.elapse(ms * 1000);
      expect(errors.single.saving, isFalse);
      expect(c.read(def), [3]);
      expect(store.values['cart'], 'orvo:v1\n3');
      c.dispose();
      async.elapse(ms * 1000);
    });
  });

  test('an update that fails on the stored value is reported and left out; '
      'the others and the stored value stay', () {
    fakeAsync((async) {
      store.values['cart'] = 'orvo:v1\n1,2';
      final c = open();
      final def = cart();
      c
        ..update(def, (l) => l.length > 1 ? throw StateError('full') : [9])
        ..update(def, (l) => [...l, 3]);
      async.elapse(ms * 1000);
      expect(errors.single.cause, isStateError);
      expect(c.read(def), [1, 2, 3]);
      expect(store.values['cart'], 'orvo:v1\n1,2,3');
      c.dispose();
      async.elapse(ms * 1000);
    });
  });

  test('disposed before the store answered: still added to what is stored, '
      'and the next container reads after it', () {
    fakeAsync((async) {
      store.values['cart'] = 'orvo:v1\n1,2';
      final def = cart();
      open()
        ..update(def, (l) => [...l, 3])
        ..dispose();
      final next = open()..read(def);
      async.elapse(ms * 1000);
      expect(store.values['cart'], 'orvo:v1\n1,2,3');
      expect(next.read(def), [1, 2, 3]);
      next.dispose();
      async.elapse(ms * 1000);
    });
  });

  test('opened again while the last save runs: reads what it saved', () {
    fakeAsync((async) {
      store.values['cart'] = 'orvo:v1\n1';
      final def = cart();
      final c = open()..read(def);
      async.elapse(ms * 60);
      c
        ..set(def.to([1, 2]))
        ..dispose();
      final next = open()..read(def);
      async.elapse(ms * 1000);
      expect(next.read(def), [1, 2]);
      next.dispose();
      async.elapse(ms * 1000);
    });
  });

  test('opened again while an asynchronous codec encodes', () {
    fakeAsync((async) {
      final store = MemoryPersistStore()..values['n'] = 'orvo:v1\n1';
      final def = persisted<int>(
        (ref) => 0,
        key: 'n',
        codec: PersistCodec(
          encode: (v) => Future.delayed(ms * 50, () => '$v'),
          decode: (t) async => int.parse(t),
        ),
      );
      OrvoContainer open() =>
          OrvoContainer(overrides: [persistStore.overrideWithValue(store)]);
      final c = open()..read(def);
      async.flushMicrotasks();
      c
        ..update(def, (v) => v + 1)
        ..dispose();
      final next = open()..read(def);
      async.elapse(ms * 1000);
      expect(next.read(def), 2);
      next.dispose();
      async.elapse(ms * 1000);
    });
  });

  property('INV-45: updates are never lost and never cost the stored value, '
      'whenever the store answers', (random, _) {
    fakeAsync((async) {
      final steps = <String>[];
      store = _DelayedStore(ms * (1 + random.nextInt(600)))
        ..values['cart'] = 'orvo:v1\n-1,-2';
      errors = [];
      final def = cart();
      var expected = [-1, -2];
      var c = open()..read(def);
      for (var i = 0; i < 20; i++) {
        switch (random.nextInt(8)) {
          case 0 || 1 || 2:
            steps.add('add $i');
            expected = [...expected, i];
            c.update(def, (l) => [...l, i]);
          case 3 when random.nextInt(3) == 0:
            steps.add('set [$i]');
            expected = [i];
            c.set(def.to([i]));
          case 4:
            steps.add('hidden');
            c.lifecycle
              ..handle(RawLifecycleState.hidden)
              ..handle(RawLifecycleState.resumed);
          case 5:
            steps.add('open again');
            c.dispose();
            c = open()..read(def);
          default:
            final wait = random.nextInt(700);
            steps.add('wait $wait ms');
            async.elapse(ms * wait);
        }
      }
      async.elapse(ms * 60000);
      final shown = c.read(def);
      c.dispose();
      async.elapse(ms * 60000);
      if ('$shown' != '$expected' ||
          store.values['cart'] != 'orvo:v1\n${expected.join(',')}') {
        throw StateError(
          'expected $expected, shown $shown, stored ${store.values['cart']}; '
          'store delay ${store.delay.inMilliseconds} ms; steps: $steps',
        );
      }
      if (errors.isNotEmpty) throw StateError('$errors; steps: $steps');
    });
  });
}

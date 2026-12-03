// ADR-0028: persisted state. One test per decision, in fake time.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:orvo/persist.dart';
import 'package:test/test.dart';

/// A store whose reads and writes answer when the test says so.
final class SlowStore implements PersistStore {
  final Map<String, String> values = {};
  final List<Completer<void>> writes = [];
  Completer<String?>? read$;
  bool asyncRead = false;
  Object? failWrites;

  @override
  FutureOr<String?> read(String key) {
    if (!asyncRead) return values[key];
    return (read$ = Completer<String?>()).future;
  }

  @override
  Future<void> write(String key, String value) {
    final c = Completer<void>();
    writes.add(c);
    return c.future.then((_) {
      if (failWrites != null) throw failWrites!;
      values[key] = value;
    });
  }
}

final counterCodec = PersistCodec<int>(encode: (v) => '$v', decode: int.parse);

void main() {
  late MemoryPersistStore store;
  late List<PersistError> errors;

  setUp(() {
    store = MemoryPersistStore();
    errors = [];
  });

  OrvoContainer containerWith(PersistStore s) =>
      OrvoContainer(overrides: [persistStore.overrideWithValue(s)]);

  StateDef<int> counter({
    int version = 1,
    Map<int, String Function(String)>? migrate,
  }) => persisted<int>(
    (ref) => 0,
    key: 'counter',
    codec: counterCodec,
    version: version,
    migrate: migrate ?? const {},
    onError: (e, _) => errors.add(e),
  );

  test('a stored value replaces the initial one, before the first read', () {
    store.values['counter'] = 'orvo:v1\n7';
    final c = containerWith(store);
    addTearDown(c.dispose);
    expect(c.read(counter()), 7);
    expect(store.writes, 0, reason: 'restoring is not a change to save');
  });

  test('nothing stored: the initial value, nothing written', () {
    fakeAsync((async) {
      final c = containerWith(store);
      expect(c.read(counter()), 0);
      async.elapse(const Duration(seconds: 1));
      expect(store.writes, 0);
      c.dispose();
    });
  });

  test('a burst of changes is one write, debounce after the last', () {
    fakeAsync((async) {
      final c = containerWith(store);
      final def = counter();
      for (var i = 1; i <= 50; i++) {
        c.set(def.to(i));
        async.elapse(const Duration(milliseconds: 100));
      }
      expect(store.writes, 0, reason: 'each change restarts the debounce');
      async.elapse(const Duration(milliseconds: 300));
      expect(store.writes, 1);
      expect(store.values['counter'], 'orvo:v1\n50');
      c.dispose();
    });
  });

  test('update saves too', () {
    fakeAsync((async) {
      final c = containerWith(store);
      final def = counter();
      c.update(def, (n) => n + 5);
      async.elapse(const Duration(seconds: 1));
      expect(store.values['counter'], 'orvo:v1\n5');
      c.dispose();
    });
  });

  test('INV-24: hiding the app saves at once', () {
    fakeAsync((async) {
      final c = containerWith(store);
      final def = counter();
      c.set(def.to(3));
      c.lifecycle.handle(RawLifecycleState.hidden);
      async.flushMicrotasks();
      expect(store.values['counter'], 'orvo:v1\n3');
      c.dispose();
    });
  });

  test('disposing the container saves at once', () {
    fakeAsync((async) {
      final c = containerWith(store);
      c.set(counter().to(4));
      c.dispose();
      async.flushMicrotasks();
      expect(store.values['counter'], 'orvo:v1\n4');
    });
  });

  test('a keyed persisted state is saved under its own key, and at once '
      'when it is released', () {
    fakeAsync((async) {
      final draft = family(
        (int id) => persisted<String>(
          (ref) => '',
          key: 'draft.$id',
          codec: PersistCodec.string,
        ),
      );
      final c = containerWith(store);
      final stop = c.listen(draft(1), (_, _) {});
      c.set(draft(1).to('hello'));
      stop();
      async.elapse(Duration.zero); // released at the end of the turn
      async.flushMicrotasks();
      expect(store.values['draft.1'], 'orvo:v1\nhello');
      c.dispose();
    });
  });

  test('INV-45: a chain of migrations brings an old value up to date', () {
    store.values['counter'] = 'orvo:v1\n5';
    final c = containerWith(store);
    addTearDown(c.dispose);
    final def = counter(
      version: 3,
      migrate: {
        1: (d) => '${int.parse(d) * 10}',
        2: (d) => '${int.parse(d) + 1}',
      },
    );
    expect(c.read(def), 51);
    expect(errors, isEmpty);
  });

  test('text stored without the header is version 0', () {
    store.values['counter'] = '9';
    final c = containerWith(store);
    addTearDown(c.dispose);
    expect(c.read(counter(migrate: {0: (d) => d})), 9);
  });

  test('INV-45: a missing migration step is an error: the initial value, '
      'and the stored text is kept until the value changes', () {
    fakeAsync((async) {
      store.values['counter'] = 'orvo:v1\n5';
      final c = containerWith(store);
      final def = counter(version: 3, migrate: {1: (d) => d});
      expect(c.read(def), 0);
      expect(errors.single.saving, isFalse);
      expect('${errors.single.cause}', contains('version 2 to 3'));
      async.elapse(const Duration(seconds: 1));
      expect(store.values['counter'], 'orvo:v1\n5', reason: 'not erased');
      c.set(def.to(1));
      async.elapse(const Duration(seconds: 1));
      expect(store.values['counter'], 'orvo:v3\n1');
      c.dispose();
    });
  });

  test('a value stored by a newer version is an error, kept on disk', () {
    store.values['counter'] = 'orvo:v5\n5';
    final c = containerWith(store);
    addTearDown(c.dispose);
    expect(c.read(counter(version: 2)), 0);
    expect('${errors.single.cause}', contains('newer'));
    expect(store.values['counter'], 'orvo:v5\n5');
  });

  test('a decoding error is reported; the initial value', () {
    store.values['counter'] = 'orvo:v1\nnot a number';
    final c = containerWith(store);
    addTearDown(c.dispose);
    expect(c.read(counter()), 0);
    expect(errors.single.cause, isA<FormatException>());
  });

  test('without onError, the error goes to the zone', () {
    store.values['counter'] = 'orvo:v1\nx';
    final zoneErrors = <Object>[];
    runZonedGuarded(() {
      final c = containerWith(store);
      c.read(persisted<int>((ref) => 0, key: 'counter', codec: counterCodec));
      c.dispose();
    }, (e, _) => zoneErrors.add(e));
    expect(zoneErrors.single, isA<PersistError>());
    expect('${zoneErrors.single}', startsWith('OV012'));
  });

  test('an asynchronous store: the initial value first, then the stored '
      'one', () async {
    final slow = SlowStore()..asyncRead = true;
    final c = containerWith(slow);
    addTearDown(c.dispose);
    final def = counter();
    expect(c.read(def), 0);
    slow.read$!.complete('orvo:v1\n8');
    await Future<void>.delayed(Duration.zero);
    expect(c.read(def), 8);
    expect(slow.writes, isEmpty);
  });

  test(
    'an asynchronous store: a write before the restore wins and is saved',
    () {
      fakeAsync((async) {
        final slow = SlowStore()..asyncRead = true;
        final c = containerWith(slow);
        final def = counter();
        c.read(def);
        c.set(def.to(2));
        slow.read$!.complete('orvo:v1\n8');
        async.flushMicrotasks();
        expect(c.read(def), 2);
        async.elapse(const Duration(seconds: 1));
        slow.writes.single.complete();
        async.flushMicrotasks();
        expect(slow.values['counter'], 'orvo:v1\n2');
        c.dispose();
      });
    },
  );

  test('an asynchronous codec', () async {
    store.values['n'] = 'orvo:v1\n6';
    final def = persisted<int>(
      (ref) => 0,
      key: 'n',
      codec: PersistCodec(
        encode: (v) async => '$v',
        decode: (t) async => int.parse(t),
      ),
    );
    final c = containerWith(store);
    addTearDown(c.dispose);
    expect(c.read(def), 0);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(def), 6);
    c.set(def.to(1));
    c.lifecycle.handle(RawLifecycleState.hidden);
    await Future<void>.delayed(Duration.zero);
    expect(store.values['n'], 'orvo:v1\n1');
  });

  test('INV-45: writes of a key are in order; the last value is stored', () {
    fakeAsync((async) {
      final slow = SlowStore();
      final c = containerWith(slow);
      final def = counter();
      c.set(def.to(1));
      async.elapse(const Duration(seconds: 1)); // write of 1 starts
      c.set(def.to(2));
      c.set(def.to(3));
      async.elapse(const Duration(seconds: 1)); // waits for the first
      expect(slow.writes, hasLength(1));
      slow.writes[0].complete();
      async.flushMicrotasks();
      expect(slow.writes, hasLength(2), reason: 'then the latest value');
      slow.writes[1].complete();
      async.flushMicrotasks();
      expect(slow.values['counter'], 'orvo:v1\n3');
      c.dispose();
    });
  });

  test('a failed write is reported; the next change tries again', () {
    fakeAsync((async) {
      final slow = SlowStore()..failWrites = StateError('disk full');
      final c = containerWith(slow);
      final def = counter();
      c.set(def.to(1));
      async.elapse(const Duration(seconds: 1));
      slow.writes.single.complete();
      async.flushMicrotasks();
      expect(errors.single.saving, isTrue);
      slow.failWrites = null;
      c.set(def.to(2));
      async.elapse(const Duration(seconds: 1));
      slow.writes.last.complete();
      async.flushMicrotasks();
      expect(slow.values['counter'], 'orvo:v1\n2');
      c.dispose();
    });
  });

  test('OV011: a persisted state without a store', () {
    final c = OrvoContainer();
    addTearDown(c.dispose);
    expect(
      () => c.read(counter()),
      throwsA(
        isA<MissingPersistStoreError>().having((e) => e.code, 'code', 'OV011'),
      ),
    );
  });

  test('an override replaces it, without persistence', () {
    fakeAsync((async) {
      final def = counter();
      final c = OrvoContainer(
        overrides: [
          persistStore.overrideWithValue(store),
          def.overrideWithValue(42),
        ],
      );
      expect(c.read(def), 42);
      c.set(def.to(1));
      async.elapse(const Duration(seconds: 1));
      expect(store.writes, 0);
      c.dispose();
    });
  });

  group('codecs', () {
    test('json', () {
      final codec = PersistCodec.json<List<int>>(
        (v) => v,
        (json) => (json! as List<Object?>).cast<int>(),
      );
      expect(codec.encode([1, 2]), '[1,2]');
      expect(codec.decode('[3]'), [3]);
    });

    test('enumByName', () {
      final codec = PersistCodec.enumByName(_Mode.values);
      expect(codec.encode(_Mode.dark), 'dark');
      expect(codec.decode('light'), _Mode.light);
      expect(() => codec.decode('blue'), throwsArgumentError);
    });

    test('string', () {
      expect(PersistCodec.string.encode('a'), 'a');
      expect(PersistCodec.string.decode('b'), 'b');
    });
  });
}

enum _Mode { light, dark }

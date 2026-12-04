// ADR-0040: deleteWhenInitial and PreloadedPersistStore. Scenario tests,
// and a property test for INV-60: after any writes (back to the initial
// value too) and restarts, a persisted state starts with its last value,
// and over a preloaded store it has it on the first read.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:orvo/persist.dart';
import 'package:test/test.dart';

import '../support/property.dart';

/// An asynchronous store, like secure storage: reads answer a turn later.
final class AsyncStore implements DeletablePersistStore {
  final Map<String, String> values = {};
  int reads = 0;

  @override
  Future<String?> read(String key) async {
    reads++;
    await Future<void>.delayed(Duration.zero);
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// A store that cannot delete.
final class WriteOnlyStore implements PersistStore {
  final Map<String, String> values = {};

  @override
  String? read(String key) => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

final idCodec = PersistCodec<String?>(encode: (v) => v!, decode: (s) => s);

StateDef<String?> pendingId({bool delete = true}) => persisted<String?>(
  (ref) => null,
  key: 'check.id',
  codec: idCodec,
  debounce: Duration.zero,
  deleteWhenInitial: delete,
);

final locale = persisted<String>(
  (ref) => 'en',
  key: 'locale',
  codec: PersistCodec(encode: (v) => v, decode: (s) => s),
  debounce: Duration.zero,
);

/// How orvo stores [value] at version 1.
String s(String value) => 'orvo:v1\n$value';

OrvoContainer over(PersistStore store) =>
    OrvoContainer(overrides: [persistStore.overrideWithValue(store)]);

void main() {
  group('deleteWhenInitial', () {
    test('a nullable value goes back to absent, no sentinel codec', () async {
      final store = MemoryPersistStore();
      final id = pendingId();
      final c = over(store);
      c.set(id.to('abc'));
      await Future<void>.delayed(Duration.zero);
      expect(store.values, {'check.id': s('abc')});
      c.set(id.to(null));
      await Future<void>.delayed(Duration.zero);
      expect(store.values, isEmpty);
      c.dispose();
      final again = over(store);
      expect(again.read(id), isNull);
      again.dispose();
    });

    test('off by default: the initial value is written', () async {
      final store = MemoryPersistStore();
      final c = over(store);
      c
        ..set(locale.to('tr'))
        ..set(locale.to('en'));
      await Future<void>.delayed(Duration.zero);
      expect(store.values, {'locale': s('en')});
      c.dispose();
    });

    test('a store without delete: the value is encoded and written', () async {
      final store = WriteOnlyStore();
      final id = persisted<String?>(
        (ref) => null,
        key: 'id',
        codec: PersistCodec(encode: (v) => v ?? '', decode: (s) => s),
        debounce: Duration.zero,
        deleteWhenInitial: true,
      );
      final c = over(store);
      c
        ..set(id.to('x'))
        ..set(id.to(null));
      await Future<void>.delayed(Duration.zero);
      expect(store.values, {'id': s('')});
      c.dispose();
    });
  });

  group('PreloadedPersistStore', () {
    test('over an async store: the saved value on the first read', () async {
      final inner = AsyncStore()..values['locale'] = s('tr');
      // Without preloading, the first read is the initial value.
      final plain = over(inner);
      expect(plain.read(locale), 'en');
      plain.dispose();

      final store = await PreloadedPersistStore.load(inner, states: [locale]);
      final c = over(store);
      expect(c.read(locale), 'tr');
      c.dispose();
    });

    test('writes and deletes reach the store and the memory copy', () async {
      final inner = AsyncStore();
      final id = pendingId();
      final store = await PreloadedPersistStore.load(
        inner,
        states: [locale, id],
      );
      final c = over(store);
      c.set(locale.to('de'));
      c.set(id.to('7'));
      await Future<void>.delayed(Duration.zero);
      expect(inner.values, {'locale': s('de'), 'check.id': s('7')});
      expect(store.read('locale'), s('de'));
      c.set(id.to(null));
      await Future<void>.delayed(Duration.zero);
      expect(inner.values, {'locale': s('de')});
      expect(store.read('check.id'), isNull);
      c.dispose();
    });

    test('keys that were not loaded are read from the store', () async {
      final inner = AsyncStore()..values['other'] = 'x';
      final store = await PreloadedPersistStore.load(inner, keys: ['a']);
      expect(store.read('a'), isNull); // loaded, absent: answered at once
      expect(await store.read('other'), 'x');
    });

    test('from values read elsewhere (readAll)', () {
      final store = PreloadedPersistStore(AsyncStore(), {'locale': s('fr')});
      final c = over(store);
      expect(c.read(locale), 'fr');
      c.dispose();
    });

    test('only persisted states can be preloaded', () {
      final plain = state((ref) => 0);
      expect(
        () => PreloadedPersistStore.load(MemoryPersistStore(), states: [plain]),
        throwsArgumentError,
      );
    });

    test('delete over a store that cannot: reported as a save error', () {
      FakeAsync().run((async) {
        final errors = <PersistError>[];
        final id = persisted<String?>(
          (ref) => null,
          key: 'id',
          codec: idCodec,
          debounce: Duration.zero,
          deleteWhenInitial: true,
          onError: (e, _) => errors.add(e),
        );
        final store = PreloadedPersistStore(WriteOnlyStore(), {});
        final c = over(store);
        c
          ..set(id.to('x'))
          ..set(id.to(null));
        async.flushMicrotasks();
        expect(errors, hasLength(1));
        expect(errors.single.saving, isTrue);
        c.dispose();
      });
    });
  });

  property('INV-60: a persisted state starts with its last value, back to '
      'the initial value too; preloaded, on the first read', (
    random,
    describe,
  ) {
    FakeAsync().run((async) {
      final inner = AsyncStore();
      // Its codec cannot encode null: only deleting stores it.
      final id = pendingId();
      final codec = PersistCodec<String?>(
        encode: (v) => v ?? '',
        decode: (s) => s.isEmpty ? null : s,
      );
      final withSentinel = persisted<String?>(
        (ref) => null,
        key: 'check.id',
        codec: codec,
        debounce: Duration.zero,
        deleteWhenInitial: random.nextBool(),
      );
      final def = random.nextBool() ? id : withSentinel;
      String? last;
      final steps = <String>[];
      for (var life = 0; life < 4; life++) {
        late OrvoContainer c;
        final preloaded = random.nextBool();
        if (preloaded) {
          PreloadedPersistStore.load(
            inner,
            states: [def],
          ).then((s) => c = over(s));
          async.elapse(Duration.zero);
          steps.add('start preloaded');
          expect(c.read(def), last, reason: steps.join(', '));
        } else {
          c = over(inner);
          c.read(def);
          async.elapse(Duration.zero);
          steps.add('start');
          expect(c.read(def), last, reason: steps.join(', '));
        }
        for (var w = random.nextInt(4); w > 0; w--) {
          final value = random.nextInt(3) == 0 ? null : 'v${random.nextInt(5)}';
          steps.add('set $value');
          c.set(def.to(value));
          last = value;
          if (random.nextBool()) async.elapse(Duration.zero);
        }
        c.dispose();
        async.elapse(Duration.zero);
        describe(steps.join(', '));
      }
    });
  });
}

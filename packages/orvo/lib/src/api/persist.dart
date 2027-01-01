/// Persisted state (ADR-0028).
library;

import 'dart:async';
import 'dart:convert';

import 'package:meta/meta.dart';

import '../core/errors.dart';
import '../core/graph.dart' show Equality;
import 'container.dart';
import 'defs.dart';

/// Where persisted states are stored: shared_preferences, hive, secure
/// storage, a file. orvo depends on none of them; implement these two
/// methods over the one you use.
///
/// ```dart
/// final class PrefsPersistStore implements PersistStore {
///   PrefsPersistStore(this.prefs);
///   final SharedPreferencesWithCache prefs;
///
///   @override
///   String? read(String key) => prefs.getString(key);
///
///   @override
///   Future<void> write(String key, String value) => prefs.setString(key, value);
/// }
/// ```
///
/// A store that answers [read] synchronously (like the one above) restores
/// values before the first frame; an asynchronous one restores them a
/// moment later.
abstract interface class PersistStore {
  /// The text stored under [key], or null.
  FutureOr<String?> read(String key);

  /// Stores [value] under [key].
  Future<void> write(String key, String value);
}

/// A [PersistStore] in memory, for tests.
final class MemoryPersistStore implements DeletablePersistStore {
  /// A store holding [values] (copied).
  MemoryPersistStore([Map<String, String>? values]) : values = {...?values};

  /// What is stored, by key.
  final Map<String, String> values;

  /// How many writes were made, for tests of debouncing.
  int writes = 0;

  @override
  String? read(String key) => values[key];

  @override
  Future<void> write(String key, String value) async {
    writes++;
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    writes++;
    values.remove(key);
  }
}

/// A [PersistStore] that can also remove a key (ADR-0040). A `persisted`
/// state with `deleteWhenInitial` removes its key through it.
abstract interface class DeletablePersistStore implements PersistStore {
  /// Removes [key]; reading it then gives null.
  Future<void> delete(String key);
}

/// A [PersistStore] whose values were read before the app started
/// (ADR-0040): it answers [read] at once from memory, so persisted states
/// have their saved values from the first frame, even over an
/// asynchronous store (secure storage, a file, IndexedDB). Writes and
/// deletes go to the memory copy and to the store.
///
/// ```dart
/// Future<void> main() async {
///   WidgetsFlutterBinding.ensureInitialized();
///   final store = await PreloadedPersistStore.load(
///     SecureStorageStore(),
///     states: [locale, themeMode, appLocked],
///   );
///   runApp(
///     OrvoScope(
///       overrides: [persistStore.overrideWithValue(store)],
///       child: const App(),
///     ),
///   );
/// }
/// ```
///
/// Keys that were not loaded are read from the store as usual (later, if it
/// is asynchronous).
final class PreloadedPersistStore implements DeletablePersistStore {
  /// A store over [store] that already holds [values] (for example from a
  /// `readAll`). Keys missing from [values] count as loaded and absent when
  /// they are in [loaded], and are read from [store] otherwise.
  PreloadedPersistStore(
    this.store,
    Map<String, String> values, {
    Iterable<String>? loaded,
  }) : _values = {...values},
       _loaded = {...values.keys, ...?loaded};

  /// Reads the keys of [states] (persisted states) and [keys] from [store],
  /// all at once, and returns a store that answers them from memory.
  static Future<PreloadedPersistStore> load(
    PersistStore store, {
    Iterable<StateDef<Object?>> states = const [],
    Iterable<String> keys = const [],
  }) async {
    final all = {for (final def in states) _keyOf(def), ...keys}.toList();
    final texts = await Future.wait([
      for (final key in all) Future<String?>.sync(() => store.read(key)),
    ]);
    return PreloadedPersistStore(store, {
      for (final (i, key) in all.indexed) key: ?texts[i],
    }, loaded: all);
  }

  static String _keyOf(StateDef<Object?> def) {
    final persist = def.persist;
    if (persist == null || !identical(persist.store, persistStore)) {
      throw ArgumentError.value(
        def,
        'states',
        'is not a persisted state (made with persisted())',
      );
    }
    return persist.key;
  }

  /// The store underneath.
  final PersistStore store;
  final Map<String, String> _values;
  final Set<String> _loaded;

  @override
  FutureOr<String?> read(String key) =>
      _loaded.contains(key) ? _values[key] : store.read(key);

  @override
  Future<void> write(String key, String value) {
    _loaded.add(key);
    _values[key] = value;
    return store.write(key, value);
  }

  @override
  Future<void> delete(String key) {
    _loaded.add(key);
    _values.remove(key);
    final inner = store;
    if (inner is DeletablePersistStore) return inner.delete(key);
    return Future.error(
      UnsupportedError(
        '${inner.runtimeType} cannot delete keys: implement '
        'DeletablePersistStore',
      ),
    );
  }
}

/// The store persisted states use. Override it when you create the
/// container:
///
/// ```dart
/// OrvoScope(
///   overrides: [persistStore.overrideWithValue(PrefsPersistStore(prefs))],
///   child: const MyApp(),
/// )
/// ```
///
/// Not overridden, the first persisted state read throws a
/// [MissingPersistStoreError] (OV011): storing in memory silently would lose
/// data in production.
final StateDef<PersistStore?> persistStore = state<PersistStore?>(
  (ref) => null,
  name: 'persistStore',
);

/// Turns a value into text and back, for [persisted]. Either side may be
/// asynchronous, for example to decode a large value in an isolate.
abstract interface class PersistCodec<T> {
  /// A codec from two functions.
  const factory PersistCodec({
    required FutureOr<String> Function(T value) encode,
    required FutureOr<T> Function(String text) decode,
  }) = _FunctionCodec<T>;

  /// JSON through [toJson] and [fromJson] (`dart:convert`).
  ///
  /// ```dart
  /// PersistCodec.json(
  ///   (List<Item> items) => [for (final i in items) i.toJson()],
  ///   (json) => [for (final j in json as List) Item.fromJson(j)],
  /// )
  /// ```
  static PersistCodec<T> json<T>(
    Object? Function(T value) toJson,
    T Function(Object? json) fromJson,
  ) => PersistCodec<T>(
    encode: (value) => jsonEncode(toJson(value)),
    decode: (text) => fromJson(jsonDecode(text)),
  );

  /// A string as it is.
  static const PersistCodec<String> string = _FunctionCodec<String>(
    encode: _identity,
    decode: _identity,
  );

  /// An enum by its name. An unknown name is a decoding error.
  static PersistCodec<T> enumByName<T extends Enum>(List<T> values) =>
      PersistCodec<T>(encode: (value) => value.name, decode: values.byName);

  /// Encodes [value] as text.
  FutureOr<String> encode(T value);

  /// Decodes [text]; throws if it is not a valid value.
  FutureOr<T> decode(String text);
}

String _identity(String text) => text;

final class _FunctionCodec<T> implements PersistCodec<T> {
  const _FunctionCodec({required this._encode, required this._decode});

  final FutureOr<String> Function(T value) _encode;
  final FutureOr<T> Function(String text) _decode;

  @override
  FutureOr<String> encode(T value) => _encode(value);

  @override
  FutureOr<T> decode(String text) => _decode(text);
}

const String _header = 'orvo:v';

final class _Persist<T> implements Persist {
  _Persist(
    this.key,
    this.codec,
    this.version,
    this.migrate,
    this.debounce,
    this.onError, {
    required this.store,
    required this.storeRequired,
    this.deleteWhenInitial = false,
    this.merge,
  });

  @override
  final Object? Function(Object? stored, Object? written)? merge;
  @override
  final String key;
  @override
  final NodeDef<Object?> store;
  @override
  final bool storeRequired;
  final PersistCodec<T> codec;
  final int version;
  final Map<int, String Function(String data)> migrate;
  @override
  final Duration debounce;
  @override
  final bool deleteWhenInitial;
  final void Function(PersistError error, StackTrace stackTrace)? onError;

  @override
  FutureOr<Object?> decode(String stored) {
    var data = stored;
    var from = 0;
    if (stored.startsWith(_header)) {
      final newline = stored.indexOf('\n');
      final parsed = newline < 0
          ? null
          : int.tryParse(stored.substring(_header.length, newline));
      if (parsed == null) {
        throw FormatException('Bad version header', stored);
      }
      from = parsed;
      data = stored.substring(newline + 1);
    }
    if (from > version) {
      throw StateError(
        'Stored version $from is newer than this app\'s version $version',
      );
    }
    for (var v = from; v < version; v++) {
      final step = migrate[v];
      if (step == null) {
        throw StateError('No migration from version $v to ${v + 1}');
      }
      data = step(data);
    }
    return codec.decode(data);
  }

  @override
  FutureOr<String> encode(Object? value) {
    final encoded = codec.encode(value as T);
    return encoded is Future<String>
        ? encoded.then((text) => '$_header$version\n$text')
        : '$_header$version\n$encoded';
  }

  @override
  void report(Object error, StackTrace stackTrace) {
    final persistError = error is PersistError
        ? error
        : PersistError(key, error, saving: false);
    final handler = onError;
    if (handler != null) {
      handler(persistError, stackTrace);
    } else {
      Zone.current.handleUncaughtError(persistError, stackTrace);
    }
  }
}

/// Defines a state that is saved and restored (ADR-0028).
///
/// ```dart
/// final bookmarks = persisted<List<Item>>(
///   (ref) => const [],
///   key: 'bookmarks',
///   codec: PersistCodec.json(
///     (items) => [for (final i in items) i.toJson()],
///     (json) => [for (final j in json! as List) Item.fromJson(j)],
///   ),
///   version: 2,
///   migrate: {1: addTagsField},
/// );
/// ```
///
/// - When its node is created, the stored value is read from
///   [persistStore] and replaces [initial]. A store and codec that answer
///   synchronously restore it before anything reads the state; otherwise
///   the state starts at [initial] and is replaced when the value arrives,
///   unless it was written in the meantime.
/// - Every change is saved [debounce] later; a burst of changes is one
///   write. Writes of one key happen in order, so the last value is the
///   one stored. Pending writes start at once when the app is hidden
///   (INV-24), when a keyed node is released, and when the container is
///   disposed.
/// - [version] is stored with the value. A value stored by an older version
///   goes through [migrate]: `migrate[n]` turns version n's text into
///   version n + 1's. Text stored without orvo's header (written by hand
///   before) is version 0.
/// - If the stored value cannot be read, decoded or migrated, the state
///   keeps [initial] and a [PersistError] (OV012) goes to [onError], or to
///   the zone's error handler. The stored text is not overwritten until the
///   value changes, so a bug in a new version does not erase saved data.
/// - With [deleteWhenInitial], writing a value equal to the initial value
///   removes the key from a [DeletablePersistStore] instead of storing it,
///   so the next start gets the initial value again. Use it for a value
///   that can go back to "not set", such as a nullable id:
///   `persisted<String?>((ref) => null, ..., deleteWhenInitial: true)`;
///   the codec is then never asked to encode the initial value.
/// - An asynchronous store restores a moment after the first read; wrap it
///   in a [PreloadedPersistStore] before `runApp` to have the saved values
///   from the first frame.
///   Until then a `ref.set` wins over the saved value, and a `ref.update`
///   is applied to it when it arrives.
/// - The result is an ordinary state: `ref.set`, `ref.update`, `family`
///   and overrides work as for any state. An override replaces it, without
///   persistence.
StateDef<T> persisted<T>(
  T Function(Ref ref) initial, {
  required String key,
  required PersistCodec<T> codec,
  int version = 1,
  Map<int, String Function(String data)> migrate = const {},
  Duration debounce = const Duration(milliseconds: 300),
  void Function(PersistError error, StackTrace stackTrace)? onError,
  String? name,
  Equality<T>? equals,
  bool deleteWhenInitial = false,
}) {
  if (version < 0) throw ArgumentError.value(version, 'version');
  return persistedDef<T>(
    initial,
    _Persist<T>(
      key,
      codec,
      version,
      migrate,
      debounce,
      onError,
      store: persistStore,
      storeRequired: true,
      deleteWhenInitial: deleteWhenInitial,
    ),
    name: name ?? key,
    equals: equals,
  );
}

/// A [persisted] list, saved at once, to which an asynchronous store's items
/// are added in front of the ones appended before it answered, instead of
/// being dropped (the offline queue, ADR-0030).
@internal
StateDef<List<T>> persistedLog<T>({
  required String key,
  required PersistCodec<List<T>> codec,
  required String name,
}) => persistedDef<List<T>>(
  (ref) => const [],
  _Persist<List<T>>(
    key,
    codec,
    1,
    const {},
    Duration.zero,
    null,
    store: persistStore,
    storeRequired: true,
    merge: (stored, written) => [...stored! as List<T>, ...written! as List<T>],
  ),
  name: name,
);

/// Where restorable states are kept: the restoration bucket of the
/// `OrvoScope` with a `restorationId` (ADR-0029). The scope sets it; it
/// stays null on platforms without state restoration (web, desktop), in
/// tests without a restoration scope, and without a `restorationId`, and
/// then restorable states keep their initial values.
final StateDef<PersistStore?> restorationStore = state<PersistStore?>(
  (ref) => null,
  name: 'restorationStore',
);

/// Defines a state that survives the OS killing the app in the background
/// (ADR-0029): Android and iOS restart the app and bring it back where the
/// user left it.
///
/// ```dart
/// final selectedTab = restorable<int>(
///   (ref) => 0,
///   id: 'selectedTab',
///   codec: PersistCodec(encode: (v) => '$v', decode: int.parse),
/// );
///
/// runApp(const OrvoScope(restorationId: 'app', child: MyApp()));
/// ```
///
/// - It is restored from the restoration data of the `OrvoScope` that has a
///   `restorationId`, before the first frame. Every change is written to
///   that data at once; Flutter hands it to the OS at the end of the frame.
/// - Only Android and iOS restore apps. Elsewhere, and when the user closes
///   the app themselves, it starts from [initial], without an error.
/// - Keep what you store small: an id, a page, a filter, not the data
///   itself (Android advises less than 50 KB in all; debug builds warn above
///   that per key). Data that must outlive a restart belongs in [persisted].
/// - [version], [migrate] and [onError] work as in [persisted].
StateDef<T> restorable<T>(
  T Function(Ref ref) initial, {
  required String id,
  required PersistCodec<T> codec,
  int version = 1,
  Map<int, String Function(String data)> migrate = const {},
  void Function(PersistError error, StackTrace stackTrace)? onError,
  String? name,
  Equality<T>? equals,
}) {
  if (version < 0) throw ArgumentError.value(version, 'version');
  return persistedDef<T>(
    initial,
    _Persist<T>(
      id,
      codec,
      version,
      migrate,
      Duration.zero,
      onError,
      store: restorationStore,
      storeRequired: false,
    ),
    name: name ?? id,
    equals: equals,
  );
}

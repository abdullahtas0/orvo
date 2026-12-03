/// Persisted state (ADR-0028).
library;

import 'dart:async';
import 'dart:convert';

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
final class MemoryPersistStore implements PersistStore {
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
    this.onError,
  );

  @override
  final String key;
  final PersistCodec<T> codec;
  final int version;
  final Map<int, String Function(String data)> migrate;
  @override
  final Duration debounce;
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
}) {
  if (version < 0) throw ArgumentError.value(version, 'version');
  return persistedDef<T>(
    initial,
    _Persist<T>(key, codec, version, migrate, debounce, onError),
    name: name ?? key,
    equals: equals,
  );
}

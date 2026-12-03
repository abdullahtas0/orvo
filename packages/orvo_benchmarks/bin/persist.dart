// Persistence (ADR-0028): orvo's `persisted` next to hydrated_bloc 11.0.1,
// both writing to an in-memory store that counts writes, so the numbers are
// the libraries' own work. AOT:
//
//   dart compile exe bin/persist.dart -o /tmp/persist && /tmp/persist
//
// - A burst of 1000 changes to a list of 100 items, made in one go: the
//   time spent on the main thread making them, and the store writes until
//   everything settles. hydrated_bloc serializes and writes on every change
//   (hydrated_bloc@11.0.1:lib/src/hydrated_bloc.dart:216-227); orvo
//   debounces.
// - Restoring a list of ~1 MB of JSON when the app starts (orvo only:
//   hydrated_bloc's storage keeps decoded maps in hive, so there is no text
//   to decode at that point; the cost moves to opening the box).
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:convert';

import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:orvo/core.dart';
import 'package:orvo/persist.dart';

const int rounds = 7;
const int changes = 1000;

List<Map<String, Object?>> items(int n, int seed) => [
  for (var i = 0; i < n; i++)
    {'id': i, 'title': 'Item $i', 'score': seed + i, 'done': i.isEven},
];

final class _CountingStorage implements Storage {
  int writes = 0;
  final Map<String, dynamic> values = {};
  @override
  dynamic read(String key) => values[key];
  @override
  Future<void> write(String key, dynamic value) async {
    writes++;
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async => values.remove(key);
  @override
  Future<void> clear() async => values.clear();
  @override
  Future<void> close() async {}
}

final class _ListCubit extends HydratedCubit<List<Map<String, Object?>>> {
  _ListCubit() : super(const []);
  void set(List<Map<String, Object?>> value) => emit(value);
  @override
  List<Map<String, Object?>> fromJson(Map<String, dynamic> json) =>
      (json['items']! as List<Object?>).cast<Map<String, Object?>>();
  @override
  Map<String, dynamic> toJson(List<Map<String, Object?>> state) => {
    'items': state,
  };
}

Future<({int micros, int writes})> orvoBurst() async {
  final store = MemoryPersistStore();
  final c = OrvoContainer(overrides: [persistStore.overrideWithValue(store)]);
  final list = persisted<List<Map<String, Object?>>>(
    (ref) => const [],
    key: 'list',
    codec: PersistCodec.json(
      (v) => v,
      (j) => (j! as List<Object?>).cast<Map<String, Object?>>(),
    ),
    debounce: const Duration(milliseconds: 50),
  );
  c.read(list);
  final values = [for (var i = 0; i < changes; i++) items(100, i)];
  final sw = Stopwatch()..start();
  for (final v in values) {
    c.set(list.to(v));
  }
  sw.stop();
  await Future<void>.delayed(const Duration(milliseconds: 120));
  c.dispose();
  return (micros: sw.elapsedMicroseconds, writes: store.writes);
}

Future<({int micros, int writes})> hydratedBurst() async {
  final storage = _CountingStorage();
  HydratedBloc.storage = storage;
  final cubit = _ListCubit();
  final values = [for (var i = 0; i < changes; i++) items(100, i)];
  final writesBefore = storage.writes;
  final sw = Stopwatch()..start();
  for (final v in values) {
    cubit.set(v);
  }
  sw.stop();
  await Future<void>.delayed(const Duration(milliseconds: 120));
  await cubit.close();
  return (
    micros: sw.elapsedMicroseconds,
    writes: storage.writes - writesBefore,
  );
}

Future<double> orvoRestore1MB() async {
  final data = items(17500, 0); // ~1 MB of JSON
  final text = 'orvo:v1\n${jsonEncode(data)}';
  final list = persisted<List<Map<String, Object?>>>(
    (ref) => const [],
    key: 'list',
    codec: PersistCodec.json(
      (v) => v,
      (j) => (j! as List<Object?>).cast<Map<String, Object?>>(),
    ),
  );
  final sw = Stopwatch()..start();
  final c = OrvoContainer(
    overrides: [
      persistStore.overrideWithValue(MemoryPersistStore({'list': text})),
    ],
  );
  final restored = c.read(list);
  sw.stop();
  if (restored.length != data.length) throw StateError('not restored');
  c.dispose();
  return sw.elapsedMicroseconds / 1000;
}

T median<T extends num>(List<T> xs) => (xs..sort())[xs.length ~/ 2];

Future<void> main() async {
  await orvoBurst();
  await hydratedBurst();
  await orvoRestore1MB();
  final o = [for (var r = 0; r < rounds; r++) await orvoBurst()];
  final h = [for (var r = 0; r < rounds; r++) await hydratedBurst()];
  final restore = [for (var r = 0; r < rounds; r++) await orvoRestore1MB()];
  final bytes = utf8.encode(jsonEncode(items(17500, 0))).length;
  print('| Workload | orvo | hydrated_bloc 11.0.1 |');
  print('|---|---|---|');
  print(
    '| $changes changes to a 100-item list: main-thread time | '
    '${(median([for (final x in o) x.micros]) / 1000).toStringAsFixed(2)} ms | '
    '${(median([for (final x in h) x.micros]) / 1000).toStringAsFixed(2)} ms |',
  );
  print(
    '| Store writes for those changes | '
    '${median([for (final x in o) x.writes])} | '
    '${median([for (final x in h) x.writes])} |',
  );
  print(
    '| Restore ${(bytes / 1e6).toStringAsFixed(2)} MB of JSON at start | '
    '${median(restore).toStringAsFixed(1)} ms | n/a |',
  );
}

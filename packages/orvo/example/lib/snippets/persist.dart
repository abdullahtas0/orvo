// Snippets used in README.md and doc/guide/11-persist.md (see counter.dart).
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
// #region persist_import
import 'package:orvo/persist.dart';
// #endregion persist_import
import 'package:orvo/restore.dart' show restorable;

class Note {
  const Note(this.text, {this.tags = const []});
  final String text;
  final List<String> tags;

  Map<String, Object?> toJson() => {'text': text, 'tags': tags};
  static Note fromJson(Object? json) {
    final map = json! as Map<String, Object?>;
    return Note(
      map['text']! as String,
      tags: (map['tags']! as List<Object?>).cast<String>(),
    );
  }
}

/// Stand-in for shared_preferences in this snippet.
abstract interface class Prefs {
  String? getString(String key);
  Future<bool> setString(String key, String value);
}

// #region persist_basic
final themeMode = persisted<ThemeMode>(
  (ref) => ThemeMode.system,
  key: 'theme',
  codec: PersistCodec.enumByName(ThemeMode.values),
);

final notes = persisted<List<Note>>(
  (ref) => const [],
  key: 'notes',
  codec: PersistCodec.json(
    (list) => [for (final note in list) note.toJson()],
    (json) => [for (final note in json! as List<Object?>) Note.fromJson(note)],
  ),
  version: 2,
  // Version 1 stored notes without tags.
  migrate: {1: addEmptyTags},
);

String addEmptyTags(String v1) => jsonEncode([
  for (final note in jsonDecode(v1) as List<Object?>)
    {...note! as Map<String, Object?>, 'tags': <String>[]},
]);
// #endregion persist_basic

// #region persist_store
final class PrefsPersistStore implements PersistStore {
  PrefsPersistStore(this.prefs);

  final Prefs prefs;

  @override
  String? read(String key) => prefs.getString(key);

  @override
  Future<void> write(String key, String value) => prefs.setString(key, value);
}

Widget app(Prefs prefs, Widget child) => OrvoScope(
  overrides: [persistStore.overrideWithValue(PrefsPersistStore(prefs))],
  child: child,
);
// #endregion persist_store

// #region persist_test
final container = OrvoContainer(
  overrides: [
    persistStore.overrideWithValue(
      MemoryPersistStore({'theme': 'orvo:v1\ndark'}),
    ),
  ],
);
// #endregion persist_test

// #region restore_basic
final selectedTab = restorable<int>(
  (ref) => 0,
  id: 'selectedTab',
  codec: PersistCodec(encode: (tab) => '$tab', decode: int.parse),
);

void main() => runApp(
  const OrvoScope(
    restorationId: 'app',
    child: MaterialApp(home: Home()),
  ),
);
// #endregion restore_basic

class Home extends StatelessWidget {
  const Home({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox();
}

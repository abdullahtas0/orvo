// Snippets used in README.md and doc/guide/11-persist.md (see counter.dart).
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
// #region persist_import
import 'package:orvo/persist.dart';
// #endregion persist_import
import 'package:orvo/query.dart';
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

class TodoApi {
  Future<void> add(String id, String title) async {}
  Future<void> delete(String id) async {}
}

final todoApi = state((ref) => TodoApi(), name: 'todoApi');

// #region offline_queue
final addTodo = action(
  (ref, ({String id, String title}) todo) =>
      ref.read(todoApi).add(todo.id, todo.title),
  name: 'addTodo',
);
final deleteTodo = action(
  (ref, String id) => ref.read(todoApi).delete(id),
  name: 'deleteTodo',
);

final todoQueue = offlineQueue(
  key: 'todos.queue',
  actions: [
    addTodo.queued(
      id: 'addTodo',
      codec: PersistCodec.json((todo) => {'id': todo.id, 'title': todo.title}, (
        json,
      ) {
        final map = json! as Map<String, Object?>;
        return (id: map['id']! as String, title: map['title']! as String);
      }),
    ),
    deleteTodo.queued(id: 'deleteTodo', codec: PersistCodec.string),
  ],
);

// The id is made on the device, so a call that runs twice adds one todo.
Future<void> add(Ref ref, String title) => ref.enqueue(todoQueue, addTodo, (
  id: '${DateTime.now().microsecondsSinceEpoch}',
  title: title,
));

class PendingBadge extends OrvoWidget {
  const PendingBadge({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final status = ref.watch(todoQueue.status);
    if (status.pending.isEmpty) return const SizedBox.shrink();
    return Text('${status.pending.length} waiting to sync');
  }
}
// #endregion offline_queue

typedef Todo = ({String id, String title});

final class TodoListApi extends TodoApi {
  Future<List<Todo>> list() async => const [];
}

final todoListApi = state((ref) => TodoListApi(), name: 'todoListApi');

// #region queue_changes
final todos = query((ref) => ref.watch(todoListApi).list(), name: 'todos');

final removeTodo = action(
  (ref, String id) => ref.read(todoListApi).delete(id),
  name: 'removeTodo',
);

final removals = offlineQueue(
  key: 'todos.removals',
  actions: [
    removeTodo.queued(
      id: 'removeTodo',
      codec: PersistCodec.string,
      changes: (id) => [
        todos.change((list) => [...list.where((todo) => todo.id != id)]),
      ],
    ),
  ],
);

// The todo is gone from every screen at once, and stays gone after a restart.
Future<void> remove(Ref ref, String id) =>
    ref.enqueue(removals, removeTodo, id);
// #endregion queue_changes

// Snippets used in README.md and doc/guide/09-query.md (see counter.dart).
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
// #region query_import
import 'package:orvo/query.dart';

// #endregion query_import

class Todo {
  const Todo(this.id, this.title, {this.done = false});
  final int id;
  final String title;
  final bool done;
}

class TodoApi {
  Future<List<Todo>> todos({required CancelSignal cancel}) async => const [];
  Future<Todo> todo(int id, {required CancelSignal cancel}) async =>
      Todo(id, 'todo $id');
  Future<void> complete(int id) async {}
}

final todoApi = state((ref) => TodoApi(), name: 'todoApi');

// #region query_basic
final todos = query(
  (ref) => ref.watch(todoApi).todos(cancel: ref.cancelSignal),
  staleTime: const Duration(minutes: 1),
  name: 'todos',
);
// #endregion query_basic

// #region query_keyed
final todo = family(
  (int id) => query(
    (ref) => ref.watch(todoApi).todo(id, cancel: ref.cancelSignal),
    staleTime: const Duration(minutes: 1),
    cacheTime: const Duration(minutes: 10),
    name: 'todo($id)',
  ),
);

class TodoTitle extends OrvoWidget {
  const TodoTitle(this.id, {super.key});

  final int id;

  @override
  Widget build(BuildContext context, Ref ref) => switch (ref.watch(todo(id))) {
    // Also while it reloads, and when a reload failed.
    AsyncValue(hasValue: true, :final requireValue) => Text(requireValue.title),
    AsyncLoading(retryCount: > 0) => const Text('Reconnecting…'),
    AsyncError(:final error) => Text('Could not load: $error'),
    _ => const Text('…'),
  };
}
// #endregion query_keyed

// #region query_invalidate
final completeTodo = action((ref, int id) async {
  await ref.read(todoApi).complete(id);
  ref.invalidate(todo(id)); // reloads it if it is on screen
  ref.invalidate(todos);
}, name: 'completeTodo');
// #endregion query_invalidate

// #region query_optimistic
final markDone = action(
  (ref, int id) => ref.optimistic(
    todos,
    // Shown at once. Applying it twice gives the same list: a reload can
    // bring the server's copy while the change is still shown.
    (list) => [
      for (final t in list) t.id == id ? Todo(t.id, t.title, done: true) : t,
    ],
    () => ref.read(todoApi).complete(id),
  ),
  name: 'markDone',
);
// #endregion query_optimistic

class TodoWriteApi {
  Future<Todo> rename(int id, String title) async => Todo(id, title);
}

final todoWriteApi = state((ref) => TodoWriteApi(), name: 'todoWriteApi');

// #region query_set_data
final rename = action((ref, (int, String) change) async {
  final (id, title) = change;
  // The server answers with the changed todo: put it in, no reload.
  final saved = await ref.read(todoWriteApi).rename(id, title);
  ref.setData(todos, (list) => [for (final t in list) t.id == id ? saved : t]);
}, name: 'rename');
// #endregion query_set_data

// #region query_optimistic_no_reload
final markDoneNoReload = action(
  (ref, int id) => ref.optimistic(
    todos,
    (list) => [
      for (final t in list) t.id == id ? Todo(t.id, t.title, done: true) : t,
    ],
    () => ref.read(todoApi).complete(id),
    // The change is what the server did: keep it, do not reload the list.
    reload: false,
  ),
  name: 'markDoneNoReload',
);
// #endregion query_optimistic_no_reload

final doneCount = query((ref) async => 0, name: 'doneCount');

// #region query_optimistic_all
/// The list, every cached todo with this id, and the counter change at
/// once; a failure undoes all three.
final markDoneEverywhere = action(
  (ref, int id) => ref.optimisticAll([
    todos.change(
      (list) => [
        for (final t in list) t.id == id ? Todo(t.id, t.title, done: true) : t,
      ],
    ),
    todo.changeEach((t) => t.id == id ? Todo(t.id, t.title, done: true) : t),
    doneCount.change((n) => n + 1),
  ], () => ref.read(todoApi).complete(id)),
  name: 'markDoneEverywhere',
);
// #endregion query_optimistic_all

class ExportApi {
  Future<String> status({CancelSignal? cancel}) async => 'running';
}

final exportApi = derived((ref) => ExportApi(), name: 'exportApi');

// #region query_polling
final serverStatus = query(
  (ref) => ref.watch(todoApi).todos(cancel: ref.cancelSignal),
  refetchInterval: const Duration(seconds: 30), // only while visible
  retry: const RetryPolicy.exponential(maxRetries: 5),
  name: 'serverStatus',
);
// #endregion query_polling

// #region query_polling_until
final exportJob = query(
  (ref) => ref.watch(exportApi).status(cancel: ref.cancelSignal),
  // While there is no data yet, for example when the first load failed.
  refetchInterval: const Duration(seconds: 4),
  // Every 4 seconds until the job ends; null stops the polling.
  refetchIntervalFor: (status) => switch (status) {
    'done' || 'failed' => null,
    _ => const Duration(seconds: 4),
  },
  name: 'exportJob',
);
// #endregion query_polling_until

// #region query_online
/// Feed `online` from any connectivity source, for example the
/// connectivity_plus plugin's stream. Stale queries that are on screen
/// reload when it turns true.
void bindConnectivity(OrvoContainer container, Stream<bool> isOnline) {
  isOnline.listen((value) => container.set(online.to(value)));
}
// #endregion query_online

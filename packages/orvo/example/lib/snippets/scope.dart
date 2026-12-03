// Snippets used in README.md and doc/guide/12-scopes.md (see counter.dart).
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo/query.dart';

class Todo {
  const Todo(this.id, this.title, {this.done = false});
  final int id;
  final String title;
  final bool done;
}

class TodoApi {
  Future<List<Todo>> fetchAll({required CancelSignal cancel}) async => [];
  Future<String> author(int todoId, {required CancelSignal cancel}) async =>
      'someone';
}

final todoApi = state((ref) => TodoApi(), name: 'todoApi');
final todos = query(
  (ref) => ref.watch(todoApi).fetchAll(cancel: ref.cancelSignal),
  name: 'todos',
);
final selectedId = state<int?>((ref) => null, name: 'selectedId');

// #region scope_row
/// The todo a row shows. Each row's scope gives its own.
final currentTodo = state<Todo>(
  (ref) => throw StateError('currentTodo is set by the row scope'),
  name: 'currentTodo',
);

/// Depends on the row: each row computes its own.
final isSelected = derived(
  (ref) => ref.watch(selectedId) == ref.watch(currentTodo).id,
  name: 'isSelected',
);

/// Depends on the row through an await: also per row.
final author = asyncDerived((ref) async {
  final todo = ref.watch(currentTodo);
  return ref.watch(todoApi).author(todo.id, cancel: ref.cancelSignal);
}, name: 'author');

class TodoList extends OrvoWidget {
  const TodoList({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final list = ref.watch(todos).valueOrNull ?? const <Todo>[];
    return ListView(
      children: [
        for (final todo in list)
          OrvoScope(
            key: ValueKey(todo.id),
            overrides: [currentTodo.overrideWithValue(todo)],
            child: const TodoTile(),
          ),
      ],
    );
  }
}

class TodoTile extends OrvoWidget {
  const TodoTile({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final todo = ref.watch(currentTodo);
    return ListTile(
      title: Text(todo.title),
      subtitle: Text(ref.watch(author).valueOrNull ?? '…'),
      selected: ref.watch(isSelected),
      // A state the row does not override is the app's: this selects the
      // todo for every widget that watches selectedId.
      onTap: () => ref.set(selectedId.to(todo.id)),
    );
  }
}
// #endregion scope_row

// #region scope_preview
/// A screen previewed with fake data: everything below sees the fake API,
/// and what reads it (the todos query, every row's author) is computed
/// for the preview. The rest of the app is untouched.
class TodosPreview extends StatelessWidget {
  const TodosPreview({super.key});

  @override
  Widget build(BuildContext context) => OrvoScope(
    overrides: [todoApi.overrideWithValue(FakeTodoApi())],
    child: const TodoList(),
  );
}
// #endregion scope_preview

class FakeTodoApi implements TodoApi {
  @override
  Future<List<Todo>> fetchAll({required CancelSignal cancel}) async => const [
    Todo(1, 'Buy milk'),
    Todo(2, 'Write the report', done: true),
  ];

  @override
  Future<String> author(int todoId, {required CancelSignal cancel}) async =>
      'Preview user';
}

// #region scope_container
void rowOutsideWidgets() {
  final app = OrvoContainer();
  final row = app.scope(
    overrides: [currentTodo.overrideWithValue(const Todo(1, 'Buy milk'))],
  );
  row.read(isSelected); // false: computed in the row's scope
  row.set(selectedId.to(1)); // the app's state
  row.read(isSelected); // true
  row.dispose(); // releases what the row computed, nothing of the app's
  app.dispose();
}
// #endregion scope_container

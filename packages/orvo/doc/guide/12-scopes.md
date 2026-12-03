# Scopes: a different value for one part of the tree

Some values belong to a part of the screen, not to the whole app: the todo a list row shows, the user a dialog edits, the fake data a preview runs on. An `OrvoScope` inside another one replaces definitions for the widgets below it and shares everything else with the scope above ([ADR-0031](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0031-alt-agac-scope.md)).

## A value per row

```dart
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
```

Each row is an `OrvoScope` that overrides `currentTodo`. The widgets below it read the row's todo with `ref.watch(currentTodo)`; nothing passes it down as a parameter.

## What a scope shares, and what it computes

You do not declare which definitions belong to a scope. orvo follows what each one reads:

- **Overridden:** the scope's own. `currentTodo` above.
- **A state that is not overridden:** the outer scope's. `selectedId` is the app's; a row that writes it selects the todo for everyone.
- **A computed definition** (`derived`, `asyncDerived`, `query`, `paged`): computed by the scope if it depends on an override, directly or through other definitions; otherwise shared. `isSelected` and `author` read `currentTodo`, so each row computes its own. `todos` reads nothing a row overrides, so all rows share one request, one cache and one `invalidate`.
- **An action:** shared, with its state and its concurrency policy. Its body reads and writes through the scope that ran it, so an action run from a row sees the row's todo.

Dependencies change while the app runs: a definition can start reading an override after a branch flips or after an `await`. orvo notices at that moment and moves the definition into the scope, before anyone in the scope sees a value computed without the override. A definition that moved stays in the scope until the scope goes away.

With riverpod 3.5, the same row needs `dependencies: [currentTodo]` on every provider that reads it, and on every provider that reads those, kept in sync by hand; a missing entry is caught by a debug assert when the read happens (sources in ADR-0031). orvo has no such list to forget.

## A preview with fake data

```dart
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
```

Everything that reads `todoApi` inside the preview (the `todos` query and every row's `author`) runs against the fake API. The real app next to it keeps its own data.

## When the override changes

A row that rebuilds with a different todo does not need a new scope: when the `overrideWithValue` value changes (by `==`), the scope writes it and what depends on it updates. Functions given with `overrideWith` are kept from the first build, since a new closure arrives on every build. The set of overridden definitions cannot change; give the `OrvoScope` a new `key` for a different set.

A nested scope only takes `overrides`. The observer, the DevTools name, the retry policy, `describeValue` and `restorationId` belong to the root scope; setting one on a nested scope throws OV010.

## Outside widgets

```dart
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
```

`container.scope(overrides: ...)` is what a nested `OrvoScope` uses. Dispose the scope when its part of the app goes away. Disposing the outer container disposes its scopes.

## Memory

Removing a scope releases what it created: its overridden nodes, the values it computed for itself, its listeners. Nothing of the outer scope is disposed. A keyed value that only the removed scope watched is released by the outer scope, as when a widget stops watching it.

## Costs

- An app with no nested scope runs none of this: the core checks one null field when a computation reads something for the first time.
- In a scope, reading a shared value goes through one extra node.
- The first time a scope reads a computed definition, the outer scope computes it to see what it reads. If it turns out to depend on an override, that computation was not needed; for async work it is a request. An outer query that nothing watches is cancelled as usual.

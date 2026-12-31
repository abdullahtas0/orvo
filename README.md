<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/brand/logo-dark.png">
    <img alt="orvo" src="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/brand/logo-light.png" width="340">
  </picture>
</p>

<h3 align="center">State that tells the truth.</h3>

<p align="center">
  Reactive state, async data, actions and the app lifecycle for Flutter,<br>
  correct at every moment, on every platform Flutter runs on.
</p>

<p align="center">
  <a href="https://pub.dev/packages/orvo"><img alt="pub" src="https://img.shields.io/pub/v/orvo?color=FF6B35&label=pub.dev"></a>
  <a href="https://github.com/abdullahtas0/orvo/actions/workflows/ci.yml"><img alt="ci" src="https://github.com/abdullahtas0/orvo/actions/workflows/ci.yml/badge.svg"></a>
  <a href="https://github.com/abdullahtas0/orvo/actions/workflows/e2e.yml"><img alt="e2e" src="https://github.com/abdullahtas0/orvo/actions/workflows/e2e.yml/badge.svg"></a>
  <img alt="platforms" src="https://img.shields.io/badge/Android%20·%20iOS%20·%20web%20·%20Wasm%20·%20macOS%20·%20Windows%20·%20Linux-14B8A6">
  <img alt="license" src="https://img.shields.io/badge/license-MIT-1B1F2A">
</p>

---

Most state bugs are not logic bugs. They are **timing** bugs:

- the total that is wrong for one frame, because half of what it depends on has updated and half has not ([test](packages/orvo/test/core/graph_property_test.dart));
- the search results for *"flu"* that arrive after the results for *"flutter"*, and win ([test](packages/orvo/test/api/async_property_test.dart));
- the payment that runs twice because the button was tapped twice ([test](packages/orvo/test/api/action_test.dart));
- the `setState()` called during build ([test](packages/orvo/test/flutter/build_property_test.dart));
- the draft that was never saved, because the app was closed from the task switcher and `paused` never came ([test](packages/orvo/test/core/lifecycle_test.dart)).

You can write each of these correctly by hand, every time, in every screen. orvo's job is to make the correct version **the only one you can write**. Each line above links to the test that holds orvo to it.

```sh
flutter pub add orvo
```

## Thirty seconds

```dart
final counter = state((ref) => 0, name: 'counter');
final doubled = derived((ref) => ref.watch(counter) * 2, name: 'doubled');

void main() => runApp(const OrvoScope(child: MaterialApp(home: CounterPage())));

class CounterPage extends OrvoWidget {
  const CounterPage({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    return Scaffold(
      body: Center(
        child: Text('${ref.watch(counter)} × 2 = ${ref.watch(doubled)}'),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => ref.update(counter, (c) => c + 1),
        child: const Icon(Icons.add),
      ),
    );
  }
}
```

Three things to notice. There is no class for the state, and no code generation. `ref.watch` works in `build` without a `BuildContext` lookup chain. And `doubled` is not stored anywhere: it is computed when someone reads it, and recomputed only when `counter` changes.

## The whole language

orvo has one way to declare things and one way to read them. Everything else is a consequence.

### `state`: a fact you can change

```dart
final cart = state((ref) => <String>[], name: 'cart');

void addToCart(Ref ref, String item) =>
    ref.update(cart, (items) => [...items, item]);
```

Writes are checked against the type at compile time: `cart.to(42)` does not compile.

### `derived`: a fact that follows

```dart
final cartCount = derived((ref) => ref.watch(cart).length, name: 'cartCount');
final cartIsEmpty = derived((ref) => ref.watch(cartCount) == 0);
```

A derived value recomputes only when something it read has changed, and each affected value recomputes **once** per change, never with half-updated inputs. That is the glitch from the list above, gone ([property tests on thousands of random graphs](packages/orvo/test/core/graph_property_test.dart)).

```dart
class CartBadge extends OrvoWidget {
  const CartBadge({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    // Rebuilds when the count changes, not when the cart's contents do.
    return Badge(
      label: Text('${ref.watch(cartCount)}'),
      child: const Icon(Icons.shopping_cart),
    );
  }
}
```

A widget rebuilds when a value it watched changes, and only then. `CartBadge` above does not rebuild when an item is renamed, because the count did not change.

### `asyncDerived`: a fact that arrives

```dart
final weatherApi = state((ref) => WeatherApi(), name: 'weatherApi');
final city = state((ref) => 'Istanbul', name: 'city');

final weather = asyncDerived((ref) async {
  final name = ref.watch(city);
  return ref.watch(weatherApi).forecast(name, cancel: ref.cancelSignal);
}, name: 'weather');
```

Change `city` while a request is in flight and the old request receives a cancel signal, and its result is ignored even if it arrives last ([race tests](packages/orvo/test/api/async_property_test.dart)). The value is an `AsyncValue`, a sealed type with four states that a `switch` covers completely:

```dart
class HeadlineText extends OrvoWidget {
  const HeadlineText({super.key});

  @override
  Widget build(BuildContext context, Ref ref) => switch (ref.watch(headline)) {
    AsyncData(:final value) => Text(value),
    AsyncError(:final error) => Text('Could not load: $error'),
    AsyncLoading(:final valueOrNull?) => Text('$valueOrNull …'),
    AsyncLoading() || AsyncIdle() => const CircularProgressIndicator(),
  };
}
```

Loading and error states keep the previous data (`valueOrNull`), so a refresh never blanks the screen.

### `stream`: a fact that keeps arriving

`stream((ref) => connectivity.onChanged)` is an async value fed by a `Stream`: subscribed while watched, the last value kept when nobody watches ([guide](packages/orvo/doc/guide/02-async.md#6-values-that-arrive-as-a-stream)).

### `.future`: a fact that waits for another

```dart
final headline = asyncDerived((ref) async {
  final forecast = await ref.watch(weather.future);
  return '${ref.watch(city)}: ${forecast.high}° / ${forecast.low}°';
}, name: 'headline');
```

`headline` reloads when `weather` reloads, keeps its previous text meanwhile, and its future always completes, even if the run it was waiting for was replaced ([ADR-0020](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0020-async-node-beklemek.md)).

### `family`: a fact per id

```dart
class Story {
  const Story(this.title);
  final String title;
}

class StoriesApi {
  Future<Story> fetch(int id, {required CancelSignal cancel}) async =>
      Story('story $id');
}

final storiesApi = state((ref) => StoriesApi(), name: 'storiesApi');

final story = family(
  (int id) => asyncDerived(
    (ref) => ref.watch(storiesApi).fetch(id, cancel: ref.cancelSignal),
    name: 'story($id)',
  ),
);

class StoryTitle extends OrvoWidget {
  const StoryTitle(this.id, {super.key});

  final int id;

  @override
  Widget build(BuildContext context, Ref ref) =>
      Text(ref.watch(story(id)).valueOrNull?.title ?? '…');
}
```

Each key is its own node. The page for story 2 never shows story 1 while it loads. When nothing watches a key any more, it is released after the current event and its request is cancelled.

### `query`: a fact from a server

```dart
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
    AsyncData(:final value) => Text(value.title),
    AsyncLoading(retryCount: > 0) => const Text('Reconnecting…'),
    AsyncError(:final error) => Text('Could not load: $error'),
    _ => const Text('…'),
  };
}
```

A `query` is an async definition that knows how old its data may be. Fresh data is never fetched again; stale data stays on screen and reloads when the screen comes back, when the app becomes visible, and when the device comes back online. Failures retry with backoff, and `ref.invalidate(todo)` after a write reloads what is on screen. It comes from `package:orvo/query.dart` ([guide](packages/orvo/doc/guide/09-query.md)).

When one tap changes several places (the list, the item's detail, a counter), `ref.optimisticAll` shows them all at once and undoes them all together if the request fails:

```dart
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
```

### `paged`: a list that grows

```dart
final results = family(
  (String term) => paged<int, Product>(
    (ref, offset) async {
      final page = await ref
          .watch(shopApi)
          .search(term, offset: offset, cancel: ref.cancelSignal);
      return PageResult(page, next: page.length < 20 ? null : offset + 20);
    },
    first: 0,
    name: 'results($term)',
  ),
);

class Results extends OrvoWidget {
  const Results(this.term, {super.key});

  final String term;

  @override
  Widget build(BuildContext context, Ref ref) {
    final value = ref.watch(results(term));
    final list = value.valueOrNull; // kept while a new search loads
    if (list == null) {
      return value is AsyncError
          ? Text('Could not search: ${value.error}')
          : const CircularProgressIndicator();
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 500) ref.loadMore(results(term));
        return false;
      },
      child: ListView(
        children: [
          for (final product in list.items) Text(product.name),
          if (list.isLoadingMore) const LinearProgressIndicator(),
          if (list.loadMoreError != null)
            TextButton(
              onPressed: () => ref.loadMore(results(term)),
              child: const Text('Could not load more. Retry'),
            ),
        ],
      ),
    );
  }
}
```

`paged` loads a list one page at a time. `ref.loadMore` asks for the next page and does nothing while one loads or at the end, so it is safe to call on every scroll event. A failed page keeps the list on screen with `loadMoreError`, and calling `loadMore` again retries it. When a value the first page watched changes, or on `refresh`, the list starts again from the first page, and the old pages stay on screen until it arrives. It comes from `package:orvo/collection.dart` ([guide](packages/orvo/doc/guide/10-paged.md)).

### `persisted`: a fact that survives a restart

```dart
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
```

A `persisted` state is saved after it changes and restored when the app starts. Every save is debounced, and pending saves run at once when the app is hidden. The stored value carries its version, and `migrate` brings old data up to date. If stored data cannot be read, the state starts from its initial value and the data is kept until the user changes something, so a bug in a new version does not erase it. You bring the storage (shared_preferences, hive, a file) through a two-method interface. It comes from `package:orvo/persist.dart` ([guide](packages/orvo/doc/guide/11-persist.md)). Its sibling `restorable` brings back where the user was after Android or iOS killed the app in the background, which none of riverpod, bloc or provider support.

### `OrvoScope`: a different fact for one part of the tree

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

An `OrvoScope` inside another one replaces definitions for the widgets below it. You do not list what belongs to the scope: orvo follows what each definition reads. `isSelected` and `author` read the row's todo, so each row computes its own; `todos` reads nothing a row overrides, so all rows share one request and one cache; `selectedId` is not overridden, so a row writes the app's. When a definition starts reading an override later (a branch flips, an `await` returns), it moves into the scope before the scope sees a wrong value. riverpod needs a hand-kept `dependencies` list on every provider in that chain for the same thing. With 1000 row scopes, keeping every row current through 100 selection changes took 17.5 ms in orvo and 558 ms with riverpod 3.5.0's scoped providers ([benchmark](packages/orvo/benchmark/RESULTS.md), [guide](packages/orvo/doc/guide/12-scopes.md)).

### `history`: a fact you can take back

```dart
final title = state((ref) => '', name: 'title');
final body = state((ref) => '', name: 'body');
final editor = history([title, body], limit: 100);

class EditorToolbar extends OrvoWidget {
  const EditorToolbar({super.key});

  @override
  Widget build(BuildContext context, Ref ref) => Row(
    children: [
      IconButton(
        onPressed: ref.watch(editor.canUndo) ? () => ref.undo(editor) : null,
        icon: const Icon(Icons.undo),
      ),
      IconButton(
        onPressed: ref.watch(editor.canRedo) ? () => ref.redo(editor) : null,
        icon: const Icon(Icons.redo),
      ),
    ],
  );
}
```

Changes made in the same event are one step; undo and redo are not steps; a new change drops the redo. It works on any `state`, several at once, from `package:orvo/history.dart` ([guide](packages/orvo/doc/guide/13-history.md)).

### `action`: a thing that happens

```dart
class Note {
  const Note(this.text);
  final String text;
}

class NotesApi {
  Future<Note> save(Note note, {required CancelSignal cancel}) async => note;
}

final notesApi = state((ref) => NotesApi(), name: 'notesApi');

final saveNote = action(
  (ref, Note note) => ref.read(notesApi).save(note, cancel: ref.cancelSignal),
  concurrency: Concurrency.restart,
  name: 'saveNote',
);

class SaveButton extends OrvoWidget {
  const SaveButton({required this.note, super.key});

  final Note note;

  @override
  Widget build(BuildContext context, Ref ref) {
    final saving = ref.watch(saveNote).isLoading;
    return ElevatedButton(
      onPressed: saving ? null : () => ref.run(saveNote, note),
      child: Text(saving ? 'Saving…' : 'Save'),
    );
  }
}
```

The policy is part of the definition, not of every call site:

| Policy | What a second call does while the first runs |
|---|---|
| `Concurrency.concurrent` | runs as well (the default) |
| `Concurrency.drop` | is ignored: a double tap pays once |
| `Concurrency.restart` | cancels the first: its cancel signal fires, its result is ignored |
| `Concurrency.queue` | waits its turn |
| `Concurrency.debounce(d)` | replaces the first, until calls pause for `d` |

`ref.run` never throws, so it is safe in `onPressed`; the error is in the action's state. `ref.attempt` tells done, failed and skipped (a dropped double tap) apart when you want the outcome. `task` defines an action without an argument (`ref.trigger(signOut)`), and `ref.reset` clears an outcome when a screen opens again.

### The app's own weather

React to the lifecycle like any other value: `polling` is true while the app is visible.

```dart
final polling = derived((ref) => ref.watch(appLifecycle).visible);
```

Or act on a transition, synchronously, the moment it happens:

```dart
final draft = state((ref) => '', name: 'draft');

void saveDraftOnHide(OrvoContainer container, void Function(String) persist) {
  // `hidden` is the last reliable signal on every platform: Android, iOS,
  // web, macOS, Windows and Linux.
  container.lifecycle.on(LifecycleTransition.hidden, () {
    persist(container.read(draft));
  });
}
```

The lifecycle is normalized across platforms, because the platforms do not agree. `paused` never arrives on desktop or the web; `detached` is not guaranteed anywhere. `hidden` is the one signal that arrives everywhere before the app can disappear, so that is where saving belongs ([the platform contract, with sources](https://github.com/abdullahtas0/orvo/blob/main/docs/PLATFORMS.md)).

## Less code, same behavior

The same feature, a debounced search where a newer query aborts the request in flight, written with each library in the idiom its own documentation recommends, and checked by **one behavior test that runs against all three**:

```dart
final searchApi = state((ref) => FakeSearchApi());
final query = state((ref) => '');

final typeQuery = action(
  (ref, String text) => ref.set(query.to(text)),
  concurrency: const Concurrency.debounce(debounce),
);

final results = asyncDerived((ref) async {
  final text = ref.watch(query);
  if (text.isEmpty) return const <String>[];
  return ref
      .watch(searchApi)
      .search(text, abort: ref.cancelSignal.whenCancelled);
});
```

| | Lines | Types you write | Extra packages |
|---|---|---|---|
| **orvo** | **13** | **0** | **0** |
| riverpod 3.5.0 | 22 | 1 | 0 |
| bloc 9.2.3 | 41 | 3 | 1 |

Counted by the test on 2026-12-31. The two other implementations follow riverpod's debounce recipe and bloc's search example, both cited by commit. The comparison, its limits, and the code: [benchmark/RESULTS.md](packages/orvo/benchmark/RESULTS.md#simplicity-one-feature-in-three-libraries-2026-12-02).

### A whole feature from a real app

A story feed with everything production apps need at once: debounced search where a newer query aborts the one in flight, infinite scroll, a like that shows at once in the detail and in the list and goes back if the server refuses, likes made offline that are stored and sent when the connection returns (also after the app was killed), and the app reopening where the user left it after the OS killed it. Written three times, each in its library's documented idiom, and checked by **one behavior test of eight scenarios that runs against all three**; all three pass:

| | Lines | Types you write | Extra packages |
|---|---|---|---|
| **orvo** | **57** | **0** | **0** |
| riverpod 3.5.0 | 181 | 7 | 0 |
| bloc 9.2.3 | 223 | 12 | 3 (`hydrated_bloc`, `bloc_concurrency`, `stream_transform`) |

Counted by the test on 2026-12-31. The offline queue and "where the user was" exist in neither riverpod nor bloc, so those parts are written by hand there; in orvo they are `offlineQueue` and `restorable`. The code: [`orvo_benchmarks/lib/torture`](https://github.com/abdullahtas0/orvo/tree/main/packages/orvo_benchmarks/lib/torture).

## What it costs

Speed is not the reason to choose orvo; the behavior above is. This is what it costs. Every number comes from a benchmark in this repository, on the machine and date given with it.

The same Flutter app, 1000 cells that each show their own value, on GitHub's machine:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/flutter-dark.png">
  <img alt="Time per frame: Flutter alone, orvo, bloc written in two ways, and riverpod" src="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/flutter-light.png" width="100%">
</picture>

| Time per frame | 100 separate writes per frame | One cell written per frame | Every cell written per frame |
|---|---|---|---|
| Flutter alone (a `ValueNotifier` per cell) | 6.07 ms | 3.64 ms | 19.82 ms |
| orvo (a `state` per cell) | 6.22 ms<br><sub>+0.17 ms</sub> | 3.63 ms<br><sub>-0.01 ms</sub> | 20.89 ms<br><sub>+1.00 ms</sub> |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 6.18 ms<br><sub>+0.14 ms</sub> | 3.55 ms<br><sub>-0.08 ms</sub> | 20.88 ms<br><sub>+1.26 ms</sub> |
| riverpod (a `Notifier` per cell) | 6.64 ms<br><sub>+0.54 ms</sub> | 3.66 ms<br><sub>+0.04 ms</sub> | 25.36 ms<br><sub>+5.66 ms</sub> |
| bloc (one `Cubit` with the list, `BlocSelector`) | 16.54 ms<br><sub>+10.28 ms</sub> | 5.35 ms<br><sub>+1.77 ms</sub> | 22.77 ms<br><sub>+2.73 ms</sub> |

<sub>Small: the time added to Flutter alone, compared within each run, then the median. It can differ from the difference of the two medians shown. AMD EPYC 9V74 80-Core Processor (4 cores), Linux desktop, profile mode, Flutter 3.50.4, orvo 1.13.0, flutter_bloc 9.1.4, flutter_riverpod 3.5.0, median of 10 runs, 2026-12-31 ([run](https://github.com/abdullahtas0/orvo/actions/runs/52947156957)).</sub>

- **orvo and bloc with a `Cubit` per cell are level.** One `Cubit` that holds the whole list costs more: every change copies the list and runs every `BlocSelector`.
- **riverpod** takes longer when every cell changes at once. With 100 cells per frame it was about half a millisecond slower, in 9 of these 10 runs and in all 10 of [the next measurement](https://github.com/abdullahtas0/orvo/actions/runs/52959893167). With one cell there is no clear difference.
- **On a phone** (Huawei P40 Pro, Android 10) every cell at once gives the same picture: orvo adds 0.5 ms to a frame of 38 ms, bloc 1.1 ms with a `Cubit` per cell and 3.1 ms with one list, riverpod 5.1 ms. [All phone results](https://github.com/abdullahtas0/orvo/tree/main/packages/orvo/benchmark/phone).

[The latest measurement](https://github.com/abdullahtas0/orvo/tree/benchmark-results) is repeated every week, with every run and the steps to repeat it in your own fork.

Without Flutter, the reactive core next to other Dart libraries:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-dark.png">
  <img alt="Benchmark overview: orvo next to preact_signals, MobX and riverpod" src="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-light.png" width="100%">
</picture>

- **Write + read against preact_signals**: diamond 1.24× faster, chain of 1000 level (1.00× its time); 3.1–4.1× faster than MobX, 28–30× faster than riverpod.
- **Keyed data**: releasing 10k watched keys takes 3.83 ms, 47× less than riverpod; a chain of three async values that wait for each other updates 2.2× faster.

<sub>Apple M1 (8 cores), Version 27.0.1 (Build 26A434), Dart 3.14.0, AOT, median of 7 rounds after a warm-up, 2026-12-04. All tables, the method and how to reproduce them: [benchmark page](https://github.com/abdullahtas0/orvo/tree/main/packages/orvo/benchmark).</sub>

Every pull request that changes orvo runs the benchmarks again, and CI fails if orvo falls far behind preact_signals or riverpod measured on the same machine.

## Tested like it matters

- **Every behavioural invariant** of the core (glitch-freedom, laziness, cancellation, lifecycle order, privacy, releasing unused nodes, …) has a scenario test and a **property test**: random inputs, thousands of seeds, checked against a model ([invariants](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md), [coverage table](https://github.com/abdullahtas0/orvo/blob/main/docs/TESTING.md)). Each property test was checked to fail when its rule is broken on purpose.
- **Every platform:** end-to-end tests on Android, iOS, macOS, Windows, Linux, and in Chrome, Firefox and Safari, in debug and in AOT builds (the iOS simulator runs debug only), for an example app and for a real app.
- **The real app** is [orvo news](https://github.com/abdullahtas0/orvo/tree/main/apps/orvo_news), a Hacker News reader against the live API. Every module is used there first.
- **Every code block** in this README and in the guides is compiled and analyzed in CI.

## Testing your code

```dart
final counter = state((ref) => 0, name: 'counter');
final doubled = derived((ref) => ref.watch(counter) * 2, name: 'doubled');

void main() {
  test('doubled follows counter', () {
    final container = testContainer(overrides: [counter.overrideWithValue(2)]);
    addTearDown(container.dispose);
    final values = record(container, doubled);
    container.set(counter.to(5));
    expect(values.values, [4, 10]);
  });
}
```

`package:orvo/testing.dart` has no dependency on `flutter_test`, so the same tests run on the VM, in Chrome with dart2js, and with dart2wasm. It also has a fake clock, an event recorder and the lifecycle sequences of each platform. [Testing guide](packages/orvo/doc/guide/06-testing.md).

## See it think

In debug builds every `OrvoScope` appears in the **orvo** tab of Flutter DevTools:

- **Graph:** the live dependency graph, including which widgets watch what, and each value.
- **Why it rebuilt:** select a widget and follow its last rebuild back to the write that caused it, even across an `await`.
- **History:** every state write; click one to take the app back to that moment, then back to now.
- **Queries:** every query and paged list, fresh or stale, when it will be released; invalidate, refetch, and inject a failure, a delay or a lost connection to see your error and loading screens without touching the server.
- **Performance:** the most expensive computations and the most rebuilt widgets.

Values show only their type unless you ask for more, nodes marked `sensitive` are always redacted, and release builds contain none of it. [DevTools guide](packages/orvo/doc/guide/07-devtools.md).

## Errors that teach

Every error orvo throws has a stable code, `OV001` to `OV010`, and a page that explains why it happened and what to do ([error reference](https://github.com/abdullahtas0/orvo/blob/main/docs/errors.md)).

## Guides

1. [Thinking in orvo](packages/orvo/doc/guide/01-thinking-in-orvo.md): definitions, containers, the one reading rule, `select`
2. [Async data](packages/orvo/doc/guide/02-async.md): cancellation, `.future`, refresh, reloading without a spinner, combining sources, streams
3. [Actions](packages/orvo/doc/guide/03-actions.md): the five policies, `attempt`, actions without an argument, `reset`
4. [Data per key](packages/orvo/doc/guide/04-keyed-data.md): `family` and when keys are released
5. [The app lifecycle](packages/orvo/doc/guide/05-lifecycle.md): saving on time, on every platform
6. [Testing](packages/orvo/doc/guide/06-testing.md)
7. [DevTools and debugging](packages/orvo/doc/guide/07-devtools.md)
8. [Recipes](packages/orvo/doc/guide/08-recipes.md): search, settings, optimistic updates of local state, GoRouter, cancelling Dio and http requests, pull to refresh
9. [Server data with `query`](packages/orvo/doc/guide/09-query.md): freshness, cache time, refetch on return and reconnect, retry, invalidation
10. [Lists that grow with `paged`](packages/orvo/doc/guide/10-paged.md): pages, loading more, starting over, items that change on their own
11. [Saved state with `persisted`](packages/orvo/doc/guide/11-persist.md): stores, codecs, versions and migrations, failures, and `restorable` after the OS killed the app
12. [Scopes](packages/orvo/doc/guide/12-scopes.md): a value per list row, a preview with fake data, what a scope shares and what it computes
13. [Undo and redo with `history`](packages/orvo/doc/guide/13-history.md)
14. [Widgets](packages/orvo/doc/guide/14-widgets.md): stateful screens, `ref.listen`, start-up work, releasing resources, naming

Coming from provider, riverpod or bloc? The [migration guide](https://github.com/abdullahtas0/orvo/blob/main/docs/migration.md) maps every concept. orvo works next to them, so you can move one screen at a time.

## Lints and quick fixes

[`orvo_lint`](https://pub.dev/packages/orvo_lint) warns while you type about the mistakes that compile but do not work: `ref.watch` in an `onPressed` (it only reads there), a definition created in `build` (a new one on every build), a request inside a query or an action that is not given the ref's cancel signal (orvo's `CancelSignal`, Dio's `CancelToken`, http's `abortTrigger`), a `switch` that shows a spinner on every background refetch, a selector written inline where it makes a new selection on every rerun, an `onRefresh` that ends before the reload starts, a write or an action run inside a `derived` (it throws at runtime), a query that watches a whole value without `==` to read one field (it reloads on every new value), and an asynchronous action that a tap starts without a concurrency policy (a double tap runs it twice). Alt+Enter fixes the first, the cancel signal, the `onRefresh` and the policy, and converts a `StatelessWidget` or riverpod `ConsumerWidget` to an `OrvoWidget`. Add it to `analysis_options.yaml`:

```yaml
plugins:
  orvo_lint: ^1.5.0
```

## With an AI coding agent

Give your agent one link, and it has the whole of orvo: API, guides, migration and rules.

- **Everything in one file:** `https://raw.githubusercontent.com/abdullahtas0/orvo/main/llms-full.txt`
- **An index of the documents** ([llms.txt](https://llmstxt.org) standard): `https://raw.githubusercontent.com/abdullahtas0/orvo/main/llms.txt`
- **Skills in your project:** `dart run skills@ get` installs orvo's rules for agents (core, async, actions, migration, testing).

For example: *"Read https://raw.githubusercontent.com/abdullahtas0/orvo/main/llms-full.txt, then migrate the search feature in lib/search from bloc to orvo, one feature at a time, and move its tests."*

## What 1.x is, and is not

1.0 is the core, with a public API that only grows from here ([what is frozen](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0022-1.0-api-dondurma.md)). 1.1 adds `query`; 1.2 adds `paged`, `optimistic` and `persisted`; 1.3 adds `restorable` and `offlineQueue`; 1.4 adds scopes that override definitions for a subtree; 1.5 adds time travel, a query inspector and a performance view in DevTools, `history` for undo and redo, `optimisticAll`, and `ref.listenable`; 1.6 adds `orvo_lint`; 1.7 adds `OrvoStatefulWidget`, `ref.listen` in widgets, `ref.onDispose`, `attempt`, `task` and `reset` for actions, `ref.refresh`, and preloaded persistence; 1.8 adds `stream` and `select`; 1.9 adds `ref.attemptTrigger`. Next on the [roadmap](https://github.com/abdullahtas0/orvo/blob/main/docs/ROADMAP.md). Each addition is optional and comes with its own design record.

## This repository

| Path | What it is |
|---|---|
| [`packages/orvo`](packages/orvo) | The package published on pub.dev |
| [`packages/orvo/doc/guide`](packages/orvo/doc/guide) | The guides |
| [`packages/orvo_lint`](packages/orvo_lint) | `orvo_lint`, the analyzer plugin: lint rules, quick fixes and an assist |
| [`packages/orvo_devtools_extension`](packages/orvo_devtools_extension) | The DevTools extension (built into the package at release) |
| [`packages/orvo_benchmarks`](packages/orvo_benchmarks) | Benchmarks and side-by-side scenarios against riverpod, bloc, MobX and provider |
| [`packages/orvo_flutter_benchmarks`](packages/orvo_flutter_benchmarks) | Frame-time benchmark |
| [`apps/orvo_news`](apps/orvo_news) | orvo news, the dogfood app on the live Hacker News API |
| [`docs`](docs) | The [roadmap](docs/ROADMAP.md), the [migration guide](docs/migration.md), the [error reference](docs/errors.md), and the design documents (in Turkish): invariants, decision records (ADRs), platform contract, testing |

## Contributing

Issues and pull requests are welcome. Read [CONTRIBUTING.md](https://github.com/abdullahtas0/orvo/blob/main/CONTRIBUTING.md) first: decisions go through design records, behavior through tests, and performance claims through benchmarks. MIT licensed.

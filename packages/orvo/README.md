# orvo

State management for Flutter that stays correct across the whole app: reactive state, async data, actions, app lifecycle and every platform Flutter runs on.

> **Status: pre-release (0.x).** The API may still change. Everything below works and is tested today (see [What is not done yet](#what-is-not-done-yet)).

## Why orvo

Every row links to the test or measurement behind it.

| | |
|---|---|
| **Glitch-free and minimal** | A change recomputes each affected value once, and nothing whose inputs did not change. Checked against a reference model on thousands of random graphs ([property tests](test/core/graph_property_test.dart)). |
| **Async without races** | A slow, older request never overwrites a newer result; superseded work gets a cancel signal; reads after `await` are still tracked ([tests](test/api/async_test.dart)). |
| **Actions with concurrency policies** | `concurrent`, `drop`, `restart`, `queue`, `debounce`. With `restart`, superseded work can stop immediately through a cancel callback ([tests](test/api/action_test.dart)). |
| **Lifecycle on every platform** | Save on `hidden`, the one signal that arrives on Android, iOS, web, macOS, Windows and Linux ([platform contract](https://github.com/abdullahtas0/orvo/blob/main/docs/PLATFORMS.md)). |
| **Never rebuilds during build** | Writes made while building are applied in the next frame; only the widgets that read a changed value rebuild ([widget tests](test/flutter/widgets_test.dart)). |
| **Explains itself** | Every computation and effect run records why it ran: which write, through which dependency ([observer tests](test/core/observer_test.dart)). |
| **No code generation, web and Wasm ready** | 160/160 pub points and WASM-ready (checked with `pana` in CI). |
| **Testing without flutter_test** | `package:orvo/testing.dart` works in any test framework, on the VM and the web. |

## Install

```
flutter pub add orvo
```

Wrap your app in an `OrvoScope`.

## A counter in one minute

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

## Async data

```dart
class User {
  const User(this.name);
  final String name;
}

class Api {
  Future<User> fetchUser(int id, {required CancelSignal cancel}) async =>
      User('user $id');
}

final api = state((ref) => Api(), name: 'api');
final userId = state((ref) => 1, name: 'userId');

final user = asyncDerived((ref) async {
  final id = ref.watch(userId);
  return ref.watch(api).fetchUser(id, cancel: ref.cancelSignal);
}, name: 'user');

class UserName extends OrvoWidget {
  const UserName({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    return switch (ref.watch(user)) {
      AsyncData(:final value) => Text(value.name),
      AsyncError(:final error) => Text('Error: $error'),
      AsyncLoading(isRefreshing: true, :final valueOrNull) => Text(
        '${valueOrNull?.name} (refreshing)',
      ),
      AsyncLoading() || AsyncIdle() => const CircularProgressIndicator(),
    };
  }
}
```

`AsyncLoading` and `AsyncError` keep the previous data, so a refresh never blanks the screen.

## Data per key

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

`story(42)` is an ordinary definition: watch it, refresh it, await `story(42).future`. Each key has its own node, so a page for story 2 never shows story 1's data while it loads. A keyed node that nothing watches any more is released after the current event, and its request is cancelled; a key that is only read is released the same way. Keys compare by value (`int`, `String`, records).

## Actions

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

`ref.run` never throws (the error is in the action's state), so it is safe in `onPressed`. Use `ref.runOrThrow` when the caller needs the error.

## App lifecycle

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

## Testing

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

## DevTools

In debug builds every `OrvoScope` appears in the **orvo** tab of Flutter DevTools:

- the live dependency graph, including which widgets watch what;
- each node's value, freshness and version;
- an event timeline. Select an event to see the chain of changes back to the write that caused it, including the result of an async load, written after an `await`, back to the change that started the load.

Values show only their type unless you pass `describeValue: (v) => '$v'` to `OrvoScope`. Nodes created with `sensitive: true` are always redacted, including their error messages. Nothing is sent until you press **Record events**. Release and profile builds contain none of this.

## Errors

Every error has a stable code (`OV001`, `OV002`, …) explained in the [error reference](https://github.com/abdullahtas0/orvo/blob/main/docs/errors.md).

## Performance, measured

Full method and numbers: [benchmark/RESULTS.md](benchmark/RESULTS.md) (AOT, Apple M1).

- **Synchronous write+read** (diamond and 1000-node chain): level with preact_signals 7.0.0 (0.95–1.0×) and about 23–27× faster than riverpod 3.5.0.
- **Creating nodes:** about 1.4× slower than preact_signals.
- **Memory:** about 370 bytes per node, compared with about 310 for signals and about 3.75 KB for riverpod.
- **Widget rebuild frame time** (1000 cells, profile mode): no meaningful difference between orvo, signals and riverpod.
- **10,000 writes in one turn:** with the microtask scheduler, orvo delivers one notification per listener and is the fastest of the three.

## What is not done yet

- Query/cache, pagination, persistence and state restoration (planned after 1.0)

## Learn more

- [Migration from provider, riverpod and bloc](https://github.com/abdullahtas0/orvo/blob/main/docs/migration.md)
- [Design documents](https://github.com/abdullahtas0/orvo/tree/main/docs)
- Agent skills: run `dart run skills@ get` in your project to install orvo's skills for AI coding agents.

---
name: orvo-migrate
description: >-
  Use when the user is migrating a feature from provider, riverpod or bloc to
  orvo, or asks how a provider/riverpod/bloc concept maps to orvo.
---

# Migrating to orvo

## Guidelines

- Migrate one feature at a time. `OrvoScope` can sit next to `ProviderScope`, `MultiProvider` or `BlocProvider`; they do not interfere. There is no runtime bridge.
- Map concepts:
  - provider `ChangeNotifier` / riverpod `Notifier` / bloc `Cubit` state → one `state(...)` per field.
  - riverpod `Provider`, provider `Selector`, bloc `BlocSelector` → `derived(...)`.
  - riverpod `FutureProvider` / `AsyncNotifier.build` → `asyncDerived(...)`.
  - riverpod `.family` → `family((K key) => definition)`, watched as `story(id)`; `autoDispose` is automatic for keyed definitions; `ref.watch(p.future)` → `await ref.watch(def.future)`.
  - Notifier/Cubit methods and bloc event handlers → one `action(...)` each.
  - bloc_concurrency `droppable()` / `restartable()` / `sequential()` → `Concurrency.drop` / `Concurrency.restart` / `Concurrency.queue`.
  - `ConsumerWidget`, `Consumer`, `BlocBuilder`, `context.watch` → `OrvoWidget` / `OrvoBuilder` with `ref.watch`.
  - `ProviderContainer` and `blocTest` → `testContainer` and `record` (see the orvo-testing skill).
- Replace `emit.isDone` checks after `await` with `ref.cancelSignal`, and pass the signal to the I/O call.
- Save state on `LifecycleTransition.hidden`, not on `paused` or `detached`: those never arrive on desktop.
- Collections compare by identity: replace in-place mutation (`list.add` then `notifyListeners()`) with writing a new collection.
- Keep behavior the same first; add policies (debounce, drop) in a separate change.

## Examples

A bloc search handler with `restartable()`, rewritten:

```dart
// Before (bloc): a SearchBloc with an `on<QueryChanged>` handler using
// `restartable()`, and a `results` field in its state.
// After (orvo): one state per field, one action per event.
class SearchApi {
  Future<List<String>> search(String q, {required CancelSignal cancel}) async =>
      [q];
}

final searchApi = state((ref) => SearchApi(), name: 'searchApi');
final results = state((ref) => const <String>[], name: 'results');

final queryChanged = action(
  (ref, String q) async {
    final found = await ref.read(searchApi).search(q, cancel: ref.cancelSignal);
    ref.set(results.to(found));
  },
  concurrency: Concurrency.restart,
  name: 'queryChanged',
);
```

Saving on hide, which works on every platform:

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

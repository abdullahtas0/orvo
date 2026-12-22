---
name: orvo-migrate
description: >-
  Use when the user is migrating a feature from provider, riverpod or bloc to
  orvo, or asks how a provider/riverpod/bloc concept maps to orvo.
---

# Migrating to orvo

## Procedure, one feature at a time

1. Add `orvo` to `pubspec.yaml` and wrap the app in `OrvoScope` (inside or next to the existing `ProviderScope` / `MultiBlocProvider`).
2. Pick one feature. For its Cubit/Bloc/Notifier/ChangeNotifier:
   - each field of its state → a top-level `state(...)`;
   - each getter or value computed from other values → `derived(...)`;
   - each load from a server → `query(...)` (or `asyncDerived(...)`), keyed loads → `family(...)`;
   - each method or event handler → an `action(...)` with the same concurrency (`restartable()` → `Concurrency.restart`, ...).
3. Replace `BlocBuilder` / `Consumer` / `context.watch` in that feature's widgets with `OrvoWidget` and `ref.watch`; button handlers call `ref.run(action, arg)`.
4. Move its tests: `blocTest` / `ProviderContainer` → `testContainer` and `record` (orvo-testing skill).
5. Delete the old class once nothing uses it; run the app and the tests; then the next feature.

## Guidelines

- Migrate one feature at a time. `OrvoScope` can sit next to `ProviderScope`, `MultiProvider` or `BlocProvider`; they do not interfere. There is no runtime bridge.
- Map concepts:
  - provider `ChangeNotifier` / riverpod `Notifier` / bloc `Cubit` state → one `state(...)` per field.
  - riverpod `Provider`, provider `Selector`, bloc `BlocSelector` → `derived(...)`.
  - riverpod `FutureProvider` / `AsyncNotifier.build` → `query(...)` when it makes a request (riverpod 3 retries failed providers by default, `query` retries, `asyncDerived` never does), else `asyncDerived(...)`.
  - riverpod `.family` → `family((K key) => definition)`, watched as `story(id)`; `autoDispose` is automatic for keyed definitions; `ref.watch(p.future)` → `await ref.watch(def.future)`.
  - Notifier/Cubit methods and bloc event handlers → one `action(...)` each.
  - bloc_concurrency `droppable()` / `restartable()` / `sequential()` → `Concurrency.drop` / `Concurrency.restart` / `Concurrency.queue`.
  - `ConsumerWidget`, `Consumer`, `BlocBuilder`, `context.watch` → `OrvoWidget` / `OrvoBuilder` with `ref.watch`.
  - `ConsumerStatefulWidget` / `ConsumerState` → `OrvoStatefulWidget` / `OrvoState` (its `ref` works in `initState`).
  - riverpod `ref.listen` in widgets, `BlocListener` → `ref.listen(def, ...)` in `build` or in `initState`; it stops with the widget.
  - riverpod `ref.onDispose` → `ref.onDispose`; `ref.refresh(p.future)` → `ref.refresh(def)` (never throws); `autoDispose` on a `FutureProvider` → `query(cacheTime: Duration.zero)` (riverpod releases at once, a default `query` after 5 minutes); a `FutureProvider` without `autoDispose` → `query(keepAlive: true, staleTime: <long>)` (without the `staleTime` it reloads each time it is watched again).
  - Methods without arguments → `task((ref) async {...})` and `ref.trigger(def)`.
  - riverpod `StreamProvider` → `stream((ref) => aStream)`; `select` → `def.select(...)`.
  - `ProviderContainer` and `blocTest` → `testContainer` and `record` (see the orvo-testing skill).
  - riverpod `ProviderObserver` / bloc `BlocObserver` → a `GraphObserver` in `OrvoScope(observer:)`; `providerDidFail` / `onError` → `ComputationFailed`, which orvo also sends for failed loads, pages and actions. Report `willRetry: false` ones to a crash service.
  - Data that belongs to an account or user id → `keepPrevious: false` on its `query` / `asyncDerived` / `paged`, so the old account's data never shows while the next one loads or after it fails.
  - `persisted` does not read values stored by `shared_preferences`: give it a new key and read the old key in its `initial`.
  - A file that imports both riverpod and orvo during the move: `Ref`, `AsyncValue`, `AsyncData`, `Override`, `Family` clash; import one with a prefix (`as orvo`).
- Replace `emit.isDone` checks after `await` with `ref.cancelSignal`, and pass the signal to the I/O call.
- Save state on `LifecycleTransition.hidden`, not on `paused` or `detached`: those never arrive on desktop.
- Collections compare by identity: replace in-place mutation (`list.add` then `notifyListeners()`) with writing a new collection.
- Ported `switch`es that only show data for `AsyncData` flash a spinner on every background refetch: put `AsyncValue(hasValue: true, :final requireValue)` before the loading arm, and keep the `AsyncError()` arm above it: `hasValue: true` also matches a failed reload that kept data, and riverpod's `when` shows that error by default (`skipError: false`). Riverpod's refresh is an `AsyncData` with `isLoading`; orvo's is `AsyncLoading(refetch: true)` with `previous`.
- An action's state outlives the screen (unlike a widget's local error flag): `ref.reset(action)` when the screen opens, or use `ref.attempt` and keep the outcome in the widget.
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

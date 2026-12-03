# Migrating to orvo

orvo has no runtime bridge to other libraries (ADR-0014). You can migrate one feature at a time: an `OrvoScope` can sit next to a `ProviderScope`, a `MultiProvider` or a `BlocProvider`, and the libraries do not interfere.

## Concept map

| You use | In orvo |
|---|---|
| **provider:** `ChangeNotifierProvider` + `ChangeNotifier` | `state(...)` for each piece of data, `derived(...)` for computed values, actions for methods with side effects |
| **provider:** `context.watch<T>()` | `ref.watch(def)` in an `OrvoWidget` or `OrvoBuilder` (no `BuildContext` needed, also in dialogs and new routes) |
| **provider:** `context.read<T>()` | `ref.read(def)` |
| **provider:** `Selector` / `context.select` | a `derived` value; widgets rebuild only when its result changes |
| **riverpod:** `ProviderScope` | `OrvoScope` |
| **riverpod:** `StateProvider` / `NotifierProvider` (synchronous state) | `state((ref) => initial)`; write with `ref.set(def.to(value))` / `ref.update(def, (old) => new)` |
| **riverpod:** `Provider((ref) => ...)` | `derived((ref) => ...)` |
| **riverpod:** `FutureProvider` / `AsyncNotifier` build | `asyncDerived((ref) async => ...)`, same `AsyncValue` idea (`AsyncData`, `AsyncLoading`, `AsyncError`, plus `AsyncIdle`) |
| **riverpod:** `.family` (`FutureProvider.family`, ...) | `family((K key) => definition)`; call it with the key: `ref.watch(story(id))` |
| **riverpod:** `autoDispose` | automatic for keyed definitions: released when nothing watches them; global definitions live with the scope |
| **riverpod:** `ref.watch(provider.future)` | `await ref.watch(def.future)` |
| **riverpod:** `ref.invalidate` / `ref.refresh` on a future | `container.refresh(asyncDef)` (keeps the previous data while loading) |
| **riverpod:** `ConsumerWidget` / `Consumer` | `OrvoWidget` / `OrvoBuilder` |
| **riverpod:** `ProviderContainer` in tests | `testContainer()` from `package:orvo/testing.dart` |
| **riverpod:** `overrideWith` / `overrideWithValue` | the same names on orvo definitions |
| **riverpod:** nested `ProviderScope(overrides:)` with `dependencies: [...]` | a nested `OrvoScope(overrides:)`; drop the `dependencies` lists: what reads an override is computed per scope automatically (ADR-0031) |
| **provider:** a `Provider.value` per list item | a nested `OrvoScope` per item overriding a definition with `overrideWithValue(item)` |
| **riverpod:** experimental mutations | `action(...)` with a concurrency policy |
| **bloc:** `Cubit` state + methods | `state(...)` + actions |
| **bloc:** `Bloc` events + `on<Event>` handlers | one action per event type |
| **bloc:** `droppable()` / `restartable()` / `sequential()` (bloc_concurrency) | `Concurrency.drop` / `Concurrency.restart` / `Concurrency.queue`; plus `Concurrency.debounce` |
| **bloc:** `emit.isDone` checks after `await` | `ref.cancelSignal.isCancelled`, or `ref.cancelSignal.onCancel(...)` to abort I/O immediately |
| **bloc:** `BlocBuilder` / `BlocSelector` | `OrvoBuilder` reading a `derived` value |
| **replay_bloc:** `ReplayCubit` / `undo()` / `redo()` | `history([states])` with `ref.undo` / `ref.redo` (`package:orvo/history.dart`), for any states |
| **riverpod:** a `ChangeNotifier` written for GoRouter's `refreshListenable` | `ref.listenable(def)` |
| **bloc:** `BlocObserver` | a `GraphObserver` passed to `OrvoScope(observer: ...)`; events carry the cause of each change |
| **bloc:** `blocTest` | `testContainer()`, `record()`, `FakeClock`, `settle()` |

## Things that work differently

- **One reading rule.** `ref.watch` tracks during build, layout and paint, and only reads in event handlers. There is no separate `listen` in widgets; use `container.listen` or an action.
- **Lifecycle is built in.** Save state in a `LifecycleTransition.hidden` hook; it fires on every platform. Do not rely on `paused` or `detached` (they never arrive on desktop, nor on the web except when the last view of a multi-view app is removed).
- **Equality.** Values change when `==` says so. Lists, maps and sets compare by identity, so write a new list to change one, or pass `equals:` to `state(...)`.
- **No code generation** and no annotations.

An agent skill with these rules ships with the package: run `dart run skills@ get` and look for `orvo-migrate`.

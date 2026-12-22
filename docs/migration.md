# Migrating to orvo

orvo has no runtime bridge to other libraries (ADR-0014). You can migrate one feature at a time: an `OrvoScope` can sit next to a `ProviderScope`, a `MultiProvider` or a `BlocProvider`, and the libraries do not interfere.

## Concept map

| You use | In orvo |
|---|---|
| **provider:** `ChangeNotifierProvider` + `ChangeNotifier` | `state(...)` for each piece of data, `derived(...)` for computed values, actions for methods with side effects |
| **provider:** `context.watch<T>()` | `ref.watch(def)` in an `OrvoWidget` or `OrvoBuilder` (no `BuildContext` needed, also in dialogs and new routes) |
| **provider:** `context.read<T>()` | `ref.read(def)` |
| **provider:** `Selector` / `context.select` | `ref.watch(def.select((v) => v.part))`, or a `derived` value; widgets rebuild only when the result changes |
| **riverpod:** `ProviderScope` | `OrvoScope` |
| **riverpod:** `StateProvider` / `NotifierProvider` (synchronous state) | `state((ref) => initial)`; write with `ref.set(def.to(value))` / `ref.update(def, (old) => new)` |
| **riverpod:** `Provider((ref) => ...)` | `derived((ref) => ...)` |
| **riverpod:** `FutureProvider` / `AsyncNotifier` build | `query((ref) async => ...)` for a request (it retries, as riverpod 3 does), `asyncDerived((ref) async => ...)` for other async work (it never retries); same `AsyncValue` idea (`AsyncData`, `AsyncLoading`, `AsyncError`, plus `AsyncIdle`). See [Same name, different behaviour](#same-name-different-behaviour) |
| **riverpod:** `.family` (`FutureProvider.family`, ...) | `family((K key) => definition)`; call it with the key: `ref.watch(story(id))` |
| **riverpod:** `autoDispose` | automatic: keyed definitions are released when nothing watches them, and every `query` after its `cacheTime` (5 minutes by default). `query(cacheTime: Duration.zero)` releases at once, like `autoDispose`; `query(keepAlive: true, staleTime: ...)` is a `FutureProvider` without `autoDispose` |
| **riverpod:** `ref.watch(provider.future)` | `await ref.watch(def.future)` |
| **riverpod:** `StreamProvider` | `stream((ref) => aStream)`: subscribed while watched, the last value kept |
| **riverpod:** `ref.watch(p.select((v) => v.id))` | `ref.watch(def.select((v) => v.id))` |
| **riverpod:** `ref.refresh(provider.future)` | `ref.refresh(asyncDef)`: reloads now, keeps the previous data while loading, and completes with the new value; never throws |
| **riverpod:** `ref.invalidate(provider)` | `ref.invalidate(asyncDef)` for async definitions and families: stale now, reloaded when watched |
| **riverpod:** `ConsumerWidget` / `Consumer` | `OrvoWidget` / `OrvoBuilder` |
| **riverpod:** `ConsumerStatefulWidget` / `ConsumerState` | `OrvoStatefulWidget` / `OrvoState`; `ref` works from `initState` |
| **riverpod:** `ref.listen` in a widget | `ref.listen` in `build`, or in `initState` of an `OrvoState`; it stops when the widget is disposed |
| **riverpod:** `ref.onDispose` | `ref.onDispose` in `state`, `derived`, async work, actions and widgets |
| **riverpod:** `ProviderContainer` in tests | `testContainer()` from `package:orvo/testing.dart` |
| **riverpod:** `overrideWith` / `overrideWithValue` | the same names on orvo definitions |
| **riverpod:** nested `ProviderScope(overrides:)` with `dependencies: [...]` | a nested `OrvoScope(overrides:)`; drop the `dependencies` lists: what reads an override is computed per scope automatically (ADR-0031) |
| **provider:** a `Provider.value` per list item | a nested `OrvoScope` per item overriding a definition with `overrideWithValue(item)` |
| **riverpod:** experimental mutations | `action(...)` with a concurrency policy; `ref.attempt` for the outcome, `ref.reset` to clear it |
| **bloc:** `Cubit` state + methods | `state(...)` + actions |
| **bloc:** `Bloc` events + `on<Event>` handlers | one action per event type |
| **bloc:** `droppable()` / `restartable()` / `sequential()` (bloc_concurrency) | `Concurrency.drop` / `Concurrency.restart` / `Concurrency.queue`; plus `Concurrency.debounce` |
| **bloc:** `emit.isDone` checks after `await` | `ref.cancelSignal.isCancelled`, or `ref.cancelSignal.onCancel(...)` to abort I/O immediately |
| **bloc:** `BlocBuilder` / `BlocSelector` | `OrvoBuilder` with `ref.watch(def.select(...))` or a `derived` value |
| **replay_bloc:** `ReplayCubit` / `undo()` / `redo()` | `history([states])` with `ref.undo` / `ref.redo` (`package:orvo/history.dart`), for any states |
| **riverpod:** a `ChangeNotifier` written for GoRouter's `refreshListenable` | `ref.listenable(def)` |
| **bloc:** `BlocObserver` | a `GraphObserver` passed to `OrvoScope(observer: ...)`; events carry the cause of each change; `onError` is `ComputationFailed` |
| **riverpod:** `ProviderObserver` | a `GraphObserver` passed to `OrvoScope(observer: ...)`; `providerDidFail` is `ComputationFailed`, also for failed loads and actions |
| **bloc:** `blocTest` | `testContainer()`, `record()`, `FakeClock`, `settle()` |

## Same name, different behaviour

These mappings compile and look right, but do not behave the same. Each riverpod claim links to riverpod 3.5.0's source.

- **Retry.** Riverpod 3 retries a failed provider by default, up to 10 times with a growing delay ([`riverpod@3.5.0:lib/src/core/provider_container.dart:1057-1070`](https://github.com/rrousselGit/riverpod/blob/riverpod-v3.5.0/packages/riverpod/lib/src/core/provider_container.dart#L1057-L1070), used by every provider in [`riverpod@3.5.0:lib/src/core/element.dart:819`](https://github.com/rrousselGit/riverpod/blob/riverpod-v3.5.0/packages/riverpod/lib/src/core/element.dart#L819)). In orvo only `query` and the first page of `paged` retry, up to 3 times by default. `asyncDerived` never retries, even with a container `retry` policy. Move a `FutureProvider` that makes a request to `query`.
- **A `FutureProvider` without `autoDispose`.** It loads once and keeps its value: riverpod disposes only `autoDispose` providers ([`riverpod@3.5.0:lib/src/core/element.dart:1282-1290`](https://github.com/rrousselGit/riverpod/blob/riverpod-v3.5.0/packages/riverpod/lib/src/core/element.dart#L1282-L1290)). `query(keepAlive: true)` keeps its data, but with the default `staleTime` of zero it loads again each time it is watched after nothing watched it. Add a long `staleTime` to keep the behaviour:

  ```dart
  final config = query(
    (ref) => ref.watch(api).config(),
    keepAlive: true,
    staleTime: const Duration(days: 365),
  );
  ```

- **`autoDispose`.** Riverpod disposes an unlistened `autoDispose` provider in its next scheduler task ([`riverpod@3.5.0:lib/src/core/element.dart:1282-1290`](https://github.com/rrousselGit/riverpod/blob/riverpod-v3.5.0/packages/riverpod/lib/src/core/element.dart#L1282-L1290), [`riverpod@3.5.0:lib/src/core/scheduler.dart:213-225`](https://github.com/rrousselGit/riverpod/blob/riverpod-v3.5.0/packages/riverpod/lib/src/core/scheduler.dart#L213-L225)), so the next visit starts from loading. A `query` keeps its data for 5 minutes. The equivalent is `query(cacheTime: Duration.zero)`. A keyed `asyncDerived` or `stream` is already released at once; a `paged` list keeps its pages for `cacheTime` too, so use `paged(cacheTime: Duration.zero)` there.
- **`invalidate` on a watched value.** Riverpod keeps an `AsyncData` with `isLoading == true` while it reloads ([`riverpod@3.5.0:lib/src/core/async_value.dart:784-800`](https://github.com/rrousselGit/riverpod/blob/riverpod-v3.5.0/packages/riverpod/lib/src/core/async_value.dart#L784-L800)). orvo's value becomes `AsyncLoading` with `previous`, so a `switch` whose `AsyncLoading()` arm shows a spinner shows it on every refresh. Match `AsyncLoading(refetch: true)` to keep the data on screen for a reload of the same inputs; `refetch` is false when what the value watched changed (`AsyncError.refetch` says the same about a failed load).
- **Data that belongs to an account.** Both libraries keep the previous data while a new input loads. For "whose data is this" (an account, a user id), make the definition with `keepPrevious: false`: a change of what it watched drops the old data at once, also when the new load fails.
- **`ProviderObserver`.** Use a `GraphObserver`. `providerDidFail` is `ComputationFailed`: orvo sends it for derived computations, failed loads (`query`, `asyncDerived`, `stream`, `paged`), failed `loadMore` pages and actions that fail. A failed query load that will be retried has `willRetry: true`, so a crash reporter can wait for the last attempt:

  ```dart
  final class CrashReporter implements GraphObserver {
    @override
    void onEvent(GraphEvent event) {
      if (event case ComputationFailed(
        :final error,
        :final stackTrace,
        willRetry: false,
      )) {
        crashlytics.recordError(error, stackTrace);
      }
    }
  }

  OrvoScope(observer: CrashReporter(), child: const App());
  ```

- **`persisted` over settings the app already stored.** `persisted` writes its own versioned format, so pointing it at a key the app wrote with `shared_preferences` does not read the old value. Give it a new key and read the old one as the initial value. A change is saved after a debounce and the save can fail, so do not delete the old key when the setting changes; delete it in a later release, once the new key is stored (`prefs.containsKey('settings.darkMode')`):

  ```dart
  final darkMode = persisted(
    // Used until a value is stored under the new key.
    (ref) => ref.read(prefs).getBool('dark_mode') ?? false,
    key: 'settings.darkMode',
    codec: PersistCodec(
      encode: (bool v) => '$v',
      decode: (text) => text == 'true',
    ),
  );
  ```

- **Both packages in one file.** `Ref`, `AsyncValue`, `AsyncData`, `AsyncLoading`, `AsyncError`, `Override` and `Family` exist in both. A file that needs both during the move imports one with a prefix or `hide`s the shared names:

  ```dart
  import 'package:flutter_riverpod/flutter_riverpod.dart';
  import 'package:orvo/orvo.dart' as orvo;
  ```

## Things that work differently

- **One reading rule.** `ref.watch` tracks during build, layout and paint, and only reads in event handlers. To react to a change (navigate, show a snackbar), use `ref.listen` in the widget ([Widgets](../packages/orvo/doc/guide/14-widgets.md)).
- **A reload keeps its data.** A refresh, a refetch when the app comes back, or a new dependency is `AsyncLoading` with the previous data. A `switch` that shows the list only for `AsyncData` shows a spinner on every background refetch: match `AsyncValue(hasValue: true, :final requireValue)` first ([Async data](../packages/orvo/doc/guide/02-async.md#4-reloading-without-a-spinner)).
- **Actions keep their last outcome.** An action's state is shared and outlives the screen that ran it; call `ref.reset(action)` when a screen that shows it opens.
- **Write the type in a cycle.** Definitions whose initializers refer to each other (a client whose interceptor runs an action that reads the client) need one explicit type, or Dart reports `top_level_cycle`.
- **Lifecycle is built in.** Save state in a `LifecycleTransition.hidden` hook; it fires on every platform. Do not rely on `paused` or `detached` (they never arrive on desktop, nor on the web except when the last view of a multi-view app is removed).
- **Equality.** Values change when `==` says so. Lists, maps and sets compare by identity, so write a new list to change one, or pass `equals:` to `state(...)`.
- **No code generation** and no annotations.

An agent skill with these rules ships with the package: run `dart run skills@ get` and look for `orvo-migrate`.

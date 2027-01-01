## Unreleased

Found by building a shop against a slow store.

- **Fix:** `ref.update` on a `persisted` state before an asynchronous store (secure storage, a file) has answered no longer loses the saved value. The update runs again on the saved value when it arrives, and nothing is saved until then. Before, adding an item in the first moment replaced a saved cart with that one item, also in the store. `ref.set` still wins over the saved value. Issue #133 ([ADR-0028](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0028-kalicilik.md)).
- **Fix:** a `persisted` state opened again while its last save still runs (a keyed state whose screen is closed and opened at once) no longer restores the value from before that save, over a store or codec that is asynchronous. Issue #135.

## 1.14.0

- `action(..., concurrencyKey: (item) => item.id)` applies the concurrency policy per key instead of to all calls together: two likes in a list are sent at the same time, two taps on one like in order. Issue #113 ([ADR-0053](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0053-anahtar-basina-eszamanlilik.md)).
- `action.queued(changes: (id) => [story(id).change(...)])`: what a call in an `offlineQueue` changes on screen shows while the call is queued, also on screens opened later and after a restart. It is undone if the call is discarded, and stays until the reload's data arrives if it succeeds. Issue #107 ([ADR-0054](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0054-kuyruktaki-cagrinin-degisikligi.md)).
- **Fix:** an `offlineQueue` on a store that reads asynchronously (secure storage, a file) no longer loses the calls an earlier session stored. They were not sent, and a call queued before the store had answered replaced them. Now no call runs until the stored ones are read, and new calls run after them. Issue #119 ([ADR-0030](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0030-offline-kuyruk.md)).
- **Fix:** an `offlineQueue` no longer writes over stored calls it could not read (a locked keychain, an I/O error, a stored list that cannot be decoded). Before, the next queued call replaced them. Reading is retried with the queue's `retry`; when that gives up, the queue stops with `status.isBlocked` and a `PersistError` in `status.lastError`, and reads again on `ref.retryQueue` or when the app is visible again. `ref.discardHead` gives the unread calls up. Until the calls are read, no call runs and the future of `ref.enqueue` waits. Issue #124 ([ADR-0030](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0030-offline-kuyruk.md)).
- **Fix:** queued calls keep the order of `ref.enqueue` when a codec encodes asynchronously. `ref.enqueue` fails with a `DisposedNodeError` instead of completing when the container is disposed before the call is queued. Its future now completes when the store has saved the call, not when saving starts. Issue #120.

## 1.13.0

- `query(refetchIntervalFor: (value) => ...)` chooses the polling interval from the data; null stops the polling, for a job or payment whose result is final. Issue #86 ([ADR-0051](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0051-degere-bagli-polling.md)).
- **Fix:** with `keepPrevious: false`, a widget that mounts, or is shown again, after the input changed while nothing on screen watched the value no longer builds once with the old input's data. The value is `AsyncIdle` until its load starts. Issue #85 ([ADR-0049](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0049-keepprevious.md)).

## 1.12.0

From preparing the move of a Riverpod 3 app (issues #75 to #79).

- **Fix:** a `GraphObserver` now hears about failed async work. A failed load of a `query`, `asyncDerived`, `stream` or `paged` list, a failed next page and a failed action each send `ComputationFailed`, like a failed `derived` value. New fields: `source` (`FailureSource.computation`, `load`, `page`, `action`), `willRetry` (a query load that will be retried) and `retryCount`. Cancelled and replaced runs are not reported. Observers that count `ComputationFailed` now see more events. Issue #75 ([ADR-0047](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0047-async-hatalar-gozlemcide.md)).
- `ref.setData(def, update)` (`package:orvo/query.dart`) puts a write's answer into an async definition's data without reloading it; a `paged` list keeps its pages. `optimistic(..., reload: false)` and `optimisticAll(..., reload: false)` keep a confirmed change instead of reloading. Issue #76 ([ADR-0048](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0048-setdata-ve-reload-false.md)).
- `keepPrevious: false` on `query`, `asyncDerived` and `paged`: a change of what it watched drops the old data at once, for data that belongs to an account. `AsyncError.refetch` tells a failed reload of the same inputs from a failed load for new ones. Issue #77 ([ADR-0049](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0049-keepprevious.md)).
- `paged(retry:, cacheTime:, keepAlive:)`: the first page is retried like a query, with the container's `retry` policy by default. Issue #78 ([ADR-0050](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0050-paged-retry-ve-birakma.md)).
- **Behavior change:** a `paged` list that nothing watches is released after its `cacheTime` (the container's `QueryDefaults.cacheTime`, 5 minutes by default). Before, a list outside a `family` was never released and one in a `family` was released at once. `keepAlive: true` keeps the old behavior for the first. A failed first page is now retried; tests that expect an error at once use `testContainer(retry: RetryPolicy.none)`.
- Migration guide: "Same name, different behaviour" lists the riverpod mappings that compile but behave differently (retry, `autoDispose`, `invalidate`, `ProviderObserver`, existing settings, both packages in one file). Issue #79.
- Docs: the skills list orvo_lint 1.4's rules.

## 1.11.0

An async value nothing watches is stale until it is read or watched again, not run at once and not read old (issues #68, #69).

- **Behavior change:** an async value that nothing on screen watches no longer runs when something it watches changes; like a `derived`, it is marked stale, and its next read or watch runs it once. In a chain, the upstream value may still run once on the first change. Issue #69 ([ADR-0046](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0046-izlenmeyen-async-bayatlar.md)).
- **Fix:** a read after `invalidate` of a value nothing watches sees the new load. `read(def.future)` completes with the new result, for an `asyncDerived` too, not only a `query`; `read(def)` is `AsyncLoading` with the previous data. An action that reads a value another action invalidated no longer gets the data from before the write. Issue #68.
- **Fix:** an `asyncDerived` invalidated while nothing watched it now reloads when it is watched again, as documented.
- **Fix:** a query (or another stale async value) that a derived value starts watching during its computation no longer throws OV003 (`WriteDuringComputeError`); its reload starts right after the computation.
- **Fix:** a widget that starts watching a query invalidated while nothing watched it now shows the new load. The load started during the widget's own build, and the rebuild for its result was dropped.
- Code that reads an unwatched value, changes one of its inputs and waits for the result to arrive by itself now gets it on the next read; to see changes as a screen does (for example in a test), use `container.listen`.

## 1.10.0

A query watched only by hidden tabs or routes no longer goes to the network (issue #63).

- **Behavior change:** a widget in a hidden subtree (`TickerMode` off: a route under the top one, a go_router `StatefulShellRoute.indexedStack` branch that is not shown) no longer makes its query go to the network. A query that only hidden widgets watch keeps its data and is not released, but `invalidate`, `refetchOnVisible`, `refetchOnReconnect` and polling skip it; an `invalidate` while hidden loads it once when one of its widgets is shown again. `ref.listen` is not paused. Issue #63 ([ADR-0045](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0045-gizli-widget-tetiklemez.md)).
- Guide: hidden tabs and routes, in the query guide.

## 1.9.0

Small things from moving a 25-screen app to 1.8 (issues #55 to #58).

- `ref.attemptTrigger(task)`: `ref.attempt` for an action without an argument ([ADR-0037](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0037-action-ve-ref-ergonomisi.md)).
- **Behavior change:** after an `OrvoState` is disposed, `ref.watch` and `ref.listen` throw a `StateError`. Before, `listen` subscribed and was never cancelled, and `watch` only read. `ref.read`, writes, `ref.run` and `ref.container` keep working there, for an async teardown or a post-frame callback; this is now documented and tested ([ADR-0038](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0038-stateful-widget-ve-listen.md)).
- `select`: the docs now recommend a top-level or static selector, or a tear-off. A selection is keyed by its selector function, so a function literal in a `derived`, a query or a `build` made a new selection on every rerun ([ADR-0043](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0043-select.md)).
- Guides:
  - An `AsyncError` that kept data has a value too: match `AsyncError()` before `AsyncValue(hasValue: true, ...)` when a failed reload should show its error.
  - Roll back an optimistic UI change on `ActionSkipped` as on `ActionFailed`.
  - Work after `dispose` in an `OrvoState`.
  - The Dio recipe has a one-expression `cancelTokenFor(ref.cancelSignal)` helper; pull to refresh warns about `() async => ref.invalidate(def)`.

## 1.8.0

- `QueryDefaults`: `OrvoScope(queryDefaults:)` / `OrvoContainer(queryDefaults:)` set `staleTime`, `cacheTime`, `refetchOnVisible` and `refetchOnReconnect` for every query that does not set its own. `invalidate(restartLoading: false)` lets a load in flight count as the reload ([ADR-0044](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0044-query-varsayilanlari.md)).
- Guides: data a push channel refreshes, and "Why did my query reload?" with an observer that prints the cause of every load.
- `stream((ref) => aStream)`: an async value fed by a `Stream`, subscribed while watched, keeping the last value when nobody watches; `overrideWithStream` for tests ([ADR-0042](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0042-stream.md)).
- `def.select((v) => v.part)`: watch one part of a value; watchers rerun only when the part changes ([ADR-0043](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0043-select.md)).

## 1.7.0

What a 25-screen app built on orvo needed (issues #32 to #47).

- **Widgets** ([ADR-0038](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0038-stateful-widget-ve-listen.md)):
  - `OrvoStatefulWidget` and `OrvoState`: a `State` with a `ref`, usable from `initState`.
  - `ref.listen` in widgets: in `build` it keeps one subscription while the call is made and calls the latest callback; in `initState` it lasts until the widget is disposed. Elsewhere it is `container.listen`.
  - `OrvoScope(onCreate:)`: start-up work on the scope's container before anything below builds.
- **`ref.onDispose`** in `state`, `derived`, async work, actions and widgets, and a public `container.isDisposed` ([ADR-0039](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0039-ondispose.md)).
- **Actions** ([ADR-0037](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0037-action-ve-ref-ergonomisi.md)):
  - `ref.attempt(action, arg)`: `ActionDone`, `ActionFailed` or `ActionSkipped` (dropped, superseded, debounced, disposed). Never throws.
  - `task((ref) async {...})` and `ref.trigger(def)`: actions without an argument.
  - `ref.reset(action)`: back to `AsyncIdle`; a run in progress no longer lands in the state.
- **Async** ([ADR-0037](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0037-action-ve-ref-ergonomisi.md), [ADR-0041](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0041-query-birakma-ve-refetch.md)):
  - `ref.refresh(def)` on every ref; `OrvoContainer.refresh` now returns a `Future<AsyncValue<T>>` that completes when the load settles, and never throws.
  - `invalidate` takes only async definitions and families (`Invalidatable`): passing a `state` or `derived` no longer compiles. It comes with `package:orvo/orvo.dart`; `query.dart` is no longer needed for it.
  - `AsyncLoading.refetch`: a reload of the same inputs, as opposed to a load for new ones.
  - `AsyncValue.requireValue`, for `AsyncValue(hasValue: true, :final requireValue)`.
- **Behavior change: a `query` that nothing watches is released after its `cacheTime`** (5 minutes by default), in a `family` or not. Before, only keyed queries were; `cacheTime` was ignored on the others. The next watcher loads it again. Add `keepAlive: true` to keep one for the container's life ([ADR-0041](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0041-query-birakma-ve-refetch.md)).
- **Persistence** ([ADR-0040](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0040-persist-silme-ve-onyukleme.md)):
  - `PreloadedPersistStore`: read the keys of an asynchronous store before `runApp`, so saved values are there in the first frame.
  - `persisted(deleteWhenInitial: true)` and `DeletablePersistStore`: writing the initial value removes the key.
- The published pubspec no longer carries the repository's `resolution: workspace`.
- Guides: a new [Widgets](doc/guide/14-widgets.md) guide; actions (`attempt`, `task`, `reset`, `ActionRef` in helpers, UI steps in an action), reloading without a spinner, `refresh` or `invalidate`, preloading, and migration notes for riverpod users.

## 1.6.0

- [`orvo_lint`](https://pub.dev/packages/orvo_lint) 1.0.0, a separate analyzer plugin: warnings for `ref.watch` in event handlers, definitions created in `build`, and a call that takes a `CancelSignal` without `ref.cancelSignal`; quick fixes for the first and the last; an assist that converts a `StatelessWidget` or riverpod `ConsumerWidget` to an `OrvoWidget`.
- Benchmarks: a whole real-app feature (search with abort, infinite scroll, optimistic like, offline likes, restore after process death) written with orvo, riverpod and bloc, checked by one behavior test.

## 1.5.0

- DevTools, in the **orvo** tab:
  - **History:** every state write; click one to take the app back to that moment, then **Back to now** (time travel, [ADR-0032](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0032-zamanda-gezinme-ve-history.md)).
  - **Queries:** every query, paged list and async value with its freshness and remaining cache time; invalidate, refetch, and inject a failure, a delay or a lost connection; offline queues with retry and discard ([ADR-0033](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0033-query-inspector.md)).
  - **Why it rebuilt:** a widget's last rebuild followed back to the write that caused it; **Performance:** the most expensive computations and the most rebuilt widgets ([ADR-0035](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0035-neden-yeniden-cizildi-ve-performans.md)).
- `history` (`package:orvo/history.dart`): undo and redo for any states. Changes in one event are one step ([ADR-0032](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0032-zamanda-gezinme-ve-history.md)).
- `ref.optimisticAll` (`package:orvo/query.dart`): one optimistic transaction over several targets, undone together if the request fails. `def.change`, `family.changeEach`, and `PagedList.withItems` for a row of a paged list ([ADR-0034](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0034-cok-hedefli-optimistic.md)).
- `ref.listenable(def)`: a definition as a `ValueListenable`, for GoRouter's `refreshListenable` and any Flutter API that takes a `Listenable`. Recipes for GoRouter, Dio and `http` ([ADR-0036](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0036-listenable-ve-entegrasyonlar.md)).
- `NodeSnapshot.runs`: computations, effect runs and widget builds.
- For AI coding agents: `llms.txt` and `llms-full.txt` (the whole documentation in one file) at the repository root, and a step-by-step migration procedure in the `orvo-migrate` skill.

## 1.4.0

- Subtree scopes: an `OrvoScope` inside another one replaces definitions for the widgets below it (`container.scope(overrides:)` outside widgets).
  - States and actions that are not overridden are shared with the outer scope; an action reads and writes through the scope that ran it.
  - A computed definition (`derived`, `asyncDerived`, `query`, `paged`) is computed by the scope only if it depends on an override, directly or through other definitions; otherwise it is shared, with one request and one cache. Nothing has to be declared, and a definition that starts reading an override later (a branch flips, an `await` returns) moves into the scope before the scope sees a value computed without it.
  - A rebuild with a new `overrideWithValue` value updates the scope (`OrvoContainer.updateOverrides`).
  - Removing a scope releases only what it created.
  - OV010 now means a nested scope set a root-only option (`observer`, `name`, `retry`, `describeValue`, `restorationId`).
  - [ADR-0031](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0031-alt-agac-scope.md)
- Fix: reading an async definition's `.future` for the first time could make a scheduled async node that reads the same future fail with a false cycle error (OV001). It needed effects to be deferred, as the frame scheduler does in Flutter apps.

## 1.3.0

- `offlineQueue` (`package:orvo/persist.dart`): calls made while offline are stored and replayed in order when the device is online, also after a restart.
  - `ref.enqueue` stores a call; calls run one at a time, in order.
  - A failure while offline waits for the connection. A failure while online is retried, and when the retry policy gives up the queue stops (`ref.retryQueue`, `ref.discardHead`).
  - Delivery is at least once.
  - [ADR-0030](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0030-offline-kuyruk.md)
- `restorable` (`package:orvo/restore.dart`) with `OrvoScope(restorationId:)`: a state that comes back after Android or iOS killed the app in the background.
  - It is restored before the first frame.
  - It is kept in Flutter's restoration data, written as soon as it changes.
  - Versions and migrations work as for `persisted`.
  - On the web and desktop it starts from its initial value, without an error.
  - Debug builds warn when one value is over 50 KB.
  - [ADR-0029](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0029-surec-olumunden-sonra-geri-yukleme.md)

## 1.2.0

- `paged` (`package:orvo/collection.dart`): a list loaded page by page.
  - `ref.loadMore` loads the next page, and is safe to call on every scroll event.
  - A failed page keeps the list on screen with `loadMoreError`.
  - The list starts again from the first page when its inputs change or on `refresh`; the old pages stay on screen until then.
  - It is an `AsyncDerivedDef`, so `family`, overrides and DevTools work unchanged.
  - [ADR-0026](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0026-sayfali-liste.md)
- `ref.optimistic(target, update, request)` (`package:orvo/query.dart`): shows a change to server data before the server confirms it.
  - The change is a layer on top of the server's data: a failure undoes only its own change, and data arriving meanwhile keeps the change on top.
  - After success the target reloads, and the change stays until the reload arrives.
  - [ADR-0027](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0027-iyimser-guncelleme.md)
- `persisted` (`package:orvo/persist.dart`): a state that is saved and restored.
  - **Saving:** debounced; in order per key; right away when the app is hidden, a keyed state is released or the container is disposed.
  - **Versions:** the stored value carries its version, and `migrate` chains steps from old versions. Text stored without a version header is version 0.
  - **Failures:** a value that cannot be read leaves the initial value and is not overwritten until the value changes. Errors are `PersistError` (OV012).
  - **Storage:** bring your own through `PersistStore`; `MemoryPersistStore` is for tests. Without a store, `MissingPersistStoreError` (OV011).
  - [ADR-0028](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0028-kalicilik.md)
- Fix: reading the `.future` of a query that failed or was invalidated now starts a new load, instead of returning the old error until something watches it. Fresh and stale data is returned as before. Found by orvo news while moving its feed to `paged`.
- Performance (core v3,
  [ADR-0025](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0025-cekirdek-v3-baglanti-nesneleri.md)):
  each dependency is one link object kept in two doubly linked lists
  instead of parallel lists, so dropping a dependency takes constant time.
  Memory per node 481 → 376 bytes, a chain of 1000 131 → 119 ms, creating
  10k sources and 10k derived nodes 1.53 → 1.10 ms (benchmark/RESULTS.md,
  round 7).

## 1.1.0

- `query` (`package:orvo/query.dart`): an async definition with a stale
  time, a cache time for keyed queries, refetch when watched again, when
  the app becomes visible and when the device comes back online
  (`online`), polling that pauses while the app is hidden, retry with
  backoff (`RetryPolicy`) and `ref.invalidate`. A query is an
  `AsyncDerivedDef`: `ref.watch`, `.future`, `family`, overrides and
  DevTools work unchanged
  ([ADR-0023](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0023-query.md)).
- `AsyncLoading` carries `lastError` and `retryCount` while a query retries.
- `OrvoContainer(retry:)`, `OrvoScope(retry:)` and `testContainer(retry:)`:
  the retry policy of queries that do not set their own
  (`RetryPolicy.none` in tests).
- Fix: an async value that re-ran let go of what it had watched after an
  `await` until its new run reached the same point, so keyed nodes read
  that way were released and loaded again. They are now kept until the
  new run settles. In the dogfood app, a pull-to-refresh made 41 requests
  (20 of them cancelled); it now makes 21.
- Performance (core v2,
  [ADR-0024](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0024-cekirdek-v2-hassas-isaretleme.md)):
  every derived node stays linked to what it read, so a write marks only
  what it affects; liveness is counted separately. In the community Dart
  reactivity benchmark (35 tests, now in `orvo_benchmarks/reactivity_suite`),
  the core is 2.47× faster and the public API 2.71× faster than before.
  Re-watching 1000 query keys is 2.3× faster. Costs, measured: a chain of
  1000 is 25% slower and memory per node is 481 bytes instead of 366
  (benchmark/RESULTS.md, round 6).
- `Family.call` returns the definition it built for a recent key (up to
  1024 per family) instead of running the builder on every call.
- Fix: a definition that read itself while its node was being created got
  a second node, orphaned but still running. It is now a `CycleError`
  (OV001), like any other cycle.

## 1.0.1

- Performance: releasing many keyed nodes, or stopping many listeners, at
  once is linear instead of quadratic. 10k keys that share a dependency
  were released in 312 ms, now in 6.4 ms (benchmark/RESULTS.md, round 4).
  Removing an observer swaps instead of shifting the list, nodes with many
  observers keep an index of positions, `container.listen` keeps its
  listeners in a set, and keys released together unsubscribe in one pass.
- Benchmarks: a chart and a summary of the latest results in the README,
  and a benchmark page with every table, the method and how to reproduce
  it (`benchmark/README.md`); MobX 2.7.0 added to the comparison.

## 1.0.0

The first stable release. The public API is frozen: 1.x only adds to it
([ADR-0022](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0022-1.0-api-dondurma.md)).

**Definitions**
- `state`, `derived`, `asyncDerived`, `action` and `family`, read with one
  rule: `ref.watch` depends, `ref.read` does not. Writes are
  `ref.set(def.to(value))`, checked against the type at compile time.
- Glitch-free, lazy, push-pull updates: each affected value recomputes once
  per change, from consistent inputs, and only when read; cycles are
  reported (OV001).

**Async**
- `asyncDerived` with a sealed `AsyncValue` (idle, loading, data, error);
  loading and error keep the previous data.
- Only the latest run lands; superseded runs get a `CancelSignal`
  (`isCancelled`, `onCancel`, `whenCancelled`).
- `def.future` awaits an async value from another one or from a callback,
  and always completes; record `.wait` combines several.
- Reads are never stale, also right after a change in Flutter apps.

**Actions**
- Concurrency policies: `concurrent`, `drop`, `restart`, `queue`,
  `debounce`. `ref.run` never throws; `ref.runOrThrow` reports errors and
  why a call did not run (`ActionCancelled`, OV008).

**Data per key**
- `family((K key) => definition)`: one node per key; keys nothing watches
  are released after the current event and their work is cancelled.

**Flutter**
- `OrvoScope`, `OrvoWidget`, `OrvoBuilder`; frame-aware scheduling, so a
  write during build never calls `setState` during build; only widgets that
  read a changed value rebuild; `TickerMode` mutes hidden subtrees.
- One `OrvoScope` per app; a nested one is OV010. `OrvoScope.withContainer`
  for an isolated container.

**Lifecycle**
- Normalized across Android, iOS, the web, macOS, Windows and Linux:
  `appLifecycle` to watch, and hooks for `hidden`, `visible`, `suspended`
  and `resumedFromSuspension`. Save on `hidden`, the signal every platform
  delivers.

**Visibility**
- DevTools extension: live dependency graph with widget watchers, values
  and freshness, an event timeline with cause chains that follow async
  results back to the change that started them. Debug builds only.
- Observer API with causes; values are type-only by default and `sensitive`
  nodes are always redacted; `container.inspect()` snapshots the graph.
- Stable error codes OV001–OV010, each with a reference page.

**Testing**
- `package:orvo/testing.dart`, without a `flutter_test` dependency:
  `testContainer`, `record`, `settle`, `FakeClock`, `EventRecorder`, and
  the lifecycle sequence of each platform.

**Platforms**
- Android, iOS, web (JS and Wasm), macOS, Windows and Linux; no
  unconditional `dart:io` or `dart:isolate`. End-to-end tests run on all of
  them in CI.

## 0.0.1-dev

- Repository skeleton. No public API.

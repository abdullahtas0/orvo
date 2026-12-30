# Server data with `query`

Most of what an app shows comes from a server. `asyncDerived` already loads it, cancels it, shares it and keeps the old data on screen while it reloads. A server adds questions `asyncDerived` does not answer: how old may the data be before it is fetched again, what happens when the user comes back to the app, or comes back online, how often to try again after a failure, and what to reload after a write. `query` answers them.

```dart
import 'package:orvo/query.dart';
```

```dart
final todos = query(
  (ref) => ref.watch(todoApi).todos(cancel: ref.cancelSignal),
  staleTime: const Duration(minutes: 1),
  name: 'todos',
);
```

A query is an ordinary async definition (`AsyncDerivedDef`). Watch it, await `todos.future`, refresh it, put it in a `family`, override it in tests, see it in DevTools. Nothing else in your code changes ([ADR-0023](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0023-query.md)).

## Fresh and stale

Data is **fresh** for `staleTime` after it loaded (the container's clock, so tests can move it), then **stale**. Stale data stays on screen; it is reloaded in the background when one of these happens while the query is on screen:

| Trigger | Option | Default |
|---|---|---|
| it is watched again after nothing watched it | always | |
| it is read after `invalidate` while nothing watched it | always | |
| the app becomes visible | `refetchOnVisible` | on |
| the device comes back online | `refetchOnReconnect` | on |
| a timer, while the app is visible | `refetchInterval`, `refetchIntervalFor` | off |

Fresh data never goes to the network on any trigger ([INV-36](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)). A query that nothing watches never goes to the network on any trigger, or when something it watches changes, until it is read or watched again ([INV-67](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)), and polling stops while the app is hidden ([INV-37](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)).

The default `staleTime` is zero: data is stale at once, but it is still only reloaded on a trigger. Set it to how long your data stays true.

A change in what the query watches is not a trigger, it is a different query: if `todo` watches the signed-in user and the user changes, it loads again at once if it is watched, or on its next read or watch if it is not ([INV-67](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)), because showing the old user's data would be wrong.

## Kept for a while, then released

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

When nothing watches a query, it is kept for `cacheTime` (default 5 minutes), then released: its data goes, and the next watcher loads it again. Open todo 3, go back, open it again within a minute: no spinner, no request. This holds for every query, in a `family` or not, so the data of a screen you left does not stay in memory for the app's life. A query that should live as long as the app (the signed-in user, the settings) says `keepAlive: true`.

If the last watcher leaves while the key is loading, the load is cancelled and the next watcher starts it again, unless someone awaits its `future`. Leaving a page stops its requests.

## Trying again

A failed load is retried, by default up to 3 times, 200 ms, 400 ms, then 800 ms apart (`RetryPolicy.exponential`). While retrying, the value is `AsyncLoading` with the previous data, the last error (`lastError`) and the attempt (`retryCount`), so the screen can say "reconnecting" instead of showing an error that may go away. When the last attempt fails, the value is `AsyncError` ([INV-38](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)).

Programming errors (subclasses of `Error`, such as a `TypeError` in your parsing) are not retried: trying again would fail the same way. A cancelled load is not retried either.

```dart
final serverStatus = query(
  (ref) => ref.watch(todoApi).todos(cancel: ref.cancelSignal),
  refetchInterval: const Duration(seconds: 30), // only while visible
  retry: const RetryPolicy.exponential(maxRetries: 5),
  name: 'serverStatus',
);
```

`RetryPolicy((retryCount, error) => ...)` decides per error: return the wait before the next attempt, or null to stop. `RetryPolicy.none` turns retries off.

## Polling until a result is final

A payment, an identity check or an export job is polled only until it ends. `refetchIntervalFor` chooses the interval from the data, and null stops the polling ([ADR-0051](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0051-degere-bagli-polling.md)):

```dart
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
```

- It is asked again each time the data changes, also by `setData`. An `optimistic` change whose request is still running does not count: it may be undone ([INV-72](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)).
- After a failed load, the data that was kept decides. While there is no data, `refetchInterval` applies; give both to keep polling when the first load fails.
- It stops only the timer. The other triggers and `invalidate` still reload the query.

## After a write: `invalidate`

```dart
final completeTodo = action((ref, int id) async {
  await ref.read(todoApi).complete(id);
  ref.invalidate(todo(id)); // reloads it if it is on screen
  ref.invalidate(todos);
}, name: 'completeTodo');
```

`ref.invalidate(query)` marks a query stale. If it is on screen it reloads now; otherwise on its next watch. `ref.invalidate(todo)`, with the family itself, does that for every key, and keys reloaded together recompute what depends on all of them once.

## Hidden tabs and routes

A widget whose subtree is hidden still watches its query, so the query keeps its data and is not released. What changes is the triggers: a query that only hidden widgets watch does not go to the network on `invalidate`, when the app becomes visible, when the device comes back online, or on a poll. An `invalidate` while it was hidden loads it once when one of its widgets is shown again; showing a tab that nothing invalidated loads nothing ([ADR-0045](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0045-gizli-widget-tetiklemez.md), [INV-66](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)).

"Hidden" means `TickerMode` is off: a route under the top one, or a branch of go_router's `StatefulShellRoute.indexedStack` that is not shown. A plain `IndexedStack` keeps `TickerMode` on for every child; wrap each child in `TickerMode(enabled: i == index, child: ...)` to get the same behavior. A widget that needs fresh data while hidden uses `ref.listen`, which is never paused.

## Showing a write before the server confirms it: `optimistic`

```dart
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
```

`ref.optimistic(target, update, request)` shows `update` applied to the query's data at once and runs `request` ([ADR-0027](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0027-iyimser-guncelleme.md)).

- **A layer, not a snapshot.** The change sits on top of the server's data. Data that arrives while the request runs is shown with the change on top, and other optimistic changes keep theirs. Restoring a snapshot on failure, the usual recipe, would erase them ([INV-44](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)).
- **Failure:** only this change is undone, and the error is rethrown, so in an action it lands in the action's state.
- **Success:** the query is invalidated and reloads if it is watched. The change stays until that reload's data arrives, so the old value never flashes back.
- **Write the change so that applying it twice is harmless** ("mark done", "add if missing"). The server may already have the change when a reload arrives, while the change is still shown on top.

It takes async definitions only. A plain `state` has no server copy to reconcile with; the [recipe](08-recipes.md#optimistic-updates) covers it.

When the change is exactly what the server does, a reload after success is a request for data the app already has, and on a `paged` list it starts again from the first page. `reload: false` makes the change part of the data instead ([ADR-0048](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0048-setdata-ve-reload-false.md)):

```dart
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
```

## Putting a write's answer in: `setData`

Many writes answer with the changed object. `ref.setData(def, update)` puts it into the data without a reload:

```dart
final rename = action((ref, (int, String) change) async {
  final (id, title) = change;
  // The server answers with the changed todo: put it in, no reload.
  final saved = await ref.read(todoWriteApi).rename(id, title);
  ref.setData(todos, (list) => [for (final t in list) t.id == id ? saved : t]);
}, name: 'rename');
```

- With data, the new data counts as just loaded: the query is fresh for its `staleTime` again, and a `paged` list keeps its pages.
- A load in flight when you call it may return data from before the write, so the change is applied on top of that load's result too. It goes when data from a load started later arrives.
- After an error, the data the error kept is updated. Without data (the first load is still running, or failed) it does nothing and returns false. It never creates a definition nothing has read ([INV-69](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)).

### Several places at once: `optimisticAll`

A real "mark done" changes the list, the detail of that todo, and a counter. `ref.optimisticAll` does it in one transaction: one request, every change shown at once, all undone together if it fails ([ADR-0034](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0034-cok-hedefli-optimistic.md)).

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

- `def.change(update)` changes one async definition; `family.changeEach(update)` changes every member of a family that has a node, so an item cached under several keys changes everywhere.
- On a `paged` list, `page.withItems(...)` changes rows and keeps the pages, the cursor and the loading state.
- Each change follows the rules above: a layer on top of the server's data, kept until the reload after success arrives ([INV-55](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)). `optimisticAll(..., reload: false)` keeps them without a reload.

## Online and offline

orvo does not depend on a connectivity plugin. It has a definition, `online`, that starts as true; feed it from the plugin you use:

```dart
/// Feed `online` from any connectivity source, for example the
/// connectivity_plus plugin's stream. Stale queries that are on screen
/// reload when it turns true.
void bindConnectivity(OrvoContainer container, Stream<bool> isOnline) {
  isOnline.listen((value) => container.set(online.to(value)));
}
```

When `online` turns from false to true, stale queries that are on screen reload.

## Data a push channel refreshes

If the app refreshes data itself from a push, server-sent-events or WebSocket channel (for example on every reconnect, so it misses nothing while it was down), the built-in triggers load the same data a second time: the app comes back, `refetchOnVisible` starts a load, and the channel's refresh a moment later starts another. Turn the triggers off for that data, per query, or for every query that does not set its own:

```dart
// Lists are refreshed from a server-sent events line on every reconnect:
// the built-in triggers would load them a second time.
void runLiveApp() => runApp(
  const OrvoScope(
    queryDefaults: QueryDefaults(
      refetchOnVisible: false,
      refetchOnReconnect: false,
    ),
    child: App(),
  ),
);
```

`QueryDefaults` also sets the default `staleTime` and `cacheTime`. A query's own setting always wins.

An `invalidate` while a watched query is loading restarts the load, because the load may have started before what made the data old. When you know it started after (the channel reconnects right after the app came back), the load in flight can count as the reload:

```dart
// Called when the live line (re)connects: a load already in flight started
// after the line went down, so it is the reload.
void onLiveLineConnected(Ref ref) =>
    ref.invalidate(liveBookings, restartLoading: false);
```

To see what made a query load, see [Why did my query reload?](07-devtools.md#why-did-my-query-reload).

## Testing

Tests usually want a failure to show at once. Turn retries off for the whole container; queries that set their own `retry` keep it:

```dart
void retryTests() {
  test('a failure shows at once when retries are off', () async {
    final container = testContainer(
      overrides: [todoApi.overrideWithValue(FailingApi())],
      retry: RetryPolicy.none,
    );
    addTearDown(container.dispose);
    container.listen(todo(1), (_, _) {});
    await settle();
    expect(container.read(todo(1)).error, isA<FormatException>());
  });
}
```

`OrvoScope(retry: RetryPolicy.none, ...)` does the same in widget tests. Freshness follows the container's `clock`, so a `FakeClock` (or `fake_async` with `clock: () => start.add(async.elapsed)`) moves it without waiting.

## Compared with the alternatives

The same six scenarios run against riverpod 3.5.0, cached_query 3.7.1 and fquery_core 3.1.0 ([results, with sources](https://github.com/abdullahtas0/orvo/blob/main/packages/orvo/benchmark/RESULTS.md)):

- riverpod has no stale time ([#1664](https://github.com/rrousselGit/riverpod/issues/1664)) and no reconnect trigger ([#1038](https://github.com/rrousselGit/riverpod/issues/1038)).
- fquery has no visible or reconnect trigger.
- cached_query has both, and keeps retrying after the last listener left.
- cached_query and fquery compute freshness with `DateTime.now()`, so tests cannot move it with a fake clock.

Next: [Recipes](08-recipes.md).

---
name: orvo-async
description: >-
  Use when the user is working with orvo APIs for asynchronous data:
  asyncDerived(), AsyncValue (AsyncIdle, AsyncLoading, AsyncData, AsyncError),
  refresh, cancelling stale requests with CancelSignal, awaiting one async
  node from another with `.future`, and data per key with family().
---

# orvo async data

## Guidelines

- Load data with `asyncDerived((ref) async => ...)`. Values it reads with `ref.watch` before the first `await` are dependencies; when one changes, the load runs again.
- Pass `ref.cancelSignal` to your I/O. When a newer load starts, the older one is cancelled and its result is ignored, so a slow old response never overwrites a newer one.
- Watching an `asyncDerived` gives an `AsyncValue<T>`, a sealed type. Use an exhaustive `switch` over `AsyncData`, `AsyncError`, `AsyncLoading` and `AsyncIdle`.
- A reload (refresh, background refetch, new dependency) is `AsyncLoading` with the previous data. Match `AsyncValue(hasValue: true, :final requireValue)` before the loading arm, or every background refetch shows a spinner. A failed reload is an `AsyncError` that kept data and matches `hasValue: true` too: put `AsyncError()` first when a failed refresh should show its error. `AsyncLoading(refetch: true)` means the same inputs are reloading (keep the old data); `refetch: false` with data means the inputs changed. `AsyncError.refetch` says the same about a failed load.
- Data that belongs to an account or user id: make its `query` / `asyncDerived` / `paged` with `keepPrevious: false`. A change of what it watched then drops the old data at once, also when the new load fails; refreshes keep it.
- `ref.refresh(def)` reloads now, keeps the previous data while loading, and completes with the new value (never throws): `RefreshIndicator(onRefresh: () => ref.refresh(def))`. `ref.invalidate(def)` marks it stale (a watched value reloads at once, an unwatched one on its next read or watch); use it after writes. An action that reads the value after another action invalidated it gets the new load.
- `valueOrNull` is the shortest way to use data in a `derived` value: `ref.watch(user).valueOrNull`.
- Do not start loads from `build` or from `derived`; that is what `asyncDerived` is for.
- To build one async value on another, await it: `final ids = await ref.watch(storyIds.future);`. The dependent reloads when the source reloads, and keeps its previous data meanwhile.
- In a callback, `await ref.read(def.future)` waits for the load in progress.
- An async value nothing watches does not start a new load when what it watches changes, like a `derived`: its next read or watch runs it once (`read(def)` is then `AsyncLoading` with the previous data). A load already in flight or awaited still restarts on a change. In tests, `container.listen(def, ...)` to see it react to changes as a screen would.
- A query that only hidden widgets watch (`TickerMode` off: a route under the top one, a go_router `StatefulShellRoute.indexedStack` branch not shown) is kept but not reloaded by `invalidate`, visible, reconnect or polling; an `invalidate` while hidden loads once when a widget is shown again. Do not hand-cache values to stop watching on hidden tabs. A plain `IndexedStack` needs `TickerMode(enabled: i == index, ...)` around each child. To keep a hidden widget's data fresh, use `ref.listen`.
- To poll until a result is final (a payment, an export job), use `query(..., refetchInterval: const Duration(seconds: 4), refetchIntervalFor: (value) => isFinal(value) ? null : const Duration(seconds: 4))`; null stops the timer, and `refetchInterval` keeps it going while there is no data (the first load failed). Do not add a second query or a listener for it.
- Data the app refreshes itself from a push / SSE / WebSocket channel: turn off `refetchOnVisible` and `refetchOnReconnect` for it, or for all queries with `OrvoScope(queryDefaults: QueryDefaults(...))`, or each load happens twice.
- A `Stream` source (connectivity, push messages, auth state): `stream((ref) => aStream)`. It is subscribed while watched and keeps the last value. Do not subscribe in widgets and copy events into a `state`.
- For data per id, use `family((int id) => asyncDerived(...))` and watch `story(id)`. Each key has its own node, so a screen for one id never shows another id's data. Do not create definitions inside `build`.
- A keyed node is released (and its request cancelled) after the current event when nothing watches it. A key that is only read is released too, so watch keys you want to keep.
- A `query` that nothing watches is released after its `cacheTime` (5 minutes), keyed or not. Use `query(..., keepAlive: true)` for data the whole app keeps (the signed-in user).
- A `paged` list follows the same release rule (`paged(cacheTime:, keepAlive:)`), and its first page is retried like a query (`paged(retry:)`); a failed next page is retried by the next `ref.loadMore`.

## Examples

A user loaded by id, shown with every state handled:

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

Data per key; each story has its own node:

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
- A write that answers with the changed object: `ref.setData(def, (current) => ...)` from `package:orvo/query.dart` puts it in without a reload (a `paged` list keeps its pages). `ref.optimistic(..., reload: false)` keeps a confirmed optimistic change without reloading.
- One tap changing several server values (list, detail, counter): `ref.optimisticAll([todos.change(...), todo.changeEach(...), count.change(...)], () => api.call())` from `package:orvo/query.dart`; all are undone together on failure. Rows of a `paged` list: `page.withItems(...)`.
- A write that must survive being offline: `offlineQueue` from `package:orvo/persist.dart`, with `changes: (id) => [todos.change(...)]` in `action.queued(...)` so its effect shows while it waits, also after a restart. Do not build the target's optimistic data from `status.pending`; a badge that counts the waiting calls is fine. Read the queue's `status` at startup.
- Dio: `ref.cancelSignal.onCancel(token.cancel)`; package:http: `abortTrigger: ref.cancelSignal.whenCancelled`.

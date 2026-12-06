# Recipes

Patterns from real code. Each one is compiled in CI, and most come from [orvo news](https://github.com/abdullahtas0/orvo/tree/main/apps/orvo_news), the Hacker News reader written to put orvo to work.

## Search as you type

{{recipe_search}}

In the text field: `onChanged: (text) => ref.run(typeQuery, text)`. The query is stored once typing pauses, a new query aborts the request in flight, and the previous results stay visible while the next ones load. An empty query sends nothing.

## Infinite scroll

Use `paged` from `package:orvo/collection.dart`: it tracks the next page, whether one is loading, the end of the list and a failed page, and starts over when the list's inputs change. See [Lists that grow with `paged`](10-paged.md); orvo news builds its feed with it.

## Saving settings

Use `persisted` from `package:orvo/persist.dart`. It saves after changes, right away when the app is hidden, and in order, with versions and migrations. See [Saved state with `persisted`](11-persist.md). orvo news stores its bookmarks, read stories and theme with it.

## Optimistic updates

{{recipe_optimistic}}

The count changes at once; if the request fails, it goes back and the error lands in the action's state. Each post has its own count, so a like rebuilds one row.

This is for local state. For server data loaded with `query`, use `ref.optimistic`: it keeps the change as a layer on top of the server's data, so a failure undoes only its own change, and the old value does not flash back after success ([guide](09-query.md#showing-a-write-before-the-server-confirms-it-optimistic)).

## Routing with GoRouter

{{router_auth}}

`ref.listenable(def)` turns any definition into a `ValueListenable`, which GoRouter's `refreshListenable` (and `ValueListenableBuilder`, `AnimatedBuilder`) takes. `redirect` reads the session without a `BuildContext`. Signing out clears the session; queries that read it reload by themselves, and `invalidate` drops what was cached for the old user ([ADR-0036](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0036-listenable-ve-entegrasyonlar.md)).

## Cancelling Dio and http requests

When a query is replaced or nothing watches it any more, its `cancelSignal` fires. Hand it to your HTTP client:

{{cancel_dio}}

{{cancel_http}}

No adapter package needed: `onCancel` and `whenCancelled` are all it takes. Copy `cancelTokenFor` into your app once: it is one expression, so it also fits where a statement cannot go, such as a callback handed to an SDK (`renewToken: () => api.token(cancelToken: cancelTokenFor(ref.cancelSignal))`). orvo_lint names it when a Dio call is missing its token.

## Pull to refresh

`RefreshIndicator` wants a `Future` that ends when the refresh is done: `onRefresh: () => ref.refresh(def)`. `() async => ref.invalidate(def)` ends at once, so the spinner stops before the reload starts (orvo_lint: `orvo_refresh_without_wait`, with a quick fix). `ref.refresh` waits, as in the async guide's `ProfileScreen` ([Async data](02-async.md#3-refreshing-and-waiting-for-it)). It never throws; a failure shows in the value. On desktop and the web, add a refresh button too: a mouse does not drag scroll views by default, so pull to refresh is touch-only.

---

Back to the [README](../../README.md).

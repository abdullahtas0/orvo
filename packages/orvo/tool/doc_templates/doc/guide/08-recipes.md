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

## Pull to refresh

`RefreshIndicator` wants a `Future` that ends when the refresh is done. Refresh, then await the definition's future, as in the async guide's `ProfileScreen` ([Async data](02-async.md#3-refreshing-and-waiting-for-it)). On desktop and the web, add a refresh button too: a mouse does not drag scroll views by default, so pull to refresh is touch-only.

---

Back to the [README](../../README.md).

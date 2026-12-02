# Recipes

Patterns from real code. Each one is compiled in CI, and most come from [orvo news](https://github.com/abdullahtas0/orvo/tree/main/apps/orvo_news), the Hacker News reader written to put orvo to work.

## Search as you type

{{recipe_search}}

In the text field: `onChanged: (text) => ref.run(typeQuery, text)`. The query is stored once typing pauses, a new query aborts the request in flight, and the previous results stay visible while the next ones load. An empty query sends nothing.

## Infinite scroll

{{recipe_pagination}}

Call `loadMore(ref)` when the list nears its end. While the next page loads, `page` is `AsyncLoading` with the current items in `valueOrNull`, so the list stays on screen with a spinner at the bottom. The id list is loaded once and awaited with `.future`. Each item is its own keyed node, shared with any detail page that shows it, so loading the next page does not fetch the first one again; items the page stops showing are released.

## Saving settings

{{recipe_persist}}

`container.listen` calls back on every change, outside any build. Read the saved value in the state's initial function (`state((ref) => loadTheme())`) and the setting survives restarts. orvo news stores bookmarks, read stories and the theme this way, with `shared_preferences`.

## Optimistic updates

{{recipe_optimistic}}

The count changes at once; if the request fails, it goes back and the error lands in the action's state. Each post has its own count, so a like rebuilds one row.

## Pull to refresh

`RefreshIndicator` wants a `Future` that ends when the refresh is done. Refresh, then await the definition's future, as in the async guide's `ProfileScreen` ([Async data](02-async.md#3-refreshing-and-waiting-for-it)). On desktop and the web, add a refresh button too: a mouse does not drag scroll views by default, so pull to refresh is touch-only.

---

Back to the [README](../../README.md).

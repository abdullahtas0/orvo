# Recipes

Patterns from real code. Each one is compiled in CI, and most come from [orvo news](https://github.com/abdullahtas0/orvo/tree/main/apps/orvo_news), the Hacker News reader written to put orvo to work.

## Search as you type

```dart
final query = state((ref) => '', name: 'query');

final typeQuery = action(
  (ref, String text) => ref.set(query.to(text.trim())),
  concurrency: const Concurrency.debounce(Duration(milliseconds: 300)),
  name: 'typeQuery',
);

final results = asyncDerived((ref) async {
  final text = ref.watch(query);
  if (text.isEmpty) return const <String>[];
  return ref
      .watch(searchApi)
      .search(text, abort: ref.cancelSignal.whenCancelled);
}, name: 'results');
```

In the text field: `onChanged: (text) => ref.run(typeQuery, text)`. The query is stored once typing pauses, a new query aborts the request in flight, and the previous results stay visible while the next ones load. An empty query sends nothing.

## Infinite scroll

```dart
final feedIds = asyncDerived(
  (ref) => ref.watch(feedApi).ids(abort: ref.cancelSignal.whenCancelled),
  name: 'feedIds',
);
final shown = state((ref) => pageSize, name: 'shown');

final page = asyncDerived((ref) async {
  final count = ref.watch(shown);
  final ids = await ref.watch(feedIds.future);
  // One node per item: loading the next page keeps the items already
  // loaded; items the page stops showing (another feed, new ids after a
  // refresh) are released.
  return Future.wait([
    for (final id in ids.take(count)) ref.watch(product(id).future),
  ]);
}, name: 'page');

void loadMore(Ref ref) {
  if (ref.read(page).isLoading) return;
  ref.update(shown, (n) => n + pageSize);
}
```

Call `loadMore(ref)` when the list nears its end. While the next page loads, `page` is `AsyncLoading` with the current items in `valueOrNull`, so the list stays on screen with a spinner at the bottom. The id list is loaded once and awaited with `.future`. Each item is its own keyed node, shared with any detail page that shows it, so loading the next page does not fetch the first one again; items the page stops showing are released.

## Saving settings

```dart
final themeMode = state((ref) => ThemeMode.system, name: 'themeMode');

void Function() persistTheme(
  OrvoContainer container,
  void Function(String) save,
) => container.listen(themeMode, (_, mode) => save(mode.name));
```

`container.listen` calls back on every change, outside any build. Read the saved value in the state's initial function (`state((ref) => loadTheme())`) and the setting survives restarts. orvo news stores bookmarks, read stories and the theme this way, with `shared_preferences`.

## Optimistic updates

```dart
final likes = family((int postId) => state((ref) => 0, name: 'likes($postId)'));

final like = action((ref, int postId) async {
  ref.update(likes(postId), (n) => n + 1); // show it now
  try {
    await ref.read(payments).track('like $postId');
  } catch (_) {
    ref.update(likes(postId), (n) => n - 1); // roll back
    rethrow;
  }
}, name: 'like');
```

The count changes at once; if the request fails, it goes back and the error lands in the action's state. Each post has its own count, so a like rebuilds one row.

## Pull to refresh

`RefreshIndicator` wants a `Future` that ends when the refresh is done. Refresh, then await the definition's future, as in the async guide's `ProfileScreen` ([Async data](02-async.md#3-refreshing-and-waiting-for-it)). On desktop and the web, add a refresh button too: a mouse does not drag scroll views by default, so pull to refresh is touch-only.

---

Back to the [README](../../README.md).

# Lists that grow with `paged`

A feed, search results, a catalog: lists too long to load at once are loaded a page at a time as the user scrolls. `paged` does the bookkeeping: which page comes next, whether one is loading, whether the end is reached, what failed, and when to start over.

{{paged_import}}

{{paged_basic}}

`paged` returns an ordinary async definition, so it works with `family` (one list per search term here), `ref.watch`, `refresh`, overrides and DevTools ([ADR-0026](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0026-sayfali-liste.md)).

## The fetch and the cursor

The function loads the page at a cursor and returns a `PageResult` with the page's items and the cursor of the next page, or `null` at the end. The first page is at `first`. The cursor can be anything the server uses: an offset (`int`), an opaque token (`String`), a page number.

## The value

The value is an `AsyncValue<PagedList<T>>`:

- **First page:** the surrounding `AsyncValue` is its state: `AsyncLoading` while it loads, `AsyncError` if it failed, `AsyncData` once it is there.
- **Later pages:** their state is in the `PagedList`: `isLoadingMore` and `loadMoreError`. The list stays on screen while the next page loads, and after it fails.
- **`items`** holds every loaded item, page after page. `hasMore` tells whether a next page exists, and `pageCount` how many pages are loaded.

## Loading more

`ref.loadMore(def)` loads the next page. It does nothing before the first page, while a page loads, or at the end, so it can be called on every scroll event. After a failure, calling it again retries the same page. It never throws, and completes when the page is in the list, failed, or was not started.

## Starting over

The list starts again from its first page when:

- a value the first page watched changes (the search term, the selected feed, the API client);
- or `ref.refresh(list)` is called (pull to refresh: it completes when the first page has arrived).

`ref.invalidate(list)` starts over too, but only when the list is watched, and nobody can await it: use it after a write that makes the list old, and `refresh` for pull to refresh.

Until the new first page arrives, the old pages stay on screen in `AsyncLoading.previous`, so `valueOrNull` keeps the list (INV-30). A page load in progress is cancelled through `ref.cancelSignal`, and its result never enters the list ([INV-39](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)).

In later pages, `ref.watch` reads without depending: what the list starts over on is what its first page watched.

## Items that change on their own

When items change on their own (a product's price, a story's score), let the list hold ids and each row watch its item:

{{paged_keys}}

The page reads its products before it returns, so the rows find them loaded. A keyed `query` is kept for its cache time after nothing watches it, so the row's watch is served from the cache. A product that reloads anywhere, for example on its detail page, updates in the list too, and the list keeps its pages. orvo news builds its feed this way.

## Changing a row before the server confirms it

`ref.optimisticAll` changes a row of a loaded list together with the other places the item appears: `feed.change((page) => page.withItems(...))` replaces the rows and keeps the pages, the cursor and the loading state. A failure undoes it ([guide](09-query.md#several-places-at-once-optimisticall)).

A success reloads the list from its first page, which drops the other loaded pages. Pass `reload: false` when the change is what the server did, or put the server's answer in with `ref.setData(feed, (page) => page.withItems(...))`: neither reloads, and a page load in flight gets the change too ([guide](09-query.md#putting-a-writes-answer-in-setdata)).

## Retry and release

The first page is retried like a `query`: `paged(retry: ...)`, else the container's policy (`OrvoContainer(retry:)`), else up to 3 times. While retrying, the value is `AsyncLoading` with `lastError` and `retryCount`. A failed next page is not retried by itself: it is in `loadMoreError`, and the next `ref.loadMore` tries it again. A retry waiting when the last watcher leaves waits for the next one.

A list that nothing watches is kept for `cacheTime` (the container's `QueryDefaults.cacheTime`, 5 minutes by default), then released with its pages; `keepAlive: true` keeps it for the container's life ([ADR-0050](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0050-paged-retry-ve-birakma.md)). Before 1.12 a list outside a `family` was never released, and one in a `family` was released at once.

## Testing

An override replaces the first page only; the next pages still come from the definition's function. To fake a backend, override the service the function watches:

{{paged_test}}

## What it does not do yet

- **Reloading every loaded page on refresh** (TanStack Query does this): `refresh` starts again from the first page.
- **Freshness and refetch triggers** like `query`'s: a `paged` list reloads only when its first page's inputs change or on `refresh`. Its items can be queries, as above.
- **Retrying a failed next page by itself:** the next `ref.loadMore` does.

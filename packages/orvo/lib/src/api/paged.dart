/// Paged lists (ADR-0026).
library;

import 'dart:async';

import 'package:meta/meta.dart';

import 'async_value.dart';
import 'container.dart';
import 'defs.dart';

/// One page returned by a `paged` fetch: its [items], and the cursor of the
/// next page, or null if this is the last one.
@immutable
final class PageResult<C, T> {
  /// A page of [items]; [next] is the cursor of the following page, null
  /// at the end.
  const PageResult(this.items, {this.next});

  /// The items of this page, in order.
  final List<T> items;

  /// The cursor of the next page, or null if there is none.
  final C? next;
}

/// The loaded pages of a `paged` definition, joined in order.
///
/// The first page's state is the surrounding [AsyncValue]: loading, error,
/// or data. Later pages report their state here, so the list stays on
/// screen while the next page loads or after it failed.
@immutable
final class PagedList<T> {
  const PagedList._(
    this.items,
    this.pageCount,
    this._next,
    this.hasMore, {
    this.isLoadingMore = false,
    this.loadMoreError,
    this.loadMoreStackTrace,
  });

  /// Every loaded item, page after page. Unmodifiable.
  final List<T> items;

  /// How many pages are loaded.
  final int pageCount;

  /// Whether a next page exists.
  final bool hasMore;

  /// Whether the next page is loading.
  final bool isLoadingMore;

  /// Why loading the next page failed, or null. `ref.loadMore` tries the
  /// same page again.
  final Object? loadMoreError;

  /// The stack trace of [loadMoreError].
  final StackTrace? loadMoreStackTrace;

  /// The cursor of the next page.
  final Object? _next;

  /// The same list with its items replaced by [update]'s result: for an
  /// optimistic change to one row (`ref.optimisticAll`, ADR-0034). Pages,
  /// cursor and loading state are kept.
  ///
  /// ```dart
  /// feed.change((page) => page.withItems(
  ///   (items) => [for (final s in items) s.id == id ? s.liked() : s],
  /// ))
  /// ```
  PagedList<T> withItems(List<T> Function(List<T> items) update) => PagedList._(
    List.unmodifiable(update(items)),
    pageCount,
    _next,
    hasMore,
    isLoadingMore: isLoadingMore,
    loadMoreError: loadMoreError,
    loadMoreStackTrace: loadMoreStackTrace,
  );

  PagedList<T> _copy({
    bool isLoadingMore = false,
    Object? error,
    StackTrace? stackTrace,
  }) => PagedList._(
    items,
    pageCount,
    _next,
    hasMore,
    isLoadingMore: isLoadingMore,
    loadMoreError: error,
    loadMoreStackTrace: stackTrace,
  );

  @override
  String toString() =>
      'PagedList(${items.length} items, $pageCount pages'
      '${hasMore ? ', more' : ''}'
      '${isLoadingMore ? ', loading more' : ''}'
      '${loadMoreError != null ? ', error: $loadMoreError' : ''})';
}

final class _Paging<C, T> implements Paging {
  _Paging(this.fetch);

  final FutureOr<PageResult<C, T>> Function(AsyncRef ref, C cursor) fetch;

  static PagedList<T> first<C, T>(PageResult<C, T> page) => PagedList._(
    List.unmodifiable(page.items),
    1,
    page.next,
    page.next != null,
  );

  @override
  bool hasMore(Object? current) => (current! as PagedList<T>).hasMore;

  @override
  Future<Object?> loadMore(AsyncRef ref, Object? current) async {
    final list = current! as PagedList<T>;
    final page = await fetch(ref, list._next as C);
    return PagedList<T>._(
      List.unmodifiable([...list.items, ...page.items]),
      list.pageCount + 1,
      page.next,
      page.next != null,
    );
  }

  @override
  Object? loading(Object? current) =>
      (current! as PagedList<T>)._copy(isLoadingMore: true);

  @override
  Object? failed(Object? current, Object error, StackTrace stackTrace) =>
      (current! as PagedList<T>)._copy(error: error, stackTrace: stackTrace);

  @override
  Object? idle(Object? current) {
    final list = current! as PagedList<T>;
    return list.isLoadingMore ? list._copy() : list;
  }
}

/// Defines a list loaded page by page (ADR-0026).
///
/// ```dart
/// final results = family(
///   (String term) => paged<int, Item>(
///     (ref, offset) async {
///       final items = await ref.watch(api).search(term, offset: offset);
///       return PageResult(items, next: items.length < 20 ? null : offset + 20);
///     },
///     first: 0,
///   ),
/// );
///
/// // In a widget:
/// switch (ref.watch(results(term))) {
///   AsyncData(value: final list) => ListView(...list.items...),
///   ...
/// }
/// // Near the end of the list:
/// ref.loadMore(results(term));
/// ```
///
/// - [fetch] loads the page at a cursor; the first page is at [first]. It
///   returns a [PageResult] with the cursor of the next page, or null at
///   the end.
/// - The value is an `AsyncValue<PagedList<T>>`: the first page's state,
///   with every loaded item in [PagedList.items].
/// - `ref.loadMore(def)` loads the next page. It does nothing while a page
///   loads, at the end, or before the first page, so it can be called on
///   every scroll event.
/// - When anything [fetch] watched for the first page changes, or on
///   `refresh`, the list starts again from the first page. The old pages
///   stay on screen until the new first page arrives; a page load in
///   progress is cancelled. In later pages `ref.watch` reads without
///   depending.
/// - Items that change on their own (a story's score) are best kept as
///   keys: the list holds ids, and each row watches its item, for example
///   a keyed `query`. Read the items in [fetch] to load them with the page.
/// - The result is an ordinary async definition: watch it, put it in a
///   `family`, refresh it. An override replaces the first page only; to
///   fake a backend in tests, override the service that [fetch] watches.
/// - A failed first page is retried with [retry], like a `query`: without
///   it, the container's policy (`OrvoContainer(retry:)`), and without that
///   `RetryPolicy.exponential()`. A failed next page is not retried by
///   itself; the next `ref.loadMore` tries it again (ADR-0050).
/// - A list that nothing watches is kept for [cacheTime], then released:
///   its pages go, and the next read loads the first page again. Without
///   [cacheTime], the container's `QueryDefaults.cacheTime` (5 minutes by
///   default). With [keepAlive], it is kept for the container's life.
/// - With [keepPrevious] false, a change of what [fetch] watched drops the
///   old pages at once instead of keeping them until the new first page
///   arrives (ADR-0049). A refresh keeps them.
/// - There is no stale time and no refetch on visibility or reconnect
///   (ADR-0026): refresh it, or invalidate it, when its data changes.
AsyncDerivedDef<PagedList<T>> paged<C, T>(
  FutureOr<PageResult<C, T>> Function(AsyncRef ref, C cursor) fetch, {
  required C first,
  String? name,
  bool sensitive = false,
  RetryPolicy? retry,
  Duration? cacheTime,
  bool keepAlive = false,
  bool keepPrevious = true,
}) => pagedDef<PagedList<T>>(
  (ref) async => _Paging.first(await fetch(ref, first)),
  _Paging<C, T>(fetch),
  name: name,
  sensitive: sensitive,
  retry: retry,
  cacheTime: cacheTime,
  keepAlive: keepAlive,
  keepPrevious: keepPrevious,
);

/// Loads the next page of a `paged` definition (ADR-0026).
extension PagedLoading on Ref {
  /// Loads the page after the last one of [def]. Completes when it is in
  /// the list, failed, or was not started: during the first page, while
  /// another page loads, or at the end. Never throws; a failure is in
  /// [PagedList.loadMoreError].
  Future<void> loadMore<T>(AsyncDerivedDef<PagedList<T>> def) =>
      loadMoreOf(container, def);
}

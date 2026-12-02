/// The app's state, written only with orvo's public API.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:orvo/orvo.dart';

import 'api.dart';
import 'model.dart';
import 'storage.dart';

/// Stories loaded per page.
const pageSize = 20;

/// A feed older than this is reloaded when the app becomes visible again.
const staleAfter = Duration(minutes: 5);

// --- Services --------------------------------------------------------------

/// The Hacker News client. Tests override it with a fake.
final api = state<HnApi>((ref) => HttpHnApi(http.Client()), name: 'api');

/// Settings and bookmarks storage. `main` overrides it with [PrefsStore].
final store = state<KeyValueStore>((ref) => MemoryStore(), name: 'store');

/// Shares item requests between the feed and the story page, so an item is
/// fetched once. Cleared on pull to refresh. (Per-item nodes would replace
/// this: docs/dogfood.md D3.)
final class HnCache {
  HnCache(this._api);

  final HnApi _api;
  final Map<int, Future<Item?>> _items = {};

  /// Requests are shared by every caller, so they are not cancelled when one
  /// caller goes away; a failed request is forgotten so a retry sends it
  /// again.
  Future<Item?> item(int id) =>
      _items[id] ??= _forgetOnError(_api.item(id), () => _items.remove(id));

  void clear() => _items.clear();

  static Future<T> _forgetOnError<T>(
    Future<T> future,
    void Function() forget,
  ) => future.catchError((Object error, StackTrace stack) {
    forget();
    Error.throwWithStackTrace(error, stack);
  });
}

final hnCache = state((ref) => HnCache(ref.read(api)), name: 'hnCache');

// --- Feed ------------------------------------------------------------------

final selectedFeed = state((ref) => Feed.top, name: 'selectedFeed');

/// How many stories of the selected feed are shown; grows as the user
/// scrolls.
final shownCount = state((ref) => pageSize, name: 'shownCount');

/// The ids of the selected feed. A new feed cancels the running request.
final feedIds = asyncDerived(
  (ref) =>
      ref.watch(api).feedIds(ref.watch(selectedFeed), cancel: ref.cancelSignal),
  name: 'feedIds',
);

/// The shown part of the selected feed. Loading more keeps the stories
/// already shown (the previous data stays in AsyncLoading).
final feedStories = asyncDerived((ref) async {
  final shown = ref.watch(shownCount);
  final cache = ref.watch(hnCache);
  final ids = await ref.watch(feedIds.future);
  final items = await Future.wait([
    for (final id in ids.take(shown)) cache.item(id),
  ]);
  return FeedPage([
    for (final item in items)
      if (item != null && item.visible) item,
  ], total: ids.length);
}, name: 'feedStories');

/// Switches to [feed] and starts again from the first page.
void selectFeed(Ref ref, Feed feed) {
  if (ref.read(selectedFeed) == feed) return;
  ref.container.batch(() {
    ref.set(selectedFeed.to(feed));
    ref.set(shownCount.to(pageSize));
  });
}

/// Shows one more page, unless a load is running or the feed is exhausted.
void loadMore(Ref ref) {
  final current = ref.read(feedStories);
  final page = current.valueOrNull;
  if (current.isLoading || page == null) return;
  final shown = ref.read(shownCount);
  if (!page.hasMoreThan(shown)) return;
  ref.set(shownCount.to(shown + pageSize));
}

/// Reloads the feed and the shown stories from the network.
void refreshFeed(Ref ref) {
  ref.read(hnCache).clear();
  ref.container.refresh(feedIds);
}

// --- Story page ------------------------------------------------------------

/// A story with its top-level comments.
final class Thread {
  const Thread(this.story, this.comments);

  final Item story;
  final List<Item> comments;
}

/// The story shown on the story page.
final openStoryId = state<int?>((ref) => null, name: 'openStoryId');

final openThread = asyncDerived<Thread?>((ref) async {
  final id = ref.watch(openStoryId);
  if (id == null) return null;
  final cache = ref.watch(hnCache);
  final story = await cache.item(id);
  if (story == null) throw const HnApiException('This story does not exist');
  final comments = await Future.wait(story.kids.map(cache.item));
  return Thread(story, [
    for (final comment in comments)
      if (comment != null && comment.visible) comment,
  ]);
}, name: 'openThread');

/// Replies loaded so far, by parent comment id.
final replies = state<Map<int, AsyncValue<List<Item>>>>(
  (ref) => const {},
  name: 'replies',
);

/// Loads the direct replies of a comment; runs for several comments at once.
final loadReplies = action((ref, Item comment) async {
  void put(AsyncValue<List<Item>> value) =>
      ref.update(replies, (all) => {...all, comment.id: value});

  put(const AsyncLoading());
  try {
    final cache = ref.read(hnCache);
    final items = await Future.wait(comment.kids.map(cache.item));
    put(
      AsyncData([
        for (final item in items)
          if (item != null && item.visible) item,
      ], updatedAt: ref.container.clock()),
    );
  } catch (error, stack) {
    put(AsyncError(error, stack));
  }
}, name: 'loadReplies');

// --- Search ----------------------------------------------------------------

final searchQuery = state((ref) => '', name: 'searchQuery');

/// Stores the query once typing pauses for 300 ms.
final typeSearch = action(
  (ref, String text) => ref.set(searchQuery.to(text.trim())),
  concurrency: const Concurrency.debounce(Duration(milliseconds: 300)),
  name: 'typeSearch',
);

/// Results for [searchQuery]. A new query cancels the running request.
final searchResults = asyncDerived((ref) async {
  final query = ref.watch(searchQuery);
  if (query.isEmpty) return const <SearchHit>[];
  return ref.watch(api).search(query, cancel: ref.cancelSignal);
}, name: 'searchResults');

// --- Saved state -----------------------------------------------------------

const _bookmarksKey = 'bookmarks.v1';
const _readKey = 'read.v1';
const _themeKey = 'theme.v1';

/// Saved stories, newest first. Stored with the whole item so the list
/// works offline.
final bookmarks = state<List<Item>>((ref) {
  final raw = ref.read(store).getString(_bookmarksKey);
  if (raw == null) return const [];
  return [
    for (final json in (jsonDecode(raw) as List<Object?>))
      Item.fromJson(json! as Map<String, Object?>),
  ];
}, name: 'bookmarks');

final bookmarkedIds = derived(
  (ref) => {for (final item in ref.watch(bookmarks)) item.id},
  name: 'bookmarkedIds',
);

void toggleBookmark(Ref ref, Item item) => ref.update(
  bookmarks,
  (list) => list.any((b) => b.id == item.id)
      ? [
          for (final b in list)
            if (b.id != item.id) b,
        ]
      : [item, ...list],
);

/// Stories the user has opened.
final readIds = state<Set<int>>((ref) {
  final raw = ref.read(store).getString(_readKey);
  if (raw == null) return const {};
  return {...(jsonDecode(raw) as List<Object?>).cast<int>()};
}, name: 'readIds');

void markRead(Ref ref, int id) {
  if (ref.read(readIds).contains(id)) return;
  ref.update(readIds, (ids) => {...ids, id});
}

final themeMode = state((ref) {
  final raw = ref.read(store).getString(_themeKey);
  return ThemeMode.values.firstWhere(
    (mode) => mode.name == raw,
    orElse: () => ThemeMode.system,
  );
}, name: 'themeMode');

/// Whether a feed should be reloaded when the app becomes visible: the last
/// load failed (the user may be back online), or the data is older than
/// [staleAfter]. A load in progress is left alone.
bool feedNeedsReload(AsyncValue<FeedPage> feed, DateTime now) => switch (feed) {
  AsyncError() => true,
  AsyncData(:final updatedAt) => now.difference(updatedAt) > staleAfter,
  AsyncLoading() || AsyncIdle() => false,
};

/// Writes saved state to [store] whenever it changes, and reloads a stale
/// feed when the app becomes visible again. Returns a function that stops
/// both.
void Function() bindAppServices(OrvoContainer container) {
  final kv = container.read(store);
  final stops = [
    container.listen(
      bookmarks,
      (_, list) => unawaited(
        kv.setString(
          _bookmarksKey,
          jsonEncode([for (final item in list) item.toJson()]),
        ),
      ),
    ),
    container.listen(
      readIds,
      (_, ids) => unawaited(kv.setString(_readKey, jsonEncode([...ids]))),
    ),
    container.listen(
      themeMode,
      (_, mode) => unawaited(kv.setString(_themeKey, mode.name)),
    ),
  ];
  final onVisible = container.lifecycle.on(LifecycleTransition.visible, () {
    if (feedNeedsReload(container.read(feedStories), container.clock())) {
      refreshFeed(container);
    }
  });
  return () {
    for (final stop in stops) {
      stop();
    }
    onVisible.cancel();
  };
}

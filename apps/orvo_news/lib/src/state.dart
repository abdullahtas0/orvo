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

/// Bumped to reload every item that is in use (pull to refresh, retry).
final itemsEpoch = state((ref) => 0, name: 'itemsEpoch');

/// One Hacker News item. Shared by the feed, the story page and the reply
/// tree; released (and its request cancelled) when nothing shows it
/// (ADR-0021).
final item = family(
  (int id) => asyncDerived((ref) {
    ref.watch(itemsEpoch);
    return ref.watch(api).item(id, cancel: ref.cancelSignal);
  }, name: 'item($id)'),
  name: 'item',
);

/// Reloads every item in use, and so whatever waits for them.
void reloadItems(Ref ref) => ref.update(itemsEpoch, (n) => n + 1);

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
  final ids = await ref.watch(feedIds.future);
  final items = await Future.wait([
    for (final id in ids.take(shown)) ref.watch(item(id).future),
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
void refreshFeed(Ref ref) => ref.container.batch(() {
  ref.container.refresh(feedIds);
  reloadItems(ref);
});

// --- Story page ------------------------------------------------------------

/// A story with its top-level comments.
final class Thread {
  const Thread(this.story, this.comments);

  final Item story;
  final List<Item> comments;
}

/// A story with its top-level comments, one node per story (ADR-0021): a
/// story page never shows another story's data while it loads.
final thread = family(
  (int id) => asyncDerived((ref) async {
    final story = await ref.watch(item(id).future);
    if (story == null) throw const HnApiException('This story does not exist');
    final comments = await Future.wait([
      for (final kid in story.kids) ref.watch(item(kid).future),
    ]);
    return Thread(story, [
      for (final comment in comments)
        if (comment != null && comment.visible) comment,
    ]);
  }, name: 'thread($id)'),
  name: 'thread',
);

/// Whether a comment's replies are shown. Lives while its comment is on
/// screen.
final repliesShown = family(
  (int id) => state((ref) => false, name: 'repliesShown($id)'),
  name: 'repliesShown',
);

/// The visible direct replies of a comment, loaded when they are shown.
final repliesOf = family(
  (int id) => asyncDerived((ref) async {
    final comment = await ref.watch(item(id).future);
    final replies = await Future.wait([
      for (final kid in comment?.kids ?? const <int>[])
        ref.watch(item(kid).future),
    ]);
    return [
      for (final reply in replies)
        if (reply != null && reply.visible) reply,
    ];
  }, name: 'repliesOf($id)'),
  name: 'repliesOf',
);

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

/// Whether one story is bookmarked. A row watches this, not the whole set,
/// so a bookmark rebuilds only its own rows.
final isBookmarked = family(
  (int id) => derived(
    (ref) => ref.watch(bookmarkedIds).contains(id),
    name: 'isBookmarked($id)',
  ),
  name: 'isBookmarked',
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

/// Whether one story has been opened.
final isRead = family(
  (int id) =>
      derived((ref) => ref.watch(readIds).contains(id), name: 'isRead($id)'),
  name: 'isRead',
);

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

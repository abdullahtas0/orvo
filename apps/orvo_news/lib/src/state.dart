/// The app's state, written only with orvo's public API.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:orvo/collection.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo/persist.dart';
import 'package:orvo/query.dart';

import 'api.dart';
import 'model.dart';
import 'storage.dart';

/// Stories loaded per page.
const pageSize = 20;

/// Data older than this is reloaded when it is watched again, when the app
/// becomes visible and when the device comes back online (ADR-0023).
const staleAfter = Duration(minutes: 5);

// --- Services --------------------------------------------------------------

/// The Hacker News client. Tests override it with a fake.
final api = state<HnApi>((ref) => HttpHnApi(http.Client()), name: 'api');

/// Settings and bookmarks storage (ADR-0028). `main` overrides it with
/// [PrefsStore], tests with [MemoryStore].
final store = persistStore;

/// One Hacker News item. Shared by the feed, the story page and the reply
/// tree. Kept for the cache time after nothing shows it, then released
/// (ADR-0021, ADR-0023).
final item = family(
  (int id) => query(
    (ref) => ref.watch(api).item(id, cancel: ref.cancelSignal),
    staleTime: staleAfter,
    name: 'item($id)',
  ),
  name: 'item',
);

/// Reloads every item in use, and so whatever waits for them; the others
/// when they are shown again.
void reloadItems(Ref ref) => ref.invalidate(item);

// --- Feed ------------------------------------------------------------------

final selectedFeed = state((ref) => Feed.top, name: 'selectedFeed');

/// The ids of the selected feed. A new feed cancels the running request.
final feedIds = query(
  (ref) =>
      ref.watch(api).feedIds(ref.watch(selectedFeed), cancel: ref.cancelSignal),
  staleTime: staleAfter,
  name: 'feedIds',
);

/// The selected feed, page by page (ADR-0026): the ids of its visible
/// stories. Each row watches its [item], so a story that reloads elsewhere
/// updates in the feed too. A page loads its items before it is shown;
/// they are read, not watched, so one item reloading does not send the feed
/// back to its first page. A new feed or new ids start from the first page.
final feedStories = paged<int, int>(
  (ref, offset) async {
    final ids = await ref.watch(feedIds.future);
    final end = math.min(offset + pageSize, ids.length);
    final items = await Future.wait([
      for (final id in ids.sublist(offset, end)) ref.read(item(id).future),
    ]);
    return PageResult([
      for (final item in items)
        if (item != null && item.visible) item.id,
    ], next: end < ids.length ? end : null);
  },
  first: 0,
  name: 'feedStories',
);

/// Switches to [feed]; the list starts again from its first page.
void selectFeed(Ref ref, Feed feed) => ref.set(selectedFeed.to(feed));

/// Shows one more page, unless a page is loading or the feed is exhausted.
void loadMore(Ref ref) => ref.loadMore(feedStories);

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

// The keys and formats the app used before `persisted`: their text has no
// version header, so it is version 0, and version 1 reads it unchanged.
const _sameFormat = {0: _unchanged};
String _unchanged(String data) => data;

/// Saved stories, newest first. Stored with the whole item so the list
/// works offline.
final bookmarks = persisted<List<Item>>(
  (ref) => const [],
  key: 'bookmarks.v1',
  codec: PersistCodec.json(
    (items) => [for (final item in items) item.toJson()],
    (json) => [
      for (final item in json! as List<Object?>)
        Item.fromJson(item! as Map<String, Object?>),
    ],
  ),
  migrate: _sameFormat,
  name: 'bookmarks',
);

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
final readIds = persisted<Set<int>>(
  (ref) => const {},
  key: 'read.v1',
  codec: PersistCodec.json(
    (ids) => [...ids],
    (json) => {...(json! as List<Object?>).cast<int>()},
  ),
  migrate: _sameFormat,
  name: 'readIds',
);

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

final themeMode = persisted<ThemeMode>(
  (ref) => ThemeMode.system,
  key: 'theme.v1',
  codec: PersistCodec.enumByName(ThemeMode.values),
  migrate: _sameFormat,
  name: 'themeMode',
);

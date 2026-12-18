// The app's state, tested through a plain OrvoContainer with a fake API.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:orvo/collection.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo/query.dart';
import 'package:orvo_news/src/api.dart';
import 'package:orvo_news/src/fake_api.dart';
import 'package:orvo_news/src/model.dart';
import 'package:orvo_news/src/state.dart';
import 'package:orvo_news/src/storage.dart';

/// Waits for timers and microtasks of the fake API.
Future<void> settle([Duration d = const Duration(milliseconds: 100)]) =>
    Future<void>.delayed(d);

/// The feed's shown stories, read through their items.
List<Item> stories(OrvoContainer container) => [
  for (final id in container.read(feedStories).valueOrNull!.items)
    container.read(item(id)).valueOrNull!,
];

/// Watches [def] as the screen showing it does, then waits. An unwatched
/// async value would wait for the next read after a change (INV-67).
Future<void> load(OrvoContainer container, NodeDef<Object?> def) {
  container.listen(def, (_, _) {});
  return settle();
}

void main() {
  late FakeHnApi fake;
  late MemoryStore kv;
  late OrvoContainer container;
  late DateTime now;

  setUp(() {
    fake = FakeHnApi(latency: const Duration(milliseconds: 5));
    kv = MemoryStore();
    now = DateTime.utc(2026, 12, 2, 12);
    container = OrvoContainer(
      overrides: [api.overrideWithValue(fake), store.overrideWithValue(kv)],
      clock: () => now,
      // A failure shows at once; the app keeps the default retries.
      retry: RetryPolicy.none,
    );
  });
  tearDown(() => container.dispose());

  group('feed', () {
    test(
      'loads the first page, then more pages keep earlier stories',
      () async {
        expect(
          container.read(feedStories),
          isA<AsyncLoading<PagedList<int>>>(),
        );
        await settle();
        final first = container.read(feedStories).valueOrNull!;
        expect(first.items, hasLength(pageSize));
        expect(first.hasMore, isTrue);

        loadMore(container);
        final loading = container.read(feedStories).valueOrNull!;
        expect(loading.isLoadingMore, isTrue, reason: 'first page kept');
        expect(loading.items, hasLength(pageSize));
        await settle();
        expect(container.read(feedStories).valueOrNull!.items, hasLength(40));
        // The second page fetched only the 20 new items, and the ids once.
        expect(fake.requests.where((r) => r.startsWith('feed/')), hasLength(1));
        expect(
          fake.requests.where((r) => r.startsWith('item/')),
          hasLength(40),
        );
      },
    );

    test('loadMore stops at the end of the feed and while loading', () async {
      await load(container, feedStories);
      loadMore(container);
      loadMore(container); // ignored: a page is loading
      await settle();
      expect(container.read(feedStories).valueOrNull!.pageCount, 2);
      loadMore(container);
      await settle();
      loadMore(container);
      await settle();
      final list = container.read(feedStories).valueOrNull!;
      expect(list.items, hasLength(65));
      expect(list.hasMore, isFalse);
      final requests = fake.requests.length;
      loadMore(container);
      await settle();
      expect(fake.requests, hasLength(requests), reason: 'feed exhausted');
    });

    test('switching feed starts from the first page of the new feed', () async {
      await load(container, feedStories);
      loadMore(container);
      await settle();
      selectFeed(container, Feed.best);
      await settle();
      final list = container.read(feedStories).valueOrNull!;
      expect(list.items, [1001, 1002, 1003, 1004, 1005]);
      expect(list.pageCount, 1);
      expect(list.hasMore, isFalse);
    });

    test('a failed page keeps the shown stories and retry loads it', () async {
      await load(container, feedStories);
      fake.failNext(const HnApiException('offline'), count: 100);
      loadMore(container);
      await settle();
      final failed = container.read(feedStories).valueOrNull!;
      expect(failed.items, hasLength(pageSize));
      expect('${failed.loadMoreError}', 'offline');

      fake.failNext(const HnApiException('offline'), count: 0);
      loadMore(container);
      await settle();
      expect(container.read(feedStories).valueOrNull!.items, hasLength(40));
    });

    test(
      'a failed refresh keeps the shown stories and retry recovers',
      () async {
        await load(container, feedStories);
        fake.failNext(const HnApiException('offline'), count: 100);
        refreshFeed(container);
        await settle();
        final failed = container.read(feedStories);
        expect(failed, isA<AsyncError<PagedList<int>>>());
        expect(failed.valueOrNull!.items, hasLength(pageSize));
        expect('${failed.error}', 'offline');

        fake.failNext(const HnApiException('offline'), count: 0);
        refreshFeed(container);
        await settle();
        expect(container.read(feedStories), isA<AsyncData<PagedList<int>>>());
      },
    );

    test('refresh fetches the feed and its items again', () async {
      await load(container, feedStories);
      fake.items[1001] = Item(
        id: 1001,
        type: 'story',
        time: now,
        title: 'Story 1 (edited)',
        score: 999,
      );
      refreshFeed(container);
      await settle();
      expect(stories(container).first.title, 'Story 1 (edited)');
      expect(fake.requests.where((r) => r == 'feed/top'), hasLength(2));
      // Once per load: the feed's re-run keeps its items watched while it
      // waits for the ids, so none is cancelled and requested again.
      expect(fake.requests.where((r) => r == 'item/1001'), hasLength(2));
      expect(fake.cancelled, isEmpty);
    });

    test('a stale feed reloads when the app becomes visible', () async {
      await load(container, feedStories);
      container.lifecycle.handle(RawLifecycleState.hidden);
      container.lifecycle.handle(RawLifecycleState.resumed);
      expect(container.read(feedStories).isLoading, isFalse, reason: 'fresh');

      now = now.add(staleAfter + const Duration(seconds: 1));
      container.lifecycle.handle(RawLifecycleState.hidden);
      container.lifecycle.handle(RawLifecycleState.resumed);
      expect(container.read(feedStories).isRefreshing, isTrue);
      await settle();
      expect(container.read(feedStories), isA<AsyncData<PagedList<int>>>());
    });
  });

  test('a failed feed reloads when the app becomes visible', () async {
    await load(container, feedStories);
    fake.failNext(const HnApiException('offline'));
    refreshFeed(container);
    await settle();
    expect(container.read(feedStories), isA<AsyncError<PagedList<int>>>());
    container.lifecycle.handle(RawLifecycleState.hidden);
    container.lifecycle.handle(RawLifecycleState.resumed);
    await settle();
    expect(container.read(feedStories), isA<AsyncData<PagedList<int>>>());
  });

  group('story page', () {
    test('loads the story with its visible top-level comments', () async {
      fake.items[5031] = Item(
        id: 5031,
        type: 'comment',
        time: now,
        deleted: true,
      );
      container.listen(thread(1003), (_, _) {});
      await settle();
      final loaded = container.read(thread(1003)).valueOrNull!;
      expect(loaded.story.id, 1003);
      expect(loaded.comments.map((c) => c.id), [5030, 5032]);
    });

    test(
      'each story has its own node: opening another story starts empty',
      () async {
        container.listen(thread(1003), (_, _) {});
        await settle();
        container.listen(thread(1002), (_, _) {});
        final second = container.read(thread(1002));
        expect(second, isA<AsyncLoading<Thread>>());
        expect(second.valueOrNull, isNull);
      },
    );

    test('replies load when shown, per comment', () async {
      container.listen(thread(1003), (_, _) {});
      await settle();
      final comment = container.read(thread(1003)).valueOrNull!.comments.first;
      container.listen(repliesOf(comment.id), (_, _) {});
      expect(
        container.read(repliesOf(comment.id)),
        isA<AsyncLoading<List<Item>>>(),
      );
      await settle();
      final loaded = container.read(repliesOf(comment.id)).valueOrNull!;
      expect(loaded.single.id, comment.kids.single);
    });

    test('leaving a story page cancels its comment requests', () async {
      fake.latency = const Duration(milliseconds: 200);
      final stop = container.listen(thread(1003), (_, _) {});
      await settle(const Duration(milliseconds: 250)); // story loaded
      stop(); // comments are still loading
      await settle(const Duration(milliseconds: 20));
      expect(fake.cancelled, containsAll(['item/5030', 'item/5031']));
    });

    test('a missing story is an error', () async {
      container.listen(thread(42), (_, _) {});
      await settle();
      expect(container.read(thread(42)), isA<AsyncError<Thread>>());
    });
  });

  group('search', () {
    test(
      'typing is debounced and a new query cancels the running one',
      () async {
        container.listen(searchResults, (_, _) {});
        unawaited(container.run(typeSearch, 'flu'));
        unawaited(container.run(typeSearch, 'flutter'));
        await settle(const Duration(milliseconds: 350));
        expect(container.read(searchQuery), 'flutter');
        expect(fake.requests.where((r) => r.startsWith('search/')), [
          'search/flutter',
        ]);
        await settle();
        final hits = container.read(searchResults).valueOrNull!;
        expect(hits.single.title, 'Story 3 about Flutter');

        fake.latency = const Duration(milliseconds: 200);
        container.set(searchQuery.to('story 1'));
        await settle(const Duration(milliseconds: 20));
        container.set(searchQuery.to('story 2'));
        await settle(const Duration(milliseconds: 300));
        expect(fake.cancelled, ['search/story 1']);
        expect(
          container.read(searchResults).valueOrNull!.first.title,
          startsWith('Story 2'),
        );
      },
    );

    test('an empty query sends no request', () async {
      container.listen(searchResults, (_, _) {});
      await settle();
      expect(container.read(searchResults).valueOrNull, isEmpty);
      expect(fake.requests.where((r) => r.startsWith('search/')), isEmpty);
    });
  });

  group('saved state', () {
    test('bookmarks, read stories and theme are saved and restored', () async {
      await load(container, feedStories);
      final story = stories(container)[2];
      toggleBookmark(container, story);
      markRead(container, story.id);
      container.set(themeMode.to(ThemeMode.dark));
      // Hiding the app saves at once (INV-24), without waiting for the
      // debounce.
      container.lifecycle.handle(RawLifecycleState.hidden);
      await settle(Duration.zero);

      final restarted = OrvoContainer(
        overrides: [api.overrideWithValue(fake), store.overrideWithValue(kv)],
      );
      addTearDown(restarted.dispose);
      expect(restarted.read(bookmarks).single.title, story.title);
      expect(restarted.read(bookmarkedIds), {story.id});
      expect(restarted.read(readIds), {story.id});
      expect(restarted.read(themeMode), ThemeMode.dark);
      expect(
        kv.values['bookmarks.v1'],
        'orvo:v1\n${jsonEncode([story.toJson()])}',
      );
    });

    test('values saved before persisted (no version header) are read as '
        'version 0', () {
      final story = fake.items[1001]!;
      final old = MemoryStore({
        'bookmarks.v1': jsonEncode([story.toJson()]),
        'read.v1': '[1001, 1002]',
        'theme.v1': 'light',
      });
      final c = OrvoContainer(
        overrides: [api.overrideWithValue(fake), store.overrideWithValue(old)],
      );
      addTearDown(c.dispose);
      expect(c.read(bookmarks).single.id, 1001);
      expect(c.read(readIds), {1001, 1002});
      expect(c.read(themeMode), ThemeMode.light);
    });

    test('toggling a bookmark twice removes it', () async {
      await load(container, feedStories);
      final story = stories(container).first;
      toggleBookmark(container, story);
      toggleBookmark(container, story);
      expect(container.read(bookmarks), isEmpty);
    });
  });
}

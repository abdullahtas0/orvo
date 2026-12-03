// The story feed with riverpod 3.5.0 (see spec.dart), in riverpod's idioms:
// - debounce and abort as in riverpod's recipe: the provider waits, checks
//   it was not disposed, and cancels its request in `ref.onDispose`
//   (riverpod.dev "Debouncing/Cancelling network requests");
// - pagination with an `AsyncNotifier` and a `loadMore` method;
// - the detail as a family `AsyncNotifier`;
// - an optimistic like by setting state and restoring it on failure;
// - persistence with riverpod's experimental `persist` and `Storage`
//   (riverpod@3.5.0:lib/src/core/provider/notifier_provider.dart:222).
// riverpod has no offline queue and no state restoration, so the queue and
// "where the user was" are notifiers persisted by hand. Only the region
// between the markers is the feature.
import 'dart:async';

import 'package:riverpod/experimental/persist.dart';
import 'package:riverpod/riverpod.dart';

import 'spec.dart';

// #region feature
final apiProvider = Provider<FakeStoryApi>((ref) => throw UnimplementedError());
final storageProvider = Provider<Storage<String, String>>(
  (ref) => throw UnimplementedError(),
);

class Online extends Notifier<bool> {
  @override
  bool build() => true;
  void set(bool value) => state = value;
}

final onlineProvider = NotifierProvider<Online, bool>(Online.new);

class TextNotifier extends Notifier<String> {
  TextNotifier(this.key);
  final String key;

  @override
  String build() {
    persist(
      ref.watch(storageProvider),
      key: key,
      encode: (s) => s,
      decode: (s) => s,
    );
    // A synchronous storage has restored the state already.
    return stateOrNull ?? '';
  }

  void set(String value) => state = value;
}

final searchTextProvider = NotifierProvider<TextNotifier, String>(
  () => TextNotifier('query'),
);
final openedProvider = NotifierProvider<TextNotifier, String>(
  () => TextNotifier('opened'),
);

class FeedState {
  const FeedState(
    this.rows,
    this.page, {
    this.hasMore = true,
    this.loadingMore = false,
  });
  final List<StoryRow> rows;
  final int page;
  final bool hasMore;
  final bool loadingMore;
}

class Feed extends AsyncNotifier<FeedState> {
  @override
  Future<FeedState> build() async {
    ref.watch(onlineProvider); // back online: load again
    final text = ref.watch(searchTextProvider);
    if (text.isEmpty) return const FeedState([], 0, hasMore: false);
    final abort = Completer<void>();
    ref.onDispose(abort.complete);
    await Future<void>.delayed(debounce);
    if (abort.isCompleted) throw StateError('cancelled');
    final rows = await ref
        .read(apiProvider)
        .search(text, 1, abort: abort.future);
    return FeedState(rows, 1, hasMore: rows.length == pageSize);
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || current.loadingMore) return;
    state = AsyncData(FeedState(current.rows, current.page, loadingMore: true));
    try {
      final rows = await ref
          .read(apiProvider)
          .search(
            ref.read(searchTextProvider),
            current.page + 1,
            abort: Completer<void>().future,
          );
      state = AsyncData(
        FeedState(
          [...current.rows, ...rows],
          current.page + 1,
          hasMore: rows.length == pageSize,
        ),
      );
    } catch (_) {
      state = AsyncData(current);
    }
  }

  void patch(StoryRow row) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      FeedState(
        [for (final r in current.rows) r.id == row.id ? row : r],
        current.page,
        hasMore: current.hasMore,
        loadingMore: current.loadingMore,
      ),
    );
  }
}

final feedProvider = AsyncNotifierProvider<Feed, FeedState>(Feed.new);

class StoryDetail extends AsyncNotifier<StoryRow> {
  StoryDetail(this.id);
  final String id;

  @override
  Future<StoryRow> build() => ref.read(apiProvider).story(id);

  void set(StoryRow row) => state = AsyncData(row);
}

final storyProvider =
    AsyncNotifierProvider.family<StoryDetail, StoryRow, String>(
      StoryDetail.new,
    );

StoryRow withLike(StoryRow s) =>
    s.liked ? s : (id: s.id, likes: s.likes + 1, liked: true);

/// Likes made offline, oldest first, sent when the connection is back.
class LikeQueue extends Notifier<List<String>> {
  bool _sending = false;

  @override
  List<String> build() {
    persist(
      ref.watch(storageProvider),
      key: 'likes',
      encode: (ids) => ids.join(','),
      decode: (s) => s.isEmpty ? [] : s.split(','),
    );
    ref.listen(onlineProvider, (_, online) {
      if (online) unawaited(send());
    });
    return stateOrNull ?? const [];
  }

  void add(String id) => state = [...state, id];

  Future<void> send() async {
    if (_sending) return;
    _sending = true;
    try {
      while (state.isNotEmpty && ref.read(onlineProvider)) {
        final id = state.first;
        await ref.read(apiProvider).like(id);
        state = state.sublist(1);
        final fresh = await ref.refresh(storyProvider(id).future);
        ref.read(feedProvider.notifier).patch(fresh);
      }
    } on Object {
      // Offline again or refused: stays queued for the next connection.
    } finally {
      _sending = false;
    }
  }
}

final likeQueueProvider = NotifierProvider<LikeQueue, List<String>>(
  LikeQueue.new,
);

/// The error of the last like, if it failed.
class Like extends Notifier<Object?> {
  @override
  Object? build() => null;

  Future<void> like(String id) async {
    state = null;
    final before = ref.read(storyProvider(id)).value;
    if (before == null) return;
    if (!ref.read(onlineProvider)) {
      ref.read(likeQueueProvider.notifier).add(id);
      return;
    }
    ref.read(storyProvider(id).notifier).set(withLike(before));
    ref.read(feedProvider.notifier).patch(withLike(before));
    try {
      await ref.read(apiProvider).like(id);
    } catch (error) {
      ref.read(storyProvider(id).notifier).set(before);
      ref.read(feedProvider.notifier).patch(before);
      state = error;
    }
  }
}

final likeProvider = NotifierProvider<Like, Object?>(Like.new);

/// A story as shown: liked too while its like waits in the queue.
StoryRow shown(Ref ref, StoryRow row) =>
    ref.watch(likeQueueProvider).contains(row.id) ? withLike(row) : row;

final shownRowsProvider = Provider<List<StoryRow>>(
  (ref) => [
    for (final r in ref.watch(feedProvider).value?.rows ?? const <StoryRow>[])
      shown(ref, r),
  ],
);

final shownDetailProvider = Provider<StoryRow?>((ref) {
  final id = ref.watch(openedProvider);
  if (id.isEmpty) return null;
  final row = ref.watch(storyProvider(id)).value;
  return row == null ? null : shown(ref, row);
});
// #endregion feature

/// The device storage as riverpod's `Storage`.
final class _DeviceStorage extends Storage<String, String> {
  _DeviceStorage(this.device);
  final DeviceStorage device;

  @override
  void deleteOutOfDate() {}

  @override
  PersistedData<String>? read(String key) {
    final value = device.values[key];
    return value == null ? null : PersistedData(value);
  }

  @override
  void write(String key, String value, StorageOptions options) =>
      device.values[key] = value;

  @override
  void delete(String key) => device.values.remove(key);
}

final class RiverpodFeed implements FeedHarness {
  RiverpodFeed() {
    _start();
  }

  @override
  final FakeStoryApi api = FakeStoryApi();
  final DeviceStorage _device = DeviceStorage();
  late ProviderContainer _c;
  final List<ProviderSubscription<Object?>> _subs = [];

  void _start() {
    _c = ProviderContainer(
      overrides: [
        apiProvider.overrideWithValue(api),
        storageProvider.overrideWithValue(_DeviceStorage(_device)),
      ],
    );
    _c.read(onlineProvider.notifier).set(api.online);
    // What the screen watches.
    _subs
      ..add(_c.listen(shownRowsProvider, (_, _) {}))
      ..add(_c.listen(shownDetailProvider, (_, _) {}))
      ..add(_c.listen(likeQueueProvider, (_, _) {}));
  }

  @override
  String get library => 'riverpod 3.5.0';

  @override
  void type(String text) => _c.read(searchTextProvider.notifier).set(text);

  @override
  void loadMore() => unawaited(_c.read(feedProvider.notifier).loadMore());

  @override
  void open(String id) => _c.read(openedProvider.notifier).set(id);

  @override
  void like() =>
      unawaited(_c.read(likeProvider.notifier).like(_c.read(openedProvider)));

  @override
  void setOnline(bool value) {
    api.online = value;
    _c.read(onlineProvider.notifier).set(value);
  }

  @override
  Future<void> restart() async {
    await dispose();
    _start();
  }

  @override
  FeedView get view {
    final feed = _c.read(feedProvider);
    return (
      query: _c.read(searchTextProvider),
      items: _c.read(shownRowsProvider),
      loading: feed.isLoading || (feed.value?.loadingMore ?? false),
      hasMore: feed.value?.hasMore ?? false,
      detail: _c.read(shownDetailProvider),
      likeError: _c.read(likeProvider),
    );
  }

  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      s.close();
    }
    _subs.clear();
    _c.dispose();
  }
}

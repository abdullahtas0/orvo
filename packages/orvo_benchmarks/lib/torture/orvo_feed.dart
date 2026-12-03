// The story feed with orvo (see spec.dart): `paged` for the list, `query`
// per story (the list row and the detail read the same one), `optimistic`
// for the like, `offlineQueue` for likes made offline, `restorable` for
// where the user was. Only the region between the markers is the feature.
import 'dart:async';

import 'package:orvo/collection.dart';
import 'package:orvo/core.dart';
import 'package:orvo/persist.dart';
import 'package:orvo/query.dart';
import 'package:orvo/restore.dart';

import 'spec.dart';

// #region feature
final storyApi = state<FakeStoryApi>((ref) => throw StateError('app sets it'));

final searchText = restorable(
  (ref) => '',
  id: 'query',
  codec: PersistCodec.string,
);
final opened = restorable(
  (ref) => '',
  id: 'opened',
  codec: PersistCodec.string,
);

final typeQuery = action(
  (ref, String text) => ref.set(searchText.to(text)),
  concurrency: const Concurrency.debounce(debounce),
);

/// One query per story: the list row and the detail show the same data.
final story = family(
  (String id) => query((ref) => ref.watch(storyApi).story(id), name: 'story'),
);

final feed = paged<int, String>((ref, page) async {
  ref.watch(online); // back online: load again
  final text = ref.watch(searchText);
  if (text.isEmpty) return const PageResult([]);
  final rows = await ref
      .watch(storyApi)
      .search(text, page, abort: ref.cancelSignal.whenCancelled);
  await Future.wait([for (final r in rows) ref.read(story(r.id).future)]);
  return PageResult([
    for (final r in rows) r.id,
  ], next: rows.length == pageSize ? page + 1 : null);
}, first: 1);

final sendLike = action((ref, String id) async {
  await ref.read(storyApi).like(id);
  ref.invalidate(story(id));
}, name: 'sendLike');

final likeQueue = offlineQueue(
  key: 'likes',
  actions: [sendLike.queued(id: 'like', codec: PersistCodec.string)],
);

final likeStory = action((ref, String id) async {
  if (!ref.read(online)) return ref.enqueue(likeQueue, sendLike, id);
  await ref.optimistic(
    story(id),
    (s) => s.liked ? s : (id: s.id, likes: s.likes + 1, liked: true),
    () => ref.read(storyApi).like(id),
  );
}, name: 'likeStory');

/// A story as shown: liked too while its like waits in the queue.
final shown = family(
  (String id) => derived<StoryRow?>((ref) {
    final s = ref.watch(story(id)).valueOrNull;
    final waiting = ref
        .watch(likeQueue.status)
        .pending
        .any((call) => call.argument == id);
    if (s == null || !waiting || s.liked) return s;
    return (id: s.id, likes: s.likes + 1, liked: true);
  }),
);
// #endregion feature

/// The device storage as orvo's store.
final class _DeviceStore implements PersistStore {
  _DeviceStore(this.device);
  final DeviceStorage device;

  @override
  String? read(String key) => device.values[key];

  @override
  Future<void> write(String key, String value) async =>
      device.values[key] = value;
}

final class OrvoFeed implements FeedHarness {
  OrvoFeed() {
    _start();
  }

  @override
  final FakeStoryApi api = FakeStoryApi();
  final DeviceStorage _device = DeviceStorage();
  final DeviceStorage _restoration = DeviceStorage();
  late OrvoContainer _c;
  final List<void Function()> _listeners = [];

  void _start() {
    _c = OrvoContainer(
      overrides: [
        storyApi.overrideWithValue(api),
        persistStore.overrideWithValue(_DeviceStore(_device)),
        restorationStore.overrideWithValue(_DeviceStore(_restoration)),
      ],
    );
    _c.set(online.to(api.online));
    // What the screen watches.
    _listeners
      ..add(_c.listen(feed, (_, _) {}))
      ..add(_c.listen(likeQueue.status, (_, _) {}));
  }

  @override
  String get library => 'orvo';

  @override
  void type(String text) => _c.run(typeQuery, text);

  @override
  void loadMore() => _c.loadMore(feed);

  @override
  void open(String id) {
    _c.set(opened.to(id));
    _listeners.add(_c.listen(shown(id), (_, _) {}));
  }

  @override
  void like() => _c.run(likeStory, _c.read(opened));

  @override
  void setOnline(bool value) {
    api.online = value;
    _c.set(online.to(value));
  }

  @override
  Future<void> restart() async {
    await dispose();
    _start();
    final id = _c.read(opened);
    if (id.isNotEmpty) open(id);
  }

  @override
  FeedView get view {
    final page = _c.read(feed);
    final id = _c.read(opened);
    return (
      query: _c.read(searchText),
      items: [
        for (final i in page.valueOrNull?.items ?? const <String>[])
          ?_c.read(shown(i)),
      ],
      loading:
          page is AsyncLoading || (page.valueOrNull?.isLoadingMore ?? false),
      hasMore: page.valueOrNull?.hasMore ?? false,
      detail: id.isEmpty ? null : _c.read(shown(id)),
      likeError: _c.read(likeStory).error,
    );
  }

  @override
  Future<void> dispose() async {
    for (final stop in _listeners) {
      stop();
    }
    _listeners.clear();
    _c.dispose();
  }
}

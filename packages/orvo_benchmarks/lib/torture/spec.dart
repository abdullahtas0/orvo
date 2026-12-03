// A feature from a real app, written with orvo, riverpod and bloc in each
// library's documented idiom, and checked by one behavior test
// (test/torture_test.dart). Results in packages/orvo/benchmark/RESULTS.md.
//
// The feature: a story feed.
// - Search: the query is applied once typing pauses for [debounce]; a
//   newer query aborts the request in flight, and its result is never
//   shown.
// - Infinite scroll: pages of [pageSize]; asking for more while a page
//   loads does nothing; the end is known; a new query starts again from
//   the first page.
// - Detail and like: liking the open story shows at once in the detail and
//   in the list row; if the server refuses, both go back and the error is
//   shown.
// - Offline: a like made offline shows as liked at once, is stored, and is
//   sent when the connection is back, also after the app was killed.
// - Process death: after a restart the app is where the user left it: the
//   same query, the same open story.
import 'dart:async';

/// The quiet period before a query is applied.
const debounce = Duration(milliseconds: 40);

/// Stories per page.
const pageSize = 3;

/// Stories per query: pages of 3, 3 and 1.
const resultsPerQuery = 7;

/// A story as the screen shows it.
typedef StoryRow = ({String id, int likes, bool liked});

/// What the screen shows.
typedef FeedView = ({
  String query,
  List<StoryRow> items,
  bool loading,
  bool hasMore,
  StoryRow? detail,
  Object? likeError,
});

/// The network is down.
final class OfflineError implements Exception {
  const OfflineError();

  @override
  String toString() => 'offline';
}

/// A story backend: search pages, a story, a like. Every call is logged;
/// searches can be aborted like an HTTP request.
final class FakeStoryApi {
  FakeStoryApi();

  /// How long a search takes.
  Duration searchLatency = const Duration(milliseconds: 150);

  /// How long loading a story takes.
  Duration storyLatency = const Duration(milliseconds: 60);

  /// How long a like takes.
  Duration likeLatency = const Duration(milliseconds: 60);

  bool online = true;

  /// How many of the next likes the server refuses.
  int failLikes = 0;

  /// `search flu 1`, `story flu-2`, `like flu-2`.
  final List<String> requests = [];
  final List<String> aborted = [];

  /// Stories the server has a like for.
  final Set<String> liked = {};

  StoryRow row(String id) {
    final base = int.parse(id.split('-').last);
    final liked = this.liked.contains(id);
    return (id: id, likes: base + (liked ? 1 : 0), liked: liked);
  }

  Future<List<StoryRow>> search(
    String query,
    int page, {
    required Future<void> abort,
  }) {
    final name = 'search $query $page';
    if (!online) return Future.error(const OfflineError());
    requests.add(name);
    final result = Completer<List<StoryRow>>();
    final timer = Timer(searchLatency, () {
      if (result.isCompleted) return;
      final first = (page - 1) * pageSize + 1;
      final last = (first + pageSize - 1).clamp(0, resultsPerQuery);
      result.complete([for (var n = first; n <= last; n++) row('$query-$n')]);
    });
    abort.then((_) {
      if (result.isCompleted) return;
      timer.cancel();
      aborted.add(name);
      result.completeError(StateError('aborted'));
    });
    return result.future;
  }

  Future<StoryRow> story(String id) {
    if (!online) return Future.error(const OfflineError());
    requests.add('story $id');
    return Future.delayed(storyLatency, () => row(id));
  }

  Future<void> like(String id) async {
    if (!online) throw const OfflineError();
    requests.add('like $id');
    await Future<void>.delayed(likeLatency);
    if (!online) throw const OfflineError();
    if (failLikes > 0) {
      failLikes--;
      throw StateError('like refused');
    }
    liked.add(id);
  }
}

/// What survives the process, like shared_preferences.
final class DeviceStorage {
  final Map<String, String> values = {};
}

/// The same interface over each implementation, for the shared test.
abstract interface class FeedHarness {
  String get library;
  FakeStoryApi get api;
  void type(String text);
  void loadMore();
  void open(String id);
  void like();
  void setOnline(bool online);

  /// The OS kills the app and the user opens it again: everything in memory
  /// is gone; [api] and the device storage stay.
  Future<void> restart();
  FeedView get view;
  Future<void> dispose();
}

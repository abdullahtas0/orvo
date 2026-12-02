import 'dart:async';

import 'package:orvo/orvo.dart';

import 'api.dart';
import 'model.dart';

/// An in-memory Hacker News for tests and offline demos.
///
/// Every request takes [latency]. Requests can be made to fail with
/// [failNext], and [cancelled] counts requests stopped by their
/// [CancelSignal].
final class FakeHnApi implements HnApi {
  FakeHnApi({
    this.latency = const Duration(milliseconds: 20),
    int stories = 65,
    DateTime? now,
  }) : now = now ?? DateTime.utc(2026, 12, 2, 12) {
    for (var i = 1; i <= stories; i++) {
      final id = 1000 + i;
      final kids = [for (var c = 0; c < i % 4; c++) 5000 + i * 10 + c];
      items[id] = Item(
        id: id,
        type: 'story',
        time: this.now.subtract(Duration(minutes: i * 7)),
        by: 'user$i',
        title: 'Story $i${i == 3 ? ' about Flutter' : ''}',
        url: 'https://example.com/$i',
        score: 300 - i,
        descendants: kids.length * 2,
        kids: kids,
      );
      for (final kid in kids) {
        final reply = kid * 10;
        items[kid] = Item(
          id: kid,
          type: 'comment',
          time: this.now.subtract(const Duration(minutes: 3)),
          by: 'commenter$kid',
          text: 'Comment $kid with <i>markup</i> &amp; entities',
          kids: [reply],
        );
        items[reply] = Item(
          id: reply,
          type: 'comment',
          time: this.now.subtract(const Duration(minutes: 1)),
          by: 'replier$reply',
          text: 'Reply $reply',
        );
      }
    }
    feeds[Feed.top] = [for (var i = 1; i <= stories; i++) 1000 + i];
    feeds[Feed.newest] = feeds[Feed.top]!.reversed.toList();
    feeds[Feed.best] = feeds[Feed.top]!.take(5).toList();
    feeds[Feed.ask] = const [];
    feeds[Feed.show] = [1003];
  }

  Duration latency;
  final DateTime now;
  final Map<int, Item> items = {};
  final Map<Feed, List<int>> feeds = {};

  /// Request log, like `item/1001`, `feed/top`, `search/ada`.
  final List<String> requests = [];

  /// Requests stopped by their cancel signal.
  final List<String> cancelled = [];

  Object? _failure;
  int _failures = 0;

  /// Makes the next [count] requests fail with [error].
  void failNext(Object error, {int count = 1}) {
    _failure = error;
    _failures = count;
  }

  Future<T> _respond<T>(String name, T Function() value, CancelSignal? cancel) {
    requests.add(name);
    if (_failures > 0) {
      _failures--;
      final error = _failure!;
      return Future<T>.delayed(latency, () => throw error);
    }
    final result = Completer<T>();
    final timer = Timer(latency, () {
      if (!result.isCompleted) result.complete(value());
    });
    cancel?.onCancel(() {
      if (result.isCompleted) return;
      timer.cancel();
      cancelled.add(name);
      result.completeError(const HnApiException('aborted'));
    });
    return result.future;
  }

  @override
  Future<List<int>> feedIds(Feed feed, {CancelSignal? cancel}) =>
      _respond('feed/${feed.name}', () => List.of(feeds[feed]!), cancel);

  @override
  Future<Item?> item(int id, {CancelSignal? cancel}) =>
      _respond('item/$id', () => items[id], cancel);

  @override
  Future<List<SearchHit>> search(String query, {CancelSignal? cancel}) =>
      _respond('search/$query', () {
        final q = query.toLowerCase();
        return [
          for (final item in items.values)
            if (item.title?.toLowerCase().contains(q) ?? false)
              SearchHit(
                id: item.id,
                title: item.title!,
                url: item.url,
                author: item.by,
                points: item.score,
                comments: item.descendants,
                createdAt: item.time,
              ),
        ];
      }, cancel);
}

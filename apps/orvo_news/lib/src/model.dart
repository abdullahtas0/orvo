/// Hacker News data types, parsed from the official API
/// (https://github.com/HackerNews/API) and the Algolia search API
/// (https://hn.algolia.com/api).
library;

/// A story list on Hacker News.
enum Feed {
  top('topstories', 'Top'),
  newest('newstories', 'New'),
  best('beststories', 'Best'),
  ask('askstories', 'Ask'),
  show('showstories', 'Show');

  const Feed(this.path, this.label);

  /// The API path without `.json`.
  final String path;

  /// The tab label.
  final String label;
}

/// A story, comment, job or poll.
final class Item {
  const Item({
    required this.id,
    required this.type,
    required this.time,
    this.by,
    this.title,
    this.url,
    this.text,
    this.score = 0,
    this.descendants = 0,
    this.kids = const [],
    this.deleted = false,
    this.dead = false,
  });

  /// Parses an item. Throws [FormatException] if `id` or `time` is missing.
  factory Item.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final time = json['time'];
    if (id is! int || time is! int) {
      throw FormatException('Item without id or time', json);
    }
    return Item(
      id: id,
      type: json['type'] as String? ?? 'story',
      time: DateTime.fromMillisecondsSinceEpoch(time * 1000, isUtc: true),
      by: json['by'] as String?,
      title: json['title'] as String?,
      url: json['url'] as String?,
      text: json['text'] as String?,
      score: json['score'] as int? ?? 0,
      descendants: json['descendants'] as int? ?? 0,
      kids: [...?(json['kids'] as List<Object?>?)?.cast<int>()],
      deleted: json['deleted'] as bool? ?? false,
      dead: json['dead'] as bool? ?? false,
    );
  }

  final int id;
  final String type;
  final DateTime time;
  final String? by;
  final String? title;
  final String? url;

  /// HTML, for comments and Ask HN posts.
  final String? text;
  final int score;

  /// Total comment count of a story.
  final int descendants;

  /// Direct replies, in ranked order.
  final List<int> kids;
  final bool deleted;
  final bool dead;

  /// Whether the item should be shown at all.
  bool get visible => !deleted && !dead;

  /// The host of [url], without `www.`.
  String? get host {
    final uri = url == null ? null : Uri.tryParse(url!);
    final host = uri?.host;
    if (host == null || host.isEmpty) return null;
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'type': type,
    'time': time.millisecondsSinceEpoch ~/ 1000,
    'by': ?by,
    'title': ?title,
    'url': ?url,
    'text': ?text,
    'score': score,
    'descendants': descendants,
    if (kids.isNotEmpty) 'kids': kids,
    if (deleted) 'deleted': true,
    if (dead) 'dead': true,
  };

  @override
  bool operator ==(Object other) =>
      other is Item &&
      other.id == id &&
      other.score == score &&
      other.descendants == descendants &&
      other.title == title &&
      other.text == text &&
      other.deleted == deleted &&
      other.dead == dead &&
      _listEquals(other.kids, kids);

  @override
  int get hashCode => Object.hash(id, score, descendants, title, kids.length);

  @override
  String toString() => 'Item($id, ${title ?? type})';
}

/// One search result.
final class SearchHit {
  const SearchHit({
    required this.id,
    required this.title,
    required this.createdAt,
    this.url,
    this.author,
    this.points = 0,
    this.comments = 0,
  });

  /// Parses an Algolia hit. Throws [FormatException] on a malformed hit.
  factory SearchHit.fromJson(Map<String, Object?> json) {
    final id = int.tryParse('${json['objectID']}');
    final createdAt = json['created_at_i'];
    if (id == null || createdAt is! int) {
      throw FormatException('Search hit without id or date', json);
    }
    return SearchHit(
      id: id,
      title: json['title'] as String? ?? '(untitled)',
      url: json['url'] as String?,
      author: json['author'] as String?,
      points: json['points'] as int? ?? 0,
      comments: json['num_comments'] as int? ?? 0,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        createdAt * 1000,
        isUtc: true,
      ),
    );
  }

  final int id;
  final String title;
  final String? url;
  final String? author;
  final int points;
  final int comments;
  final DateTime createdAt;
}

/// The loaded part of a feed.
final class FeedPage {
  const FeedPage(this.stories, {required this.total});

  /// Stories in feed order; deleted or missing ones are left out.
  final List<Item> stories;

  /// How many ids the feed has.
  final int total;

  /// Whether more stories can be loaded.
  bool hasMoreThan(int shown) => shown < total;
}

bool _listEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// "5m", "3h", "2d": how long ago [time] was, relative to [now].
String ago(DateTime time, DateTime now) {
  final d = now.difference(time);
  if (d.inMinutes < 1) return 'now';
  if (d.inHours < 1) return '${d.inMinutes}m';
  if (d.inDays < 1) return '${d.inHours}h';
  if (d.inDays < 365) return '${d.inDays}d';
  return '${d.inDays ~/ 365}y';
}

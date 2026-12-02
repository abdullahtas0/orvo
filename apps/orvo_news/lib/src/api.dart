import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:orvo/orvo.dart';

import 'model.dart';

/// A failed request, with a message that can be shown to the user.
final class HnApiException implements Exception {
  const HnApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Access to Hacker News. Every call stops its request when `cancel` fires.
abstract interface class HnApi {
  Future<List<int>> feedIds(Feed feed, {CancelSignal? cancel});

  /// Null if the item does not exist.
  Future<Item?> item(int id, {CancelSignal? cancel});

  Future<List<SearchHit>> search(String query, {CancelSignal? cancel});
}

/// [HnApi] over HTTP, using the official API and Algolia search.
final class HttpHnApi implements HnApi {
  HttpHnApi(this._client, {this.timeout = const Duration(seconds: 15)});

  final http.Client _client;
  final Duration timeout;

  /// How many requests have been sent; for tests and the debug overlay.
  int requests = 0;

  static final _hn = Uri.parse('https://hacker-news.firebaseio.com/v0/');
  static final _algolia = Uri.parse('https://hn.algolia.com/api/v1/');

  @override
  Future<List<int>> feedIds(Feed feed, {CancelSignal? cancel}) async {
    final json = await _get(_hn.resolve('${feed.path}.json'), cancel);
    if (json is! List) throw const HnApiException('Unexpected feed response');
    return json.cast<int>();
  }

  @override
  Future<Item?> item(int id, {CancelSignal? cancel}) async {
    final json = await _get(_hn.resolve('item/$id.json'), cancel);
    if (json == null) return null;
    if (json is! Map<String, Object?>) {
      throw const HnApiException('Unexpected item response');
    }
    return Item.fromJson(json);
  }

  @override
  Future<List<SearchHit>> search(String query, {CancelSignal? cancel}) async {
    final uri = _algolia
        .resolve('search')
        .replace(
          queryParameters: {
            'query': query,
            'tags': 'story',
            'hitsPerPage': '30',
          },
        );
    final json = await _get(uri, cancel);
    final hits = json is Map<String, Object?> ? json['hits'] : null;
    if (hits is! List) throw const HnApiException('Unexpected search response');
    return [
      for (final hit in hits.cast<Map<String, Object?>>())
        SearchHit.fromJson(hit),
    ];
  }

  Future<Object?> _get(Uri uri, CancelSignal? cancel) async {
    requests++;
    final request = http.AbortableRequest(
      'GET',
      uri,
      abortTrigger: cancel?.whenCancelled,
    );
    final http.Response response;
    try {
      response = await http.Response.fromStream(await _client.send(request))
          .timeout(timeout);
    } on http.RequestAbortedException {
      rethrow;
    } on TimeoutException {
      throw const HnApiException('The request timed out');
    } on http.ClientException catch (e) {
      throw HnApiException('Network error: ${e.message}');
    }
    if (response.statusCode != 200) {
      throw HnApiException('HTTP ${response.statusCode} from ${uri.host}');
    }
    return jsonDecode(response.body);
  }
}

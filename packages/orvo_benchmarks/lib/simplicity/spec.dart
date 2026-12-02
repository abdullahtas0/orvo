// One feature, written with orvo, riverpod and bloc in each library's
// documented idiom, to measure how much code it takes
// (test/simplicity_test.dart, packages/orvo/benchmark/RESULTS.md).
//
// The feature: a search box.
// - The query is applied once typing pauses for [debounce].
// - A newer query aborts the request in flight (the abort hook runs): when
//   it is applied (orvo, bloc) or already on the keystroke (riverpod, whose
//   provider rebuilds and is disposed on every change).
// - Results already shown stay visible while the next query loads.
// - An error is shown; the results already shown stay.
// - An empty query shows no results and sends no request.
import 'dart:async';

/// The quiet period before a query is applied.
const debounce = Duration(milliseconds: 40);

/// What the search box shows.
typedef SearchView = ({List<String> results, bool loading, Object? error});

/// A search backend whose requests can be aborted, like an HTTP client.
final class FakeSearchApi {
  FakeSearchApi({this.latency = const Duration(milliseconds: 150)});

  final Duration latency;
  final List<String> requests = [];
  final List<String> aborted = [];

  Future<List<String>> search(String query, {required Future<void> abort}) {
    requests.add(query);
    final result = Completer<List<String>>();
    final timer = Timer(latency, () {
      if (result.isCompleted) return;
      if (query == 'boom') {
        result.completeError(StateError('search failed'));
      } else {
        result.complete(['$query-1', '$query-2']);
      }
    });
    abort.then((_) {
      if (result.isCompleted) return;
      timer.cancel();
      aborted.add(query);
      result.completeError(StateError('aborted'));
    });
    return result.future;
  }
}

/// The same interface over each implementation, for the shared test.
abstract interface class SearchHarness {
  String get library;
  FakeSearchApi get api;
  void type(String text);
  SearchView get view;
  Future<void> dispose();
}

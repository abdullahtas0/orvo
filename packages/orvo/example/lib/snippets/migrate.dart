// Snippets used in README.md and skills/ (see counter.dart).
import 'package:orvo/orvo.dart';

// #region migrate
// Before (bloc): a SearchBloc with an `on<QueryChanged>` handler using
// `restartable()`, and a `results` field in its state.
// After (orvo): one state per field, one action per event.
class SearchApi {
  Future<List<String>> search(String q, {required CancelSignal cancel}) async =>
      [q];
}

final searchApi = state((ref) => SearchApi(), name: 'searchApi');
final results = state((ref) => const <String>[], name: 'results');

final queryChanged = action(
  (ref, String q) async {
    final found = await ref.read(searchApi).search(q, cancel: ref.cancelSignal);
    ref.set(results.to(found));
  },
  concurrency: Concurrency.restart,
  name: 'queryChanged',
);
// #endregion migrate

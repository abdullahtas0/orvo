// The search feature with orvo (see spec.dart). Only the region between the
// markers is the feature; the harness below adapts it for the shared test.
import 'package:orvo/core.dart';

import 'spec.dart';

// #region feature
final searchApi = state((ref) => FakeSearchApi());
final query = state((ref) => '');

final typeQuery = action(
  (ref, String text) => ref.set(query.to(text)),
  concurrency: const Concurrency.debounce(debounce),
);

final results = asyncDerived((ref) async {
  final text = ref.watch(query);
  if (text.isEmpty) return const <String>[];
  return ref
      .watch(searchApi)
      .search(text, abort: ref.cancelSignal.whenCancelled);
});
// #endregion feature

final class OrvoSearch implements SearchHarness {
  OrvoSearch() {
    container.listen(results, (_, _) {});
  }

  final container = OrvoContainer();

  @override
  String get library => 'orvo';

  @override
  FakeSearchApi get api => container.read(searchApi);

  @override
  void type(String text) => container.run(typeQuery, text);

  @override
  SearchView get view {
    final value = container.read(results);
    return (
      results: value.valueOrNull ?? const [],
      loading: value.isLoading,
      error: value.error,
    );
  }

  @override
  Future<void> dispose() async => container.dispose();
}

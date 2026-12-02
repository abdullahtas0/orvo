// The search feature with riverpod 3.5.0 (see spec.dart), following the
// debounce and cancel recipe of the riverpod docs
// (riverpod@a16873f97a:website/docs/how_to/cancel/detail_screen_debounce/raw.dart).
// Only the region between the markers is the feature.
import 'dart:async';

import 'package:riverpod/riverpod.dart';

import 'spec.dart';

// #region feature
final searchApiProvider = Provider((ref) => FakeSearchApi());

class QueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void type(String text) => state = text;
}

final queryProvider = NotifierProvider<QueryNotifier, String>(
  QueryNotifier.new,
);

final resultsProvider = FutureProvider<List<String>>((ref) async {
  final text = ref.watch(queryProvider);
  var didDispose = false;
  final abort = Completer<void>();
  ref.onDispose(() {
    didDispose = true;
    abort.complete();
  });
  await Future<void>.delayed(debounce);
  if (didDispose) throw Exception('Cancelled');
  if (text.isEmpty) return const [];
  return ref.watch(searchApiProvider).search(text, abort: abort.future);
});
// #endregion feature

final class RiverpodSearch implements SearchHarness {
  RiverpodSearch() {
    container.listen(resultsProvider, (_, _) {});
  }

  final container = ProviderContainer();

  @override
  String get library => 'riverpod 3.5.0';

  @override
  FakeSearchApi get api => container.read(searchApiProvider);

  @override
  void type(String text) => container.read(queryProvider.notifier).type(text);

  @override
  SearchView get view {
    final value = container.read(resultsProvider);
    return (
      results: value.value ?? const [],
      loading: value.isLoading,
      error: value.hasError ? value.error : null,
    );
  }

  @override
  Future<void> dispose() async => container.dispose();
}

import 'package:orvo/core.dart';

import '../spec.dart';

final _api = state<SearchApi>((ref) => throw StateError('set by the feature'));
final _text = state((ref) => '');

final _type = action(
  (ref, String text) => ref.set(_text.to(text)),
  concurrency: const Concurrency.debounce(Duration(milliseconds: 100)),
);

final _results = asyncDerived((ref) async {
  final text = ref.watch(_text);
  if (text.isEmpty) return const <String>[];
  return ref.watch(_api).search(text);
});

SearchFeature createFeature(SearchApi api) => _Search(api);

class _Search implements SearchFeature {
  _Search(SearchApi api)
    : _c = OrvoContainer(overrides: [_api.overrideWithValue(api)]) {
    _c.listen(_results, (_, _) {});
  }

  final OrvoContainer _c;

  @override
  void type(String text) => _c.run(_type, text);

  @override
  List<String> get results => _c.read(_results).valueOrNull ?? const [];

  @override
  bool get loading => _c.read(_results).isLoading;

  @override
  Object? get error => _c.read(_results).error;

  @override
  void dispose() => _c.dispose();
}

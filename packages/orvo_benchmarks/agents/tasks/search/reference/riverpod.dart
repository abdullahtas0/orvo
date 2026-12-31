import 'dart:async';

import 'package:riverpod/riverpod.dart';

import '../spec.dart';

final _api = Provider<SearchApi>((ref) => throw StateError('set below'));

class _Text extends Notifier<String> {
  Timer? _timer;

  @override
  String build() {
    ref.onDispose(() => _timer?.cancel());
    return '';
  }

  void type(String text) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 100), () => state = text);
  }
}

final _text = NotifierProvider<_Text, String>(_Text.new);

final _results = FutureProvider<List<String>>((ref) async {
  final text = ref.watch(_text);
  return text.isEmpty ? const [] : ref.watch(_api).search(text);
}, retry: (_, _) => null);

SearchFeature createFeature(SearchApi api) => _Search(api);

class _Search implements SearchFeature {
  _Search(SearchApi api)
    : _c = ProviderContainer(overrides: [_api.overrideWithValue(api)]) {
    _c.listen(_results, (_, _) {});
  }

  final ProviderContainer _c;

  @override
  void type(String text) => _c.read(_text.notifier).type(text);

  @override
  List<String> get results => _c.read(_results).value ?? const [];

  @override
  bool get loading => _c.read(_results).isLoading;

  @override
  Object? get error => _c.read(_results).error;

  @override
  void dispose() => _c.dispose();
}

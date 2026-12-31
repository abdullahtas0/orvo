// The usual mistake: debounced, but every answer is applied.
import 'dart:async';

import '../spec.dart';

SearchFeature createFeature(SearchApi api) => _Search(api);

class _Search implements SearchFeature {
  _Search(this.api);

  final SearchApi api;
  Timer? _timer;

  @override
  List<String> results = const [];
  @override
  bool loading = false;
  @override
  Object? error;

  @override
  void type(String text) {
    _timer?.cancel();
    if (text.isEmpty) {
      results = const [];
      return;
    }
    _timer = Timer(const Duration(milliseconds: 100), () async {
      loading = true;
      error = null;
      try {
        results = await api.search(text);
      } on Object catch (e) {
        error = e;
      }
      loading = false;
    });
  }

  @override
  void dispose() => _timer?.cancel();
}

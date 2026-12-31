import 'dart:async';

/// The server.
abstract interface class SearchApi {
  Future<List<String>> search(String text);
}

/// What the search screen needs.
abstract interface class SearchFeature {
  void type(String text);
  List<String> get results;
  bool get loading;
  Object? get error;
  FutureOr<void> dispose();
}

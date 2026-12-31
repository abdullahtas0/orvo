import 'dart:async';

/// The server.
abstract interface class LikeApi {
  /// Sets whether the user likes [post]. Fails if the server refuses.
  Future<void> setLiked(String post, bool liked);
}

/// What the list of posts needs.
abstract interface class LikeFeature {
  void toggle(String post);
  bool isLiked(String post);
  int get likedCount;
  Object? get error;
  FutureOr<void> dispose();
}

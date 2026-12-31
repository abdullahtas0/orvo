// The usual mistakes: a failure restores the whole old set, and two quick
// taps race each other.
import '../spec.dart';

LikeFeature createFeature(LikeApi api) => _Like(api);

class _Like implements LikeFeature {
  _Like(this.api);

  final LikeApi api;
  Set<String> _liked = {};

  @override
  Object? error;

  @override
  Future<void> toggle(String post) async {
    final before = _liked;
    final like = !before.contains(post);
    _liked = like ? {...before, post} : ({...before}..remove(post));
    try {
      await api.setLiked(post, like);
    } on Object catch (e) {
      _liked = before;
      error = e;
    }
  }

  @override
  bool isLiked(String post) => _liked.contains(post);

  @override
  int get likedCount => _liked.length;

  @override
  void dispose() {}
}

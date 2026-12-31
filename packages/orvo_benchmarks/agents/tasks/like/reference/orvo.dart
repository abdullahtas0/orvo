import 'package:orvo/core.dart';

import '../spec.dart';

final _api = state<LikeApi>((ref) => throw StateError('set by the feature'));

/// What the screen shows, and what the server has.
final _shown = state((ref) => const <String>{});
final _confirmed = state((ref) => const <String>{});

Set<String> _with(Set<String> posts, String post, {required bool liked}) =>
    liked ? {...posts, post} : ({...posts}..remove(post));

/// Posts whose like is on its way.
final _busy = state((ref) => const <String>{});

/// Shows the tap, then sends the post's like until the server has what the
/// screen shows. A tap while the post is on its way is picked up by that run.
final _toggle = action((ref, String post) async {
  ref.update(_shown, (s) => _with(s, post, liked: !s.contains(post)));
  if (ref.read(_busy).contains(post)) return;
  ref.update(_busy, (b) => _with(b, post, liked: true));
  try {
    while (true) {
      final want = ref.read(_shown).contains(post);
      if (want == ref.read(_confirmed).contains(post)) return;
      await ref.read(_api).setLiked(post, want);
      ref.update(_confirmed, (c) => _with(c, post, liked: want));
    }
  } on Object {
    final had = ref.read(_confirmed).contains(post);
    ref.update(_shown, (s) => _with(s, post, liked: had));
    rethrow;
  } finally {
    ref.update(_busy, (b) => _with(b, post, liked: false));
  }
}, concurrency: Concurrency.concurrent);

LikeFeature createFeature(LikeApi api) => _Like(api);

class _Like implements LikeFeature {
  _Like(LikeApi api)
    : _c = OrvoContainer(overrides: [_api.overrideWithValue(api)]);

  final OrvoContainer _c;

  @override
  void toggle(String post) => _c.run(_toggle, post);

  @override
  bool isLiked(String post) => _c.read(_shown).contains(post);

  @override
  int get likedCount => _c.read(_shown).length;

  @override
  Object? get error => _c.read(_toggle).error;

  @override
  void dispose() => _c.dispose();
}

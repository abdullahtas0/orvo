import 'package:riverpod/riverpod.dart';

import '../spec.dart';

final _api = Provider<LikeApi>((ref) => throw StateError('set below'));

typedef _State = ({Set<String> shown, Object? error});

class _LikeNotifier extends Notifier<_State> {
  final _confirmed = <String>{};
  final _busy = <String>{};

  @override
  _State build() => (shown: const {}, error: null);

  void _show(String post, bool liked, Object? error) => state = (
    shown: liked ? {...state.shown, post} : ({...state.shown}..remove(post)),
    error: error,
  );

  Future<void> toggle(String post) async {
    _show(post, !state.shown.contains(post), state.error);
    if (!_busy.add(post)) return;
    while (state.shown.contains(post) != _confirmed.contains(post)) {
      final want = state.shown.contains(post);
      try {
        await ref.read(_api).setLiked(post, want);
        want ? _confirmed.add(post) : _confirmed.remove(post);
      } on Object catch (error) {
        if (ref.mounted) _show(post, _confirmed.contains(post), error);
      }
      if (!ref.mounted) return;
    }
    _busy.remove(post);
  }
}

final _likes = NotifierProvider<_LikeNotifier, _State>(_LikeNotifier.new);

LikeFeature createFeature(LikeApi api) => _Like(api);

class _Like implements LikeFeature {
  _Like(LikeApi api)
    : _c = ProviderContainer(overrides: [_api.overrideWithValue(api)]);

  final ProviderContainer _c;

  @override
  void toggle(String post) => _c.read(_likes.notifier).toggle(post);

  @override
  bool isLiked(String post) => _c.read(_likes).shown.contains(post);

  @override
  int get likedCount => _c.read(_likes).shown.length;

  @override
  Object? get error => _c.read(_likes).error;

  @override
  void dispose() => _c.dispose();
}

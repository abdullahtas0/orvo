import 'package:bloc/bloc.dart';

import '../spec.dart';

typedef _State = ({Set<String> shown, Object? error});

class _LikeCubit extends Cubit<_State> {
  _LikeCubit(this.api) : super((shown: const {}, error: null));

  final LikeApi api;
  final _confirmed = <String>{};
  final _busy = <String>{};

  void _show(String post, bool liked, Object? error) => emit((
    shown: liked ? {...state.shown, post} : ({...state.shown}..remove(post)),
    error: error,
  ));

  Future<void> toggle(String post) async {
    _show(post, !state.shown.contains(post), state.error);
    if (!_busy.add(post)) return;
    while (state.shown.contains(post) != _confirmed.contains(post)) {
      final want = state.shown.contains(post);
      try {
        await api.setLiked(post, want);
        want ? _confirmed.add(post) : _confirmed.remove(post);
      } on Object catch (error) {
        if (!isClosed) _show(post, _confirmed.contains(post), error);
      }
      if (isClosed) return;
    }
    _busy.remove(post);
  }
}

LikeFeature createFeature(LikeApi api) => _Like(api);

class _Like implements LikeFeature {
  _Like(LikeApi api) : _cubit = _LikeCubit(api);

  final _LikeCubit _cubit;

  @override
  void toggle(String post) => _cubit.toggle(post);

  @override
  bool isLiked(String post) => _cubit.state.shown.contains(post);

  @override
  int get likedCount => _cubit.state.shown.length;

  @override
  Object? get error => _cubit.state.error;

  @override
  Future<void> dispose() => _cubit.close();
}

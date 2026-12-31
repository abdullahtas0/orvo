import 'package:bloc/bloc.dart';
import 'package:stream_transform/stream_transform.dart';

import '../spec.dart';

typedef _State = ({List<String> results, bool loading, Object? error});

class _SearchBloc extends Bloc<String, _State> {
  _SearchBloc(this.api)
    : super((results: const [], loading: false, error: null)) {
    on<String>(
      _search,
      transformer: (events, mapper) =>
          events.debounce(const Duration(milliseconds: 100)).switchMap(mapper),
    );
  }

  final SearchApi api;

  Future<void> _search(String text, Emitter<_State> emit) async {
    if (text.isEmpty) {
      return emit((results: const [], loading: false, error: null));
    }
    emit((results: state.results, loading: true, error: null));
    try {
      final results = await api.search(text);
      emit((results: results, loading: false, error: null));
    } on Object catch (error) {
      emit((results: state.results, loading: false, error: error));
    }
  }
}

SearchFeature createFeature(SearchApi api) => _Search(api);

class _Search implements SearchFeature {
  _Search(SearchApi api) : _bloc = _SearchBloc(api);

  final _SearchBloc _bloc;

  @override
  void type(String text) => _bloc.add(text);

  @override
  List<String> get results => _bloc.state.results;

  @override
  bool get loading => _bloc.state.loading;

  @override
  Object? get error => _bloc.state.error;

  @override
  Future<void> dispose() => _bloc.close();
}

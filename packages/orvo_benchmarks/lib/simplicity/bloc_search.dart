// The search feature with bloc 9.2.1 (see spec.dart), following bloc's
// search example: a debounce transformer from package:stream_transform
// (bloc@85beeb3dc2:examples/github_search/common_github_search/lib/src/
// github_search_bloc/github_search_bloc.dart:7-8). bloc has no hook to abort
// I/O when a handler is superseded, so the abort is kept by hand. Only the
// region between the markers is the feature.
import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:stream_transform/stream_transform.dart';

import 'spec.dart';

// #region feature
EventTransformer<E> debounced<E>(Duration duration) =>
    (events, mapper) => events.debounce(duration).switchMap(mapper);

final class QueryChanged {
  const QueryChanged(this.text);
  final String text;
}

final class SearchState {
  const SearchState({
    this.results = const [],
    this.loading = false,
    this.error,
  });

  final List<String> results;
  final bool loading;
  final Object? error;
}

class SearchBloc extends Bloc<QueryChanged, SearchState> {
  SearchBloc(this.api) : super(const SearchState()) {
    on<QueryChanged>(_onQuery, transformer: debounced(debounce));
  }

  final FakeSearchApi api;
  Completer<void>? _abort;

  Future<void> _onQuery(QueryChanged event, Emitter<SearchState> emit) async {
    _abort?.complete();
    final abort = _abort = Completer<void>();
    if (event.text.isEmpty) return emit(const SearchState());
    emit(SearchState(results: state.results, loading: true));
    try {
      final results = await api.search(event.text, abort: abort.future);
      emit(SearchState(results: results));
    } catch (error) {
      if (abort.isCompleted) return;
      emit(SearchState(results: state.results, error: error));
    }
  }

  @override
  Future<void> close() {
    _abort?.complete();
    return super.close();
  }
}
// #endregion feature

final class BlocSearch implements SearchHarness {
  BlocSearch() : bloc = SearchBloc(FakeSearchApi());

  final SearchBloc bloc;

  @override
  String get library => 'bloc 9.2.1';

  @override
  FakeSearchApi get api => bloc.api;

  @override
  void type(String text) => bloc.add(QueryChanged(text));

  @override
  SearchView get view => (
    results: bloc.state.results,
    loading: bloc.state.loading,
    error: bloc.state.error,
  );

  @override
  Future<void> dispose() => bloc.close();
}

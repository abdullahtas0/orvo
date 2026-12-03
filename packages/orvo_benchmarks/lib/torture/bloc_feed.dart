// The story feed with bloc 9.2.1 (see spec.dart), in bloc's idioms:
// - debounce and switchMap from package:stream_transform, as in bloc's
//   search example (bloc@85beeb3dc2:examples/github_search/
//   common_github_search/lib/src/github_search_bloc/github_search_bloc.dart:7-8);
// - `droppable()` from bloc_concurrency for loading more;
// - a repository stream for blocs that must agree on a story (bloc's
//   recommended way to share data between blocs);
// - hydrated_bloc 11.0.1 for state that survives the process.
// bloc has no offline queue and no optimistic helper, so both are written
// by hand. Only the region between the markers is the feature.
import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:stream_transform/stream_transform.dart';

import 'spec.dart';

// #region feature
EventTransformer<E> debounced<E>(Duration duration) =>
    (events, mapper) => events.debounce(duration).switchMap(mapper);

StoryRow withLike(StoryRow s) =>
    s.liked ? s : (id: s.id, likes: s.likes + 1, liked: true);

StoryRow shown(StoryRow row, List<String> pending) =>
    pending.contains(row.id) ? withLike(row) : row;

/// Shares story changes between the blocs that show a story.
class StoryRepository {
  StoryRepository(this.api);
  final FakeStoryApi api;
  final _updates = StreamController<StoryRow>.broadcast(sync: true);
  Stream<StoryRow> get updates => _updates.stream;
  void publish(StoryRow row) => _updates.add(row);
  Future<void> dispose() => _updates.close();
}

class ConnectivityCubit extends Cubit<bool> {
  ConnectivityCubit() : super(true);
  void set(bool online) => emit(online);
}

sealed class FeedEvent {
  const FeedEvent();
}

final class QueryChanged extends FeedEvent {
  const QueryChanged(this.text);
  final String text;
}

final class LoadMore extends FeedEvent {
  const LoadMore();
}

final class RowUpdated extends FeedEvent {
  const RowUpdated(this.row);
  final StoryRow row;
}

final class FeedState {
  const FeedState({
    this.query = '',
    this.rows = const [],
    this.page = 0,
    this.hasMore = false,
    this.loading = false,
  });

  final String query;
  final List<StoryRow> rows;
  final int page;
  final bool hasMore;
  final bool loading;

  FeedState copyWith({
    String? query,
    List<StoryRow>? rows,
    int? page,
    bool? hasMore,
    bool? loading,
  }) => FeedState(
    query: query ?? this.query,
    rows: rows ?? this.rows,
    page: page ?? this.page,
    hasMore: hasMore ?? this.hasMore,
    loading: loading ?? this.loading,
  );
}

class FeedBloc extends HydratedBloc<FeedEvent, FeedState> {
  FeedBloc(this.repository, this.connectivity) : super(const FeedState()) {
    on<QueryChanged>(_onQuery, transformer: debounced(debounce));
    on<LoadMore>(_onLoadMore, transformer: droppable());
    on<RowUpdated>(_onRowUpdated);
    _updates = repository.updates.listen((row) => add(RowUpdated(row)));
    _online = connectivity.stream.listen((online) {
      if (online && state.query.isNotEmpty) add(QueryChanged(state.query));
    });
    if (state.query.isNotEmpty) add(QueryChanged(state.query));
  }

  final StoryRepository repository;
  final ConnectivityCubit connectivity;
  late final StreamSubscription<StoryRow> _updates;
  late final StreamSubscription<bool> _online;
  Completer<void>? _abort;

  Future<void> _onQuery(QueryChanged event, Emitter<FeedState> emit) async {
    _abort?.complete();
    final abort = _abort = Completer<void>();
    if (event.text.isEmpty) return emit(const FeedState());
    emit(state.copyWith(query: event.text, loading: true));
    try {
      final rows = await repository.api.search(
        event.text,
        1,
        abort: abort.future,
      );
      emit(
        FeedState(
          query: event.text,
          rows: rows,
          page: 1,
          hasMore: rows.length == pageSize,
        ),
      );
    } catch (_) {
      if (!abort.isCompleted) emit(state.copyWith(loading: false));
    }
  }

  Future<void> _onLoadMore(LoadMore event, Emitter<FeedState> emit) async {
    if (!state.hasMore || state.loading) return;
    emit(state.copyWith(loading: true));
    try {
      final rows = await repository.api.search(
        state.query,
        state.page + 1,
        abort: Completer<void>().future,
      );
      emit(
        state.copyWith(
          rows: [...state.rows, ...rows],
          page: state.page + 1,
          hasMore: rows.length == pageSize,
          loading: false,
        ),
      );
    } catch (_) {
      emit(state.copyWith(loading: false));
    }
  }

  void _onRowUpdated(RowUpdated event, Emitter<FeedState> emit) => emit(
    state.copyWith(
      rows: [for (final r in state.rows) r.id == event.row.id ? event.row : r],
    ),
  );

  @override
  FeedState fromJson(Map<String, dynamic> json) =>
      FeedState(query: json['query'] as String);

  @override
  Map<String, dynamic> toJson(FeedState state) => {'query': state.query};

  @override
  Future<void> close() {
    _abort?.complete();
    _updates.cancel();
    _online.cancel();
    return super.close();
  }
}

final class DetailState {
  const DetailState({this.id = '', this.story});
  final String id;
  final StoryRow? story;
}

class DetailCubit extends HydratedCubit<DetailState> {
  DetailCubit(this.repository) : super(const DetailState()) {
    _updates = repository.updates.listen((row) {
      if (row.id == state.id) emit(DetailState(id: row.id, story: row));
    });
    if (state.id.isNotEmpty) unawaited(open(state.id));
  }

  final StoryRepository repository;
  late final StreamSubscription<StoryRow> _updates;

  Future<void> open(String id) async {
    emit(DetailState(id: id));
    try {
      final story = await repository.api.story(id);
      if (state.id == id) emit(DetailState(id: id, story: story));
    } catch (_) {}
  }

  @override
  DetailState fromJson(Map<String, dynamic> json) =>
      DetailState(id: json['id'] as String);

  @override
  Map<String, dynamic> toJson(DetailState state) => {'id': state.id};

  @override
  Future<void> close() {
    _updates.cancel();
    return super.close();
  }
}

/// Likes made offline, oldest first, sent when the connection is back.
class LikeQueueCubit extends HydratedCubit<List<String>> {
  LikeQueueCubit(this.repository, this.connectivity) : super(const []) {
    _online = connectivity.stream.listen((online) {
      if (online) unawaited(send());
    });
  }

  final StoryRepository repository;
  final ConnectivityCubit connectivity;
  late final StreamSubscription<bool> _online;
  bool _sending = false;

  void add(String id) => emit([...state, id]);

  Future<void> send() async {
    if (_sending) return;
    _sending = true;
    try {
      while (state.isNotEmpty && connectivity.state && !isClosed) {
        final id = state.first;
        await repository.api.like(id);
        emit(state.sublist(1));
        repository.publish(await repository.api.story(id));
      }
    } on Object {
      // Offline again or refused: stays queued for the next connection.
    } finally {
      _sending = false;
    }
  }

  @override
  List<String> fromJson(Map<String, dynamic> json) =>
      (json['ids'] as List<dynamic>).cast<String>();

  @override
  Map<String, dynamic> toJson(List<String> state) => {'ids': state};

  @override
  Future<void> close() {
    _online.cancel();
    return super.close();
  }
}

/// The error of the last like, if it failed.
class LikeCubit extends Cubit<Object?> {
  LikeCubit(this.repository, this.connectivity, this.queue) : super(null);

  final StoryRepository repository;
  final ConnectivityCubit connectivity;
  final LikeQueueCubit queue;

  Future<void> like(StoryRow before) async {
    emit(null);
    if (!connectivity.state) return queue.add(before.id);
    repository.publish(withLike(before));
    try {
      await repository.api.like(before.id);
    } catch (error) {
      repository.publish(before);
      emit(error);
    }
  }
}
// #endregion feature

/// The device storage as hydrated_bloc's `Storage`.
final class _DeviceStorage implements Storage {
  _DeviceStorage(this.device);
  final DeviceStorage device;
  final Map<String, dynamic> _decoded = {};

  @override
  dynamic read(String key) => _decoded[key] ?? device.values[key];

  @override
  Future<void> write(String key, dynamic value) async {
    _decoded[key] = value;
    device.values[key] = '$value';
  }

  @override
  Future<void> delete(String key) async {
    _decoded.remove(key);
    device.values.remove(key);
  }

  @override
  Future<void> clear() async {
    _decoded.clear();
    device.values.clear();
  }

  @override
  Future<void> close() async {}
}

final class BlocFeed implements FeedHarness {
  BlocFeed() {
    _start();
  }

  @override
  final FakeStoryApi api = FakeStoryApi();
  // hydrated_bloc keeps decoded maps in storage (hive), so values survive a
  // restart as objects: the same storage object plays the device here.
  final _DeviceStorage _storage = _DeviceStorage(DeviceStorage());
  late StoryRepository _repository;
  late ConnectivityCubit _connectivity;
  late FeedBloc _feed;
  late DetailCubit _detail;
  late LikeQueueCubit _queue;
  late LikeCubit _like;

  void _start() {
    HydratedBloc.storage = _storage;
    _repository = StoryRepository(api);
    _connectivity = ConnectivityCubit()..set(api.online);
    _feed = FeedBloc(_repository, _connectivity);
    _detail = DetailCubit(_repository);
    _queue = LikeQueueCubit(_repository, _connectivity);
    _like = LikeCubit(_repository, _connectivity, _queue);
  }

  @override
  String get library => 'bloc 9.2.1';

  @override
  void type(String text) => _feed.add(QueryChanged(text));

  @override
  void loadMore() => _feed.add(const LoadMore());

  @override
  void open(String id) => unawaited(_detail.open(id));

  @override
  void like() {
    final story = _detail.state.story;
    if (story != null) unawaited(_like.like(story));
  }

  @override
  void setOnline(bool value) {
    api.online = value;
    _connectivity.set(value);
  }

  @override
  Future<void> restart() async {
    await dispose();
    _start();
  }

  @override
  FeedView get view {
    final pending = _queue.state;
    final story = _detail.state.story;
    return (
      query: _feed.state.query,
      items: [for (final r in _feed.state.rows) shown(r, pending)],
      loading: _feed.state.loading,
      hasMore: _feed.state.hasMore,
      detail: story == null ? null : shown(story, pending),
      likeError: _like.state,
    );
  }

  @override
  Future<void> dispose() async {
    await _like.close();
    await _queue.close();
    await _detail.close();
    await _feed.close();
    await _connectivity.close();
    await _repository.dispose();
  }
}

/// The container: where the values of definitions live.
library;

import 'dart:async';

import '../core/graph.dart';
import '../core/lifecycle.dart';
import '../core/observer.dart';
import '../core/scheduler.dart';
import 'async_value.dart';
import 'defs.dart';

/// Access to other nodes from inside a computation, an action or a widget.
///
/// One rule for reading (ADR-0006): [watch] reads and, inside a computation
/// or a tracked widget build, records a dependency. [read] reads without
/// recording one.
abstract interface class Ref {
  /// Reads [def]'s current value and depends on it.
  T watch<T>(NodeDef<T> def);

  /// Reads [def]'s current value without depending on it.
  T read<T>(NodeDef<T> def);

  /// Writes a state. Not allowed inside a derived computation (OV003).
  void set<T>(StateDef<T> def, T value);

  /// Writes a state from its current value.
  void update<T>(StateDef<T> def, T Function(T current) update);

  /// The container this ref belongs to.
  OrvoContainer get container;
}

/// Holds one node per definition, created on first use, and the graph they
/// live in.
///
/// Use one container per app (`OrvoScope` creates it in Flutter) and one per
/// test. Containers are isolated from each other.
final class OrvoContainer implements Ref {
  /// Creates a container.
  ///
  /// [overrides] replace definitions in this container only. [scheduler]
  /// decides when effects and widget invalidations run; Flutter apps use
  /// the frame-aware scheduler that `OrvoScope` installs.
  OrvoContainer({
    List<Override> overrides = const [],
    FlushScheduler scheduler = const SyncScheduler(),
    GraphObserver? observer,
    ValueDescriber describeValue = describeTypeOnly,
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now,
       graph = Graph(
         scheduler: scheduler,
         observer: observer,
         describeValue: describeValue,
       ),
       _overrides = {for (final o in overrides) o.def: o};

  /// The graph holding this container's nodes.
  final Graph graph;

  /// The time source for [AsyncData.updatedAt]; replaceable in tests.
  final DateTime Function() clock;

  final Map<NodeDef<Object?>, _AsyncRunner<Object?>> _asyncRunners =
      Map.identity();

  final Map<NodeDef<Object?>, Override> _overrides;
  final Map<NodeDef<Object?>, Node<Object?>> _nodes = Map.identity();
  final List<EffectNode> _listeners = [];
  bool _disposed = false;

  /// The app lifecycle, as a graph node with hooks (ADR-0012).
  late final LifecycleController lifecycle = LifecycleController(graph);

  @override
  OrvoContainer get container => this;

  /// The node backing [def] in this container, created on first use.
  Node<T> nodeOf<T>(NodeDef<T> def) {
    final existing = _nodes[def];
    if (existing != null) return existing as Node<T>;
    if (_disposed) throw StateError('OrvoContainer used after dispose');
    // Created with the definition's own value type (not the call site's T,
    // which may be a supertype such as num for an int state).
    final node = _create(def);
    _nodes[def] = node;
    return node as Node<T>;
  }

  Node<Object?> _create(NodeDef<Object?> def) =>
      def.accept(_NodeFactory(this, _overrides[def]));

  @override
  T watch<T>(NodeDef<T> def) => nodeOf(def).value;

  @override
  T read<T>(NodeDef<T> def) => nodeOf(def).peek();

  @override
  void set<T>(StateDef<T> def, T value) =>
      (nodeOf(def) as SourceNode<T>).value = value;

  @override
  void update<T>(StateDef<T> def, T Function(T current) update) =>
      set(def, update(read(def)));

  /// Runs [def]'s asynchronous work again, even though nothing it watched
  /// changed (for example pull to refresh). Earlier data is kept while it
  /// runs.
  void refresh<T>(AsyncDerivedDef<T> def) {
    nodeOf(def);
    _asyncRunners[def]!.refresh();
  }

  /// Runs [body] and delivers effects once at the end.
  R batch<R>(R Function() body) => graph.batch(body);

  /// Calls [listener] with the previous and new value whenever [def]
  /// changes. With [fireImmediately], it is also called now with a null
  /// previous value. Returns a function that stops listening.
  void Function() listen<T>(
    NodeDef<T> def,
    void Function(T? previous, T next) listener, {
    bool fireImmediately = false,
  }) {
    final node = nodeOf(def);
    var first = true;
    T? previous;
    final effect = graph.effect(() {
      final next = node.value;
      if (!first || fireImmediately) {
        graph.untracked(() => listener(first ? null : previous, next));
      }
      first = false;
      previous = next;
    }, label: 'listen(${def.name ?? 'node'})');
    _listeners.add(effect);
    return () {
      effect.dispose();
      _listeners.remove(effect);
    };
  }

  /// Stops every listener and releases every node. The container cannot be
  /// used afterwards.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final listener in _listeners) {
      listener.dispose();
    }
    _listeners.clear();
    for (final runner in _asyncRunners.values) {
      runner.dispose();
    }
    _asyncRunners.clear();
    for (final node in _nodes.values) {
      node.dispose();
    }
    _nodes.clear();
  }
}

/// Runs one [AsyncDerivedDef] in a container: an effect re-runs the work when
/// a dependency changes, and a source holds the resulting [AsyncValue].
final class _AsyncRunner<T> {
  _AsyncRunner(this.container, AsyncDerivedDef<T> def, Override? override)
    : _compute = override != null
          ? ((AsyncRef ref) => override.create(ref) as FutureOr<T>)
          : def.compute,
      state = container.graph.source<AsyncValue<T>>(
        AsyncLoading<T>(),
        label: def.name,
        sensitive: def.sensitive,
      ),
      _refreshToken = container.graph.source(0) {
    _effect = container.graph.effect(
      _run,
      label: 'async(${def.name ?? 'node'})',
    );
  }

  final OrvoContainer container;
  final FutureOr<T> Function(AsyncRef ref) _compute;
  final SourceNode<AsyncValue<T>> state;
  final SourceNode<int> _refreshToken;
  late final EffectNode _effect;
  int _generation = 0;
  CancelSignal? _signal;
  bool _disposed = false;

  /// True while the synchronous part of the work runs inside the effect
  /// (before its first await). The effect field is not assigned yet during
  /// the very first run, so this flag, not the effect, tells where we are.
  bool _inRun = false;

  void _run() {
    _refreshToken.value; // Tracked: refresh() re-runs the work.
    final generation = ++_generation;
    _signal?.cancel();
    final signal = _signal = CancelSignal();
    final previous = switch (state.peek()) {
      AsyncData<T>() && final data => data,
      AsyncLoading<T>(:final previous) => previous,
      AsyncError<T>(:final previous) => previous,
      AsyncIdle<T>() => null,
    };
    state.value = AsyncLoading<T>(previous: previous);
    final ref = _AsyncRefImpl(this, generation, signal);
    final Future<T> result;
    _inRun = true;
    try {
      result = Future<T>.sync(() => _compute(ref));
    } finally {
      _inRun = false;
    }
    result.then(
      (value) {
        if (!ref.isCurrent) return;
        state.value = AsyncData<T>(value, updatedAt: container.clock());
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!ref.isCurrent) return;
        state.value = AsyncError<T>(error, stackTrace, previous: previous);
      },
    );
  }

  void refresh() {
    if (_disposed) return;
    _refreshToken.value = _refreshToken.peek() + 1;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _signal?.cancel();
    _effect.dispose();
    _refreshToken.dispose();
  }
}

final class _AsyncRefImpl implements AsyncRef {
  _AsyncRefImpl(this._runner, this._generation, this.cancelSignal);

  final _AsyncRunner<Object?> _runner;
  final int _generation;

  @override
  final CancelSignal cancelSignal;

  @override
  bool get isCurrent =>
      !_runner._disposed && _generation == _runner._generation;

  @override
  OrvoContainer get container => _runner.container;

  @override
  T watch<T>(NodeDef<T> def) {
    final node = container.nodeOf(def);
    // Before the first await: the effect is running and tracks this read.
    if (_runner._inRun) return node.value;
    // After an await: still a dependency of this run, if it is current.
    if (isCurrent) _runner._effect.extend(node);
    return node.peek();
  }

  @override
  T read<T>(NodeDef<T> def) => container.read(def);

  @override
  void set<T>(StateDef<T> def, T value) => container.set(def, value);

  @override
  void update<T>(StateDef<T> def, T Function(T current) update) =>
      container.update(def, update);
}

/// Creates the node for a definition, typed by the definition itself.
final class _NodeFactory implements DefVisitor<Node<Object?>> {
  _NodeFactory(this.container, this.replacement);

  final OrvoContainer container;

  /// The override for the definition in this container, if any.
  final Override? replacement;

  Graph get _graph => container.graph;

  @override
  Node<Object?> visitState<X>(StateDef<X> def) {
    final override = replacement;
    final X initial = _graph.untracked(
      () => override != null
          ? override.create(container) as X
          : def.initial(container),
    );
    return _graph.source<X>(
      initial,
      equals: def.equals,
      label: def.name,
      sensitive: def.sensitive,
    );
  }

  @override
  Node<Object?> visitDerived<X>(DerivedDef<X> def) {
    final override = replacement;
    final compute = override != null
        ? (Ref ref) => override.create(ref) as X
        : def.compute;
    return _graph.derived<X>(
      () => compute(container),
      equals: def.equals,
      label: def.name,
      sensitive: def.sensitive,
    );
  }

  @override
  Node<Object?> visitAsync<X>(AsyncDerivedDef<X> def) {
    final runner = _AsyncRunner<X>(container, def, replacement);
    container._asyncRunners[def] = runner;
    return runner.state;
  }
}

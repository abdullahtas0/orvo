/// The container: where the values of definitions live.
library;

import 'dart:async';

import '../core/errors.dart';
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

  /// Writes a state: `ref.set(counter.to(5))`. The value is type-checked
  /// against the state at compile time (ADR-0019). Not allowed inside a
  /// derived computation (OV003).
  void set(StateWrite<Object?> write);

  /// Writes a state from its current value.
  void update<T>(StateDef<T> def, T Function(T current) update);

  /// Runs [action] with [argument]. Completes with the result, or with null
  /// if the run failed (the error is in the action's state) or did not run
  /// (dropped, superseded, debounced, disposed). Never throws, so it is safe
  /// to call without awaiting, for example from `onPressed`.
  Future<T?> run<A, T>(ActionDef<A, T> action, A argument);

  /// Like [run], but completes with the error if the run failed, or with
  /// [ActionCancelled] (OV008) if it did not run.
  Future<T> runOrThrow<A, T>(ActionDef<A, T> action, A argument);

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
  final Map<NodeDef<Object?>, _ActionRunnerBase> _actionRunners =
      Map.identity();

  final Map<NodeDef<Object?>, Override> _overrides;
  final Map<NodeDef<Object?>, Node<Object?>> _nodes = Map.identity();
  final List<EffectNode> _listeners = [];
  bool _disposed = false;

  /// The app lifecycle, as a graph node with hooks (ADR-0012).
  late final LifecycleController lifecycle = LifecycleController(graph);

  @override
  OrvoContainer get container => this;

  /// A snapshot of every node, effect and widget watcher in this container
  /// with their edges, for DevTools and diagnostics. It has no side
  /// effects: nothing is computed and pending writes stay pending; values
  /// are described like observer events (type only by default, sensitive
  /// nodes redacted).
  GraphSnapshot inspect() => inspectGraph(_nodes.values);

  /// The node backing [def] in this container, created on first use.
  Node<T> nodeOf<T>(NodeDef<T> def) {
    final existing = _nodes[def];
    if (existing != null) {
      // An async node's value is written by an effect. If a change has
      // scheduled that effect but it has not run yet (Flutter runs effects in
      // a microtask), run it now: reads are never deferred (ADR-0007).
      switch (def) {
        case AsyncDerivedDef():
          _asyncRunners[def]?.catchUp();
        case AsyncFutureDef(:final source):
          _asyncRunners[source]?.catchUp();
        default:
      }
      return existing as Node<T>;
    }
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
  void set(StateWrite<Object?> write) =>
      // The value matches the node's type: StateDef.to checked it.
      (nodeOf(write.def) as SourceNode<Object?>).value = write.value;

  @override
  void update<T>(StateDef<T> def, T Function(T current) update) =>
      (nodeOf(def) as SourceNode<T>).value = update(read(def));

  /// Runs [def]'s asynchronous work again, even though nothing it watched
  /// changed (for example pull to refresh). Earlier data is kept while it
  /// runs.
  void refresh<T>(AsyncDerivedDef<T> def) {
    nodeOf(def);
    _asyncRunners[def]!.refresh();
  }

  @override
  Future<T?> run<A, T>(ActionDef<A, T> action, A argument) =>
      _runnerOf(action).start(argument).then((outcome) => outcome.value);

  @override
  Future<T> runOrThrow<A, T>(ActionDef<A, T> action, A argument) {
    final runner = _runnerOf(action);
    return runner
        .start(argument)
        .then((outcome) => outcome.unwrap(runner.name));
  }

  _ActionRunner<A, T> _runnerOf<A, T>(ActionDef<A, T> action) {
    nodeOf(action);
    return _actionRunners[action]! as _ActionRunner<A, T>;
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
    for (final runner in _actionRunners.values) {
      runner.dispose();
    }
    _actionRunners.clear();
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
        // Every new result is a change, even if it equals the previous one
        // by ==: AsyncValue equality ignores updatedAt, but a refresh that
        // returns the same data must still update it (freshness).
        equals: identical,
        label: def.name,
        sensitive: def.sensitive,
      ),
      _refreshToken = container.graph.source(
        0,
        label: 'refresh(${def.name ?? 'node'})',
      ),
      _label = def.name ?? 'node' {
    final period = _period = _newPeriod();
    future = container.graph.source<Future<T>>(
      period.future,
      equals: identical,
      label: def.future.name,
      sensitive: def.sensitive,
    );
    _effect = container.graph.effect(
      _run,
      label: 'async(${def.name ?? 'node'})',
    );
  }

  final OrvoContainer container;
  final FutureOr<T> Function(AsyncRef ref) _compute;
  final SourceNode<AsyncValue<T>> state;
  final SourceNode<int> _refreshToken;
  final String _label;

  /// The result of the current loading period (ADR-0020). Changes only
  /// when a new period starts.
  late final SourceNode<Future<T>> future;

  /// Completes the current loading period's future; null once settled.
  Completer<T>? _period;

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
    if (_period == null) {
      final period = _period = _newPeriod();
      future.value = period.future;
    }
    // Writes after the await are linked to the change that started this run
    // (ADR-0015). Null without an observer.
    final context = container.graph.currentWriteContext;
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
        _write(context, AsyncData<T>(value, updatedAt: container.clock()));
        _settle()?.complete(value);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!ref.isCurrent) return;
        _write(context, AsyncError<T>(error, stackTrace, previous: previous));
        _settle()?.completeError(error, stackTrace);
      },
    );
  }

  /// A new loading period. Its failure is not reported to the zone when
  /// nobody awaits it: the error is already in [state] (INV-31).
  static Completer<T> _newPeriod<T>() => Completer<T>()..future.ignore();

  /// Ends the loading period, returning its completer.
  Completer<T>? _settle() {
    final period = _period;
    _period = null;
    return period;
  }

  void _write(WriteContext? context, AsyncValue<T> value) {
    if (context == null) {
      state.value = value;
    } else {
      container.graph.runWithWriteContext(context, () => state.value = value);
    }
  }

  /// Starts the run a change has scheduled but the scheduler has not run
  /// yet, so a read sees it (ADR-0007).
  void catchUp() {
    if (_inRun || _disposed) return;
    _effect.runIfStale();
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
    _settle()?.completeError(DisposedNodeError(_label));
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
  void set(StateWrite<Object?> write) => container.set(write);

  @override
  void update<T>(StateDef<T> def, T Function(T current) update) =>
      container.update(def, update);

  @override
  Future<T?> run<A, T>(ActionDef<A, T> action, A argument) =>
      container.run(action, argument);

  @override
  Future<T> runOrThrow<A, T>(ActionDef<A, T> action, A argument) =>
      container.runOrThrow(action, argument);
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
  Node<Object?> visitAction<A, X>(ActionDef<A, X> def) {
    final runner = _ActionRunner<A, X>(container, def, replacement);
    container._actionRunners[def] = runner;
    return runner.state;
  }

  @override
  Node<Object?> visitAsync<X>(AsyncDerivedDef<X> def) {
    final runner = _AsyncRunner<X>(container, def, replacement);
    container._asyncRunners[def] = runner;
    return runner.state;
  }

  @override
  Node<Object?> visitAsyncFuture<X>(AsyncFutureDef<X> def) {
    container.nodeOf(def.source);
    return (container._asyncRunners[def.source]! as _AsyncRunner<X>).future;
  }
}

/// The outcome of one action call.
final class _Outcome<T> {
  const _Outcome.value(T this.value)
    : error = null,
      stackTrace = null,
      cancelled = null;

  const _Outcome.error(Object this.error, StackTrace this.stackTrace)
    : value = null,
      cancelled = null;

  const _Outcome.cancelled(ActionCancelReason this.cancelled)
    : value = null,
      error = null,
      stackTrace = null;

  final T? value;
  final Object? error;
  final StackTrace? stackTrace;
  final ActionCancelReason? cancelled;

  T unwrap(String actionName) {
    if (error != null) Error.throwWithStackTrace(error!, stackTrace!);
    if (cancelled != null) throw ActionCancelled(actionName, cancelled!);
    return value as T;
  }
}

abstract base class _ActionRunnerBase {
  void dispose();
}

/// Runs one [ActionDef] in a container, applying its concurrency policy.
final class _ActionRunner<A, T> extends _ActionRunnerBase {
  _ActionRunner(this.container, ActionDef<A, T> def, Override? replacement)
    : _name = def.name ?? 'action',
      _concurrency = def.concurrency,
      _body = replacement != null
          ? replacement.create(container)
                as FutureOr<T> Function(ActionRef ref, A argument)
          : def.body,
      state = container.graph.source<AsyncValue<T>>(
        AsyncIdle<T>(),
        // Same reason as for asyncDerived: each outcome is a new value.
        equals: identical,
        label: def.name,
        sensitive: def.sensitive,
      );

  final OrvoContainer container;
  final String _name;
  final Concurrency _concurrency;
  final FutureOr<T> Function(ActionRef ref, A argument) _body;
  final SourceNode<AsyncValue<T>> state;

  int _generation = 0;
  int _running = 0;
  bool _disposed = false;
  final Map<CancelSignal, ActionCancelReason> _active = Map.identity();
  CancelSignal? _latest;
  Future<void> _queueTail = Future<void>.value();
  Timer? _debounceTimer;
  Completer<_Outcome<T>>? _debounced;

  /// Name used in errors.
  String get name => _name;

  Future<_Outcome<T>> start(A argument) {
    final computing = container.graph.computingDerivedLabel;
    if (computing != null) throw ActionDuringComputeError(_name, computing);
    if (_disposed) {
      return Future.value(
        const _Outcome.cancelled(ActionCancelReason.disposed),
      );
    }
    switch (_concurrency) {
      case Debounce(:final duration):
        _debounced?.complete(
          const _Outcome.cancelled(ActionCancelReason.debounced),
        );
        _debounceTimer?.cancel();
        final pending = _debounced = Completer<_Outcome<T>>();
        _debounceTimer = Timer(duration, () {
          _debounced = null;
          _debounceTimer = null;
          pending.complete(_execute(argument));
        });
        return pending.future;
      case final policy when identical(policy, Concurrency.drop):
        if (_running > 0) {
          return Future.value(
            const _Outcome.cancelled(ActionCancelReason.dropped),
          );
        }
        return _execute(argument);
      case final policy when identical(policy, Concurrency.restart):
        final previous = _latest;
        if (previous != null && _active.containsKey(previous)) {
          _active[previous] = ActionCancelReason.superseded;
          previous.cancel();
        }
        return _execute(argument);
      case final policy when identical(policy, Concurrency.queue):
        final done = Completer<_Outcome<T>>();
        final previousTail = _queueTail;
        _queueTail = done.future.then((_) {});
        previousTail.then((_) => done.complete(_execute(argument)));
        return done.future;
      default:
        return _execute(argument);
    }
  }

  Future<_Outcome<T>> _execute(A argument) {
    if (_disposed) {
      return Future.value(
        const _Outcome.cancelled(ActionCancelReason.disposed),
      );
    }
    final generation = ++_generation;
    final signal = _latest = CancelSignal();
    _active[signal] = ActionCancelReason.disposed;
    _running++;
    final previous = switch (state.peek()) {
      AsyncData<T>() && final data => data,
      AsyncLoading<T>(:final previous) => previous,
      AsyncError<T>(:final previous) => previous,
      AsyncIdle<T>() => null,
    };
    state.value = AsyncLoading<T>(previous: previous);
    final ref = _ActionRefImpl(this, generation, signal);
    // Completes when the body finishes or when the run is cancelled,
    // whichever comes first: work that ignores its cancel signal (or never
    // finishes) must not leave the caller waiting forever.
    final outcome = Completer<_Outcome<T>>();
    signal.onCancel(() {
      if (!outcome.isCompleted) {
        outcome.complete(_Outcome.cancelled(_active[signal]!));
      }
    });
    final graph = container.graph;
    // An action has no dependencies: its body never records reads, even if
    // it is run during a widget build.
    final Future<T> result = graph.untracked(
      () => Future<T>.sync(() => _body(ref, argument)),
    );
    result
        .then<void>(
          (value) {
            if (outcome.isCompleted) return;
            if (ref.isCurrent) {
              state.value = AsyncData<T>(value, updatedAt: container.clock());
            }
            outcome.complete(_Outcome.value(value));
          },
          onError: (Object error, StackTrace stackTrace) {
            if (outcome.isCompleted) return;
            if (ref.isCurrent) {
              state.value = AsyncError<T>(
                error,
                stackTrace,
                previous: previous,
              );
            }
            outcome.complete(_Outcome<T>.error(error, stackTrace));
          },
        )
        .whenComplete(() {
          _running--;
          _active.remove(signal);
        });
    return outcome.future;
  }

  bool _isCurrent(int generation) => !_disposed && generation == _generation;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _debounceTimer?.cancel();
    _debounced?.complete(const _Outcome.cancelled(ActionCancelReason.disposed));
    _debounced = null;
    for (final signal in List.of(_active.keys)) {
      _active[signal] = ActionCancelReason.disposed;
      signal.cancel();
    }
  }
}

final class _ActionRefImpl implements ActionRef {
  _ActionRefImpl(this._runner, this._generation, this.cancelSignal);

  final _ActionRunner<Object?, Object?> _runner;
  final int _generation;

  @override
  final CancelSignal cancelSignal;

  @override
  bool get isCurrent => _runner._isCurrent(_generation);

  @override
  OrvoContainer get container => _runner.container;

  /// Actions have no dependencies, so watch reads like [read].
  @override
  T watch<T>(NodeDef<T> def) => container.read(def);

  @override
  T read<T>(NodeDef<T> def) => container.read(def);

  @override
  void set(StateWrite<Object?> write) => container.set(write);

  @override
  void update<T>(StateDef<T> def, T Function(T current) update) =>
      container.update(def, update);

  @override
  Future<T?> run<A, T>(ActionDef<A, T> action, A argument) =>
      container.run(action, argument);

  @override
  Future<T> runOrThrow<A, T>(ActionDef<A, T> action, A argument) =>
      container.runOrThrow(action, argument);
}

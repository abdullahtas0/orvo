/// The reactive graph: sources, derived nodes and effects.
///
/// Algorithm (push-pull with versions):
/// - Every node has a [Node.version] that increases only when its value
///   actually changes (by its equality, INV-05).
/// - Writing a source pushes a mark through its observers: direct observers
///   become dirty, indirect ones "check". Effects are queued.
/// - Reading a derived node pulls: it re-validates its dependencies in the
///   order it last read them and recomputes only if one of their versions
///   changed (INV-02). Because validation happens on read, a reader never sees
///   a stale or mixed state (INV-01).
/// - A derived node stays linked to its dependencies from its first
///   computation until it is disposed, observed or not, so a write marks
///   exactly the nodes it affects and a clean read is one state check
///   (ADR-0024). Liveness is counted separately: a node is live while an
///   effect or watcher depends on it, directly or through live derived nodes;
///   [Node.observerCount], [Graph.onObserved] and [Graph.onUnobserved] follow
///   liveness.
///
/// This library must not import Flutter (ADR-0004, INV-40).
library;

import 'errors.dart';
import 'observer.dart';
import 'scheduler.dart';

/// Decides whether two values are equal. Defaults to `==` (INV-05).
typedef Equality<T> = bool Function(T previous, T next);

/// Maximum number of flush passes before [EffectLoopError] is thrown.
const int maxFlushPasses = 100;

/// An isolated reactive graph. Nodes from different graphs must not be mixed.
final class Graph {
  /// Creates a graph.
  ///
  /// [scheduler] decides when effects run after writes; reads are always
  /// current regardless of it. [observer] receives every event (ADR-0015).
  /// [describeValue] turns values into the text events carry; by default only
  /// the type is shown, never the content (INV-51).
  Graph({
    this.scheduler = const SyncScheduler(),
    this.observer,
    this.describeValue = describeTypeOnly,
  });

  /// Decides when pending effects run.
  final FlushScheduler scheduler;

  /// Receives every event, or null. Without an observer each hook costs one
  /// null check (INV-50).
  final GraphObserver? observer;

  /// Summarizes values for events.
  final ValueDescriber describeValue;

  int _writeCounter = 0;

  /// The write being propagated; computations marked during the propagation
  /// record it as their cause.
  int _currentWriteId = 0;
  int _effectRunsInFlush = 0;

  /// Marks for comparing dependency lists without allocating
  /// (`_Computation._resubscribe`).
  int _epoch = 0;
  int _batchDepth = 0;
  int _idCounter = 0;
  bool _flushing = false;
  bool _flushScheduled = false;

  /// The computation (derived node or effect) currently tracking reads.
  _Computation? _active;

  /// The innermost derived node being validated or computed; each one
  /// points to the one it was entered from ([DerivedNode._computingParent]).
  /// An intrusive chain instead of a list: pushing and popping allocates
  /// nothing (the list version showed up in the F0.8 profile).
  DerivedNode<Object?>? _computingTop;

  /// Effects and watchers waiting for the next flush, oldest first: an
  /// intrusive queue linked through [_Computation._nextPending]. Queueing and
  /// running allocate nothing (F0.8 AOT profile: copying and clearing a list
  /// cost ~15% of an observed write).
  _Computation? _pendingHead;
  _Computation? _pendingTail;
  int _pendingCount = 0;

  void _enqueue(_Computation computation) {
    final tail = _pendingTail;
    if (tail == null) {
      _pendingHead = computation;
    } else {
      tail._nextPending = computation;
    }
    _pendingTail = computation;
    _pendingCount++;
  }

  /// The effect run in progress and the write that scheduled it, while an
  /// observer is attached; writes record it as their cause (ADR-0015).
  WriteContext? _writeContext;

  /// What a write made now would record as its cause: the effect running and
  /// the write that scheduled it. Null outside effect runs and when no
  /// observer is attached (nothing is allocated then).
  ///
  /// Async work started by an effect captures this before its first `await`
  /// and writes its result inside [runWithWriteContext], so the result is
  /// linked to the change that started the work.
  WriteContext? get currentWriteContext => _writeContext;

  /// Runs [body] with [context] as the cause of the writes it makes.
  T runWithWriteContext<T>(WriteContext? context, T Function() body) {
    final previous = _writeContext;
    _writeContext = context;
    try {
      return body();
    } finally {
      _writeContext = previous;
    }
  }

  /// Observer positions of nodes with many observers (`Node._removeObserver`).
  final Expando<Map<_Computation, int>> _observerIndex = Expando('observers');

  /// Observer removals collected by [bulkUnsubscribe]: node -> observers to
  /// remove. Null outside a bulk.
  Map<Node<Object?>, Set<_Computation>>? _pendingRemovals;

  /// Nodes that lost their last live observer inside [bulkUnsubscribe],
  /// reported at its end if they are still unobserved then.
  List<Node<Object?>>? _pendingUnobserved;

  /// Counts one more live observer of [node]; at the first, the node becomes
  /// live, and so do the dependencies of a derived node.
  void _addLive(Node<Object?> node) {
    if (node._liveObservers++ != 0) return;
    if (node is DerivedNode<Object?>) {
      for (final dep in node._deps) {
        _addLive(dep);
      }
    }
    onObserved?.call(node);
  }

  /// Counts one live observer of [node] less; at the last, the node stops
  /// being live, and so do the dependencies of a derived node.
  void _removeLive(Node<Object?> node) {
    if (--node._liveObservers != 0) return;
    if (node is DerivedNode<Object?>) {
      for (final dep in node._deps) {
        _removeLive(dep);
      }
    }
    final deferred = _pendingUnobserved;
    if (deferred != null) {
      deferred.add(node);
    } else {
      onUnobserved?.call(node);
    }
  }

  /// Runs [body], applying the observer removals it makes at the end in one
  /// pass per node instead of one list removal each. Releasing many nodes
  /// that share a dependency is then linear instead of quadratic. Nodes left
  /// without observers are reported (and derived nodes unsubscribe in turn)
  /// at the end, round by round. Subscribing again inside [body] cancels a
  /// pending removal.
  void bulkUnsubscribe(void Function() body) {
    if (_pendingRemovals != null) {
      body();
      return;
    }
    final pending = _pendingRemovals =
        Map<Node<Object?>, Set<_Computation>>.identity();
    final unobserved = _pendingUnobserved = [];
    try {
      body();
    } finally {
      // Liveness was counted at once; only the list removals and the
      // onUnobserved reports were deferred.
      _pendingRemovals = null;
      _pendingUnobserved = null;
      for (final MapEntry(key: node, value: removed) in pending.entries) {
        final observers = node._observers;
        if (observers.isEmpty) continue;
        observers.removeWhere(removed.contains);
        _observerIndex[node] = null; // positions changed
      }
      for (final node in unobserved) {
        if (node._liveObservers == 0) onUnobserved?.call(node);
      }
    }
  }

  /// Called when a node gains its first observer, so its owner can react
  /// (a stale query reloads when it is watched again, ADR-0023).
  void Function(Node<Object?> node)? onObserved;

  /// Called when a node loses its last observer, so its owner can release
  /// it (keyed nodes, ADR-0021). Not called for nodes that were never
  /// observed.
  void Function(Node<Object?> node)? onUnobserved;

  /// Effects that write sources other nodes read (an async node's runner),
  /// registered with [maintain], and the source each one writes.
  final List<EffectNode> _maintainers = [];
  final Expando<EffectNode> _maintainerOf = Expando('maintainer');

  /// How many maintainers are scheduled but have not run yet.
  int _staleMaintainers = 0;
  bool _catchingUp = false;

  /// Declares that [effect] writes [source]. A read through [catchUp] then
  /// runs [effect] first if a change has scheduled it, so the read never
  /// sees a value the effect is about to replace (ADR-0007, ADR-0020).
  void maintain(SourceNode<Object?> source, EffectNode effect) {
    _maintainerOf[source] = effect;
    if (effect._maintainer) return;
    effect._maintainer = true;
    _maintainers.add(effect);
    if (effect._state != _State.clean) effect._countStale();
  }

  /// Whether a maintainer registered with [maintain] is scheduled but has
  /// not run yet. Cheap; check it before calling [catchUp].
  bool get hasStaleMaintainers => _staleMaintainers != 0;

  /// Runs the scheduled maintainers now, each after the maintainers of what
  /// it read, so that a read made next sees current values. Does nothing
  /// inside a derived computation, where writes are not allowed; the
  /// scheduled runs still happen.
  void catchUp() {
    if (_staleMaintainers == 0 || _catchingUp) return;
    if (_active is DerivedNode) return;
    _catchingUp = true;
    _batchDepth++;
    try {
      final visited = Set<Object>.identity();
      for (final effect in List.of(_maintainers)) {
        _catchUpEffect(effect, visited);
      }
    } finally {
      _batchDepth--;
      _catchingUp = false;
    }
    _requestFlush();
  }

  void _catchUpEffect(EffectNode effect, Set<Object> visited) {
    if (effect._disposed || !visited.add(effect)) return;
    for (final dep in effect._deps) {
      _catchUpNode(dep, visited);
    }
    if (effect._state != _State.clean && !identical(_active, effect)) {
      effect._validateAndRun();
    }
  }

  void _catchUpNode(Node<Object?> node, Set<Object> visited) {
    if (!visited.add(node)) return;
    if (node is SourceNode) {
      final maintainer = _maintainerOf[node];
      if (maintainer != null) _catchUpEffect(maintainer, visited);
    } else if (node is DerivedNode) {
      for (final dep in node._deps) {
        _catchUpNode(dep, visited);
      }
    }
  }

  /// Torn off once: a fresh tear-off on every flush request allocates.
  late final void Function() _scheduledFlush = _runScheduledFlush;

  /// Creates a writable node.
  ///
  /// Events never show the value of a [sensitive] node, whatever
  /// [describeValue] does (INV-51).
  SourceNode<T> source<T>(
    T initial, {
    Equality<T>? equals,
    String? label,
    bool sensitive = false,
  }) => SourceNode<T>._(this, initial, equals, label, sensitive);

  /// Creates a node computed from other nodes. [compute] runs lazily, on the
  /// first read, and again only when a dependency it read has changed.
  DerivedNode<T> derived<T>(
    T Function() compute, {
    Equality<T>? equals,
    String? label,
    bool sensitive = false,
  }) => DerivedNode<T>._(this, compute, equals, label, sensitive);

  /// Creates an effect: [run] executes now and again whenever a node it read
  /// has changed. Call [EffectNode.dispose] to stop it.
  EffectNode effect(void Function() run, {String? label}) {
    final effect = EffectNode._(this, run, label);
    if (_batchDepth > 0) {
      effect._queued = true;
      _enqueue(effect);
    } else {
      _batchDepth++;
      try {
        effect._execute(null);
      } finally {
        _batchDepth--;
      }
      _requestFlush();
    }
    return effect;
  }

  /// Creates a watcher: it records what a body reads when you call
  /// [WatcherNode.track], and calls [onInvalidate] once (through the
  /// scheduler) when one of those nodes changes. It stays silent until
  /// tracked again. Widgets use this: invalidation marks them for rebuild,
  /// and the rebuild tracks again.
  WatcherNode watcher(void Function() onInvalidate, {String? label}) =>
      WatcherNode._(this, onInvalidate, label);

  /// Runs [fn] and defers effects until it returns. Batches nest.
  T batch<T>(T Function() fn) {
    _batchDepth++;
    try {
      return fn();
    } finally {
      _batchDepth--;
      if (_batchDepth == 0) _requestFlush();
    }
  }

  /// The label of the derived node whose computation is running right now,
  /// or null. Code with side effects (actions) refuses to run inside one.
  String? get computingDerivedLabel {
    final active = _active;
    return active is DerivedNode ? active.label : null;
  }

  /// Runs [fn] without recording the nodes it reads as dependencies.
  T untracked<T>(T Function() fn) {
    final previous = _active;
    _active = null;
    try {
      return fn();
    } finally {
      _active = previous;
    }
  }

  /// Calls `listener(previous, next)` without recording the nodes it reads.
  /// Like [untracked], without allocating a closure per call (a listener
  /// fires on every change).
  void callUntracked<A, B>(void Function(A, B) listener, A previous, B next) {
    final active = _active;
    _active = null;
    try {
      listener(previous, next);
    } finally {
      _active = active;
    }
  }

  @pragma('vm:prefer-inline')
  void _track(Node<Object?> node) {
    final active = _active;
    if (active == null) return;
    // A type test and a direct call: through the mixin type the call has
    // three targets and is never inlined, which made every tracked read a
    // dynamic call (reactivity suite profile, ADR-0024).
    if (active is DerivedNode<Object?>) {
      if (!identical(active._lastDependency, node)) active._addDependency(node);
    } else if (active is EffectNode) {
      if (!identical(active._lastDependency, node)) active._addDependency(node);
    } else {
      (active as WatcherNode)._addDependency(node);
    }
  }

  /// Asks the scheduler to run pending effects, unless a batch is open, a
  /// flush is running (it will pick them up) or one is already scheduled.
  void _requestFlush() {
    if (_batchDepth > 0 ||
        _flushing ||
        _flushScheduled ||
        _pendingHead == null) {
      return;
    }
    _flushScheduled = true;
    scheduler.schedule(_scheduledFlush);
  }

  void _runScheduledFlush() {
    // Cleared first, so a failing flush never blocks future ones (INV-12,
    // INV-13).
    _flushScheduled = false;
    if (_batchDepth > 0 || _flushing) return;
    _flush();
  }

  void _flush() {
    _flushing = true;
    // Allocated on the first error only.
    List<(Object, StackTrace)>? errors;
    final observer = this.observer;
    observer?.onEvent(FlushStarted(_pendingCount));
    _effectRunsInFlush = 0;
    var passes = 0;
    try {
      while (_pendingHead != null) {
        // Detach this pass; effects marked while it runs start the next one.
        var next = _pendingHead;
        _pendingHead = _pendingTail = null;
        _pendingCount = 0;
        if (++passes > maxFlushPasses) {
          // Leave the looping effects clean, so a later change can schedule
          // them again instead of leaving them stuck (INV-13).
          while (next != null) {
            final effect = next;
            next = effect._nextPending;
            effect._nextPending = null;
            effect._state = _State.clean;
            if (effect is EffectNode) {
              effect
                .._queued = false
                .._uncountStale();
            }
          }
          (errors ??= []).add((
            EffectLoopError(maxFlushPasses),
            StackTrace.current,
          ));
          break;
        }
        while (next != null) {
          final effect = next;
          // Unlinked before it runs, so the run can queue it again.
          next = effect._nextPending;
          effect._nextPending = null;
          // One failing effect must not stop the others (INV-12).
          try {
            // Direct calls, see _track.
            if (effect is EffectNode) {
              effect._runIfNeeded();
            } else {
              (effect as WatcherNode)._runIfNeeded();
            }
          } on Object catch (error, stack) {
            (errors ??= []).add((error, stack));
          }
        }
      }
    } finally {
      _flushing = false;
      observer?.onEvent(FlushFinished(_effectRunsInFlush, passes));
    }
    // Every error is reported, none is dropped (INV-31).
    if (errors == null) return;
    if (errors.length == 1) {
      Error.throwWithStackTrace(errors.single.$1, errors.single.$2);
    }
    throw EffectErrors(errors);
  }

  int _nextId() => ++_idCounter;

  String _describe(bool sensitive, Object? value) =>
      sensitive ? redactedValue : describeValue(value);
}

/// The cause recorded by writes an effect makes: the effect, and the write
/// that scheduled its run (null for a first run). See
/// [Graph.currentWriteContext].
final class WriteContext {
  WriteContext._(this.writeId, this.writer);

  /// The write that scheduled the effect's run, or null for a first run.
  final int? writeId;

  /// The effect that is writing.
  final EffectNode writer;
}

/// Takes a snapshot of every node and effect reachable from [roots]
/// through dependency and dependent edges, for DevTools (ADR-0015).
///
/// Nothing runs: dirty derived nodes are reported with their last value and
/// state `dirty` or `check`, and uncommitted source writes with state
/// `pending` and the committed value. Values are described with the graph's
/// [Graph.describeValue]; sensitive nodes are redacted (INV-51).
GraphSnapshot inspectGraph(Iterable<Node<Object?>> roots) {
  final seen = <int, Object>{};
  final queue = <Object>[...roots];
  while (queue.isNotEmpty) {
    final item = queue.removeLast();
    final id = switch (item) {
      Node<Object?>(:final id) => id,
      EffectNode(:final id) => id,
      WatcherNode(:final id) => id,
      _ => throw ArgumentError.value(item),
    };
    if (seen.containsKey(id)) continue;
    seen[id] = item;
    if (item is Node<Object?>) queue.addAll(item._observers);
    if (item is _Computation) queue.addAll(item._deps);
  }
  final ids = seen.keys.toList()..sort();
  return GraphSnapshot([for (final id in ids) _snapshotOf(seen[id]!)]);
}

NodeSnapshot _snapshotOf(Object item) {
  List<NodeRef> refs(Iterable<Object> items) => [
    for (final i in items)
      if (i is Node<Object?>) i.ref else (i as _Computation).ref,
  ];
  String stateOf(_Computation c, bool disposed) =>
      disposed ? 'disposed' : c._state.name;
  switch (item) {
    case SourceNode<Object?>():
      return NodeSnapshot(
        node: item.ref,
        version: item._version,
        state: item._disposed
            ? 'disposed'
            : item._hasPending
            ? 'pending'
            : 'clean',
        value: item.graph._describe(item.sensitive, item._value),
        dependencies: const [],
        dependents: refs(item._observers),
      );
    case DerivedNode<Object?>():
      final error = item._failure?.error;
      return NodeSnapshot(
        node: item.ref,
        version: item._version,
        state: stateOf(item, item._disposed),
        value: item._hasValue && error == null
            ? item.graph._describe(item.sensitive, item._value)
            : null,
        error: error == null
            ? null
            : item.sensitive
            ? redactedValue
            : '${error.runtimeType}: $error',
        dependencies: refs(item._deps),
        dependents: refs(item._observers),
      );
    case EffectNode():
      return NodeSnapshot(
        node: item.ref,
        version: 0,
        state: stateOf(item, item._disposed),
        value: null,
        dependencies: refs(item._deps),
        dependents: const [],
      );
    case WatcherNode():
      return NodeSnapshot(
        node: item.ref,
        version: 0,
        state: stateOf(item, item._disposed),
        value: null,
        dependencies: refs(item._deps),
        dependents: const [],
      );
  }
  throw ArgumentError.value(item);
}

// Shared empty lists, never mutated: every code path replaces an empty list
// instead of adding to it. They are growable lists, not `const []`, so each
// list field only ever holds one list class and the AOT compiler can inline
// indexing (a mixed `const []`/growable field cost ~25% of a stale read in
// the F0.8 AOT profile).
/// From how many observers a node keeps an index of their positions.
const int _indexedObservers = 32;

final List<_Computation> _noObservers = <_Computation>[];
final List<Node<Object?>> _noDeps = <Node<Object?>>[];
final List<int> _noVersions = <int>[];

/// Marks every computation in [observers] with [state], and everything
/// downstream of the derived nodes it newly marks with "check".
///
/// The last observer of a list is followed in the loop instead of by a
/// call, so a chain is marked without recursion; a node with observers left
/// to visit recurses (no stack to allocate). Type tests and direct calls
/// instead of the virtual `_mark`, which the AOT compiler cannot inline
/// through the mixin. Both showed in the reactivity suite and chain
/// profiles (ADR-0024).
void _markAll(List<_Computation> observers, _State state, int writeId) {
  var list = observers;
  var current = state;
  var i = 0;
  while (i < list.length) {
    final observer = list[i++];
    if (observer is DerivedNode<Object?>) {
      if (observer._state == _State.clean) {
        observer
          .._state = current
          .._causeWriteId = writeId;
        final next = observer._observers;
        if (next.isNotEmpty) {
          if (i < list.length) {
            _markAll(next, _State.check, writeId);
          } else {
            list = next;
            current = _State.check;
            i = 0;
          }
        }
      } else if (current == _State.dirty) {
        observer._state = _State.dirty;
      }
    } else if (observer is EffectNode) {
      observer._mark(current);
    } else {
      (observer as WatcherNode)._mark(current);
    }
  }
}

/// An error thrown by a derived node's computation, with its stack.
final class _Failure {
  _Failure(this.error, this.stack);
  final Object error;
  final StackTrace stack;
}

/// Freshness of a computation relative to its dependencies.
enum _State {
  /// Up to date.
  clean,

  /// An indirect dependency changed; dependencies must be re-validated.
  check,

  /// A direct dependency changed; must recompute.
  dirty,
}

/// A node in the graph whose value can be read.
sealed class Node<T> {
  Node._(this.graph, String? label, this.sensitive)
    : _label = label,
      id = graph._nextId() {
    graph.observer?.onEvent(NodeCreated(ref));
  }

  /// The graph this node belongs to.
  final Graph graph;

  /// Graph-unique id.
  final int id;

  /// `source` or `derived`. A getter, not a field: one slot less per node.
  String get kind;

  /// Whether events must never show this node's value (INV-51).
  final bool sensitive;

  final String? _label;

  /// Name used in error messages and diagnostics. Built on first use, so
  /// nodes without an explicit label cost no string until one is needed.
  String get label => _label ?? '$kind#$id';

  /// A reference to this node for events.
  NodeRef get ref => NodeRef(id, label, kind, sensitive: sensitive);

  int _version = 0;
  bool _disposed = false;

  /// Every computation linked to this node: derived nodes that read it and
  /// live effects and watchers. Allocated on the first one.
  List<_Computation> _observers = _noObservers;

  /// How many of [_observers] are live (see [observerCount]).
  int _liveObservers = 0;

  /// A slot for the code that created this node (the container keeps its
  /// per-node bookkeeping here instead of in maps keyed by node: a watch
  /// and an unwatch then cost field reads, not hash lookups).
  Object? owner;

  /// Scratch mark for `_Computation._resubscribe`.
  int _epochMark = 0;

  /// Increases each time the value changes.
  int get version {
    _refresh();
    return _version;
  }

  /// Brings [_version] up to date: commits a pending source write, or
  /// re-validates a derived node.
  void _refresh();

  /// Whether [dispose] has been called.
  bool get isDisposed => _disposed;

  /// The current value. Inside a derived node or an effect, reading this
  /// records a dependency.
  T get value;

  /// The current value, without recording a dependency.
  T peek() {
    // Same as graph.untracked(() => value), without allocating a closure on
    // every read (it showed up in the F0.8 profile).
    final graph = this.graph;
    final previous = graph._active;
    graph._active = null;
    try {
      return value;
    } finally {
      graph._active = previous;
    }
  }

  /// Number of live computations observing this node: effects, watchers and
  /// derived nodes that are live themselves. Derived nodes that only read it
  /// (and stay linked, ADR-0024) do not count.
  int get observerCount => _liveObservers;

  /// Releases this node. Reading or writing it afterwards throws
  /// [DisposedNodeError].
  void dispose();

  void _addObserver(_Computation observer) {
    if (_observers.isEmpty) {
      _observers = [observer];
    } else {
      _observers.add(observer);
      if (_observers.length > _indexedObservers) {
        graph._observerIndex[this]?[observer] = _observers.length - 1;
      }
    }
  }

  /// Positions of the observers of a node with many of them, for removal in
  /// constant time. Built on the first removal, dropped when the list is
  /// small again; small lists are searched.
  static Map<_Computation, int> _indexOf(List<_Computation> observers) =>
      Map.identity()
        ..addAll({for (var i = 0; i < observers.length; i++) observers[i]: i});

  void _removeObserver(_Computation observer) {
    // The shared empty list must never be modified.
    final observers = _observers;
    if (observers.isEmpty) return;
    // Swap with the last observer instead of List.remove, which shifts every
    // later element: releasing 10k keys that share one dependency was
    // quadratic (312 ms; keyed_async benchmark). Observer order is not part
    // of any guarantee: effects are ordered by when they were marked.
    // A node with many observers keeps an index (a search per removal made
    // releasing n watchers of one node quadratic, 20k keys took 4x 10k).
    final index = observers.length > _indexedObservers
        ? (graph._observerIndex[this] ??= _indexOf(observers))
        : null;
    final last = observers.length - 1;
    if (identical(observers[last], observer)) {
      observers.removeLast();
      index?.remove(observer);
    } else {
      final i = index != null
          ? (index.remove(observer) ?? -1)
          : observers.indexOf(observer);
      if (i < 0) return;
      final moved = observers[last];
      observers[i] = moved;
      observers.removeLast();
      index?[moved] = i;
    }
    if (index != null && observers.length <= _indexedObservers) {
      graph._observerIndex[this] = null;
    }
  }

  void _checkNotDisposed() {
    if (_disposed) throw DisposedNodeError(label);
  }
}

/// A writable node.
final class SourceNode<T> extends Node<T> {
  SourceNode._(
    Graph graph,
    this._value,
    Equality<T>? equals,
    String? label,
    bool sensitive,
  ) : _equals = equals,
      super._(graph, label, sensitive);

  @override
  String get kind => 'source';

  /// The last write to this source, for causes.
  int _lastWriteId = 0;

  /// The committed value; [version] identifies it.
  T _value;

  /// A written value not yet committed. Writes are committed when the source
  /// is next read or validated, and only bump [version] if the committed
  /// value actually changes. So `A -> B -> A` inside a batch is no change at
  /// all (INV-02).
  T? _pending;
  bool _hasPending = false;
  final Equality<T>? _equals;

  @override
  void _refresh() {
    if (!_hasPending) return;
    final next = _pending as T;
    _hasPending = false;
    _pending = null;
    final equals = _equals;
    if (!(equals == null ? _value == next : equals(_value, next))) {
      _value = next;
      _version++;
      graph.observer?.onEvent(
        NodeChanged(
          ref,
          _version,
          graph._describe(sensitive, next),
          Cause(writeId: _lastWriteId),
        ),
      );
    }
  }

  @override
  T get value {
    _checkNotDisposed();
    if (_hasPending) _refresh();
    graph._track(this);
    return _value;
  }

  @override
  T peek() {
    // Nothing is tracked here, so the active computation need not be
    // cleared (F0.8: avoids a try/finally on every untracked read).
    _checkNotDisposed();
    if (_hasPending) _refresh();
    return _value;
  }

  /// Writes a new value. Does nothing if it equals the current value.
  set value(T next) {
    _checkNotDisposed();
    final active = graph._active;
    if (active is DerivedNode) {
      throw WriteDuringComputeError(label, active.label);
    }
    final equals = _equals;
    if (!_hasPending &&
        (equals == null ? _value == next : equals(_value, next))) {
      return;
    }
    _pending = next;
    _hasPending = true;
    final writeId = _lastWriteId = ++graph._writeCounter;
    graph._currentWriteId = writeId;
    final observer = graph.observer;
    if (observer != null) {
      final context = graph._writeContext;
      observer.onEvent(
        SourceWritten(
          ref,
          writeId,
          graph._describe(sensitive, next),
          causedBy: context?.writeId,
          writer: context?.writer.ref,
        ),
      );
    }
    final observers = _observers;
    // Unobserved: nothing to mark and nothing can have been queued (F0.8).
    if (observers.isEmpty) return;
    // Observers re-validate by version, so a write that is undone before
    // they look is not treated as a change.
    // Marking never subscribes or unsubscribes, so the list cannot change
    // while it is iterated, and it does not throw: no try/finally needed.
    graph._batchDepth++;
    _markAll(observers, _State.check, writeId);
    graph._batchDepth--;
    graph._requestFlush();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    graph.observer?.onEvent(NodeDisposed(ref));
  }
}

/// Shared dependency tracking for derived nodes and effects.
mixin _Computation {
  Graph get _graph;
  String get label;
  NodeRef get ref;

  List<Node<Object?>> _deps = _noDeps;
  List<int> _depVersions = _noVersions;

  // Tracking state of the current run. A computation usually reads the same
  // dependencies in the same order as last time; reads are matched against
  // the previous list position by position, which allocates nothing and
  // skips resubscribing. Only when a read differs ("diverges") is a new list
  // built.
  int _cursor = 0;
  bool _diverged = false;

  /// The dependency recorded last in this run.
  Node<Object?>? _lastDependency;
  List<Node<Object?>>? _newDeps;
  List<int>? _newDepVersions;
  _State _state = _State.dirty;

  /// The write whose propagation last marked this computation.
  int _causeWriteId = 0;

  /// The next computation in the graph's pending queue.
  _Computation? _nextPending;

  /// Whether this computation is linked to its dependencies (listed as
  /// their observer).
  bool get _isSubscribed;

  /// Whether this computation counts as a live observer of what it reads.
  bool get _isLive;

  /// Records [node] as read by the current run. The common case (the same
  /// dependency as last time at this position) is small enough to inline
  /// at every read; the rest is out of line (ADR-0024).
  @pragma('vm:prefer-inline')
  void _addDependency(Node<Object?> node) {
    // The same node read again right away (a loop over one source): one
    // comparison (reactivity suite repeatedObservers).
    if (identical(_lastDependency, node)) return;
    _lastDependency = node;
    final cursor = _cursor;
    if (!_diverged && cursor < _deps.length && identical(_deps[cursor], node)) {
      _depVersions[cursor] = node._version;
      _cursor = cursor + 1;
      return;
    }
    _addDependencySlow(node);
  }

  @pragma('vm:never-inline')
  void _addDependencySlow(Node<Object?> node) {
    if (!_diverged) {
      final cursor = _cursor;
      // A repeated read of a dependency already matched in this run.
      for (var i = 0; i < cursor; i++) {
        if (identical(_deps[i], node)) return;
      }
      _diverged = true;
      _newDeps = _deps.sublist(0, cursor);
      _newDepVersions = _depVersions.sublist(0, cursor);
    }
    final deps = _newDeps!;
    for (var i = 0; i < deps.length; i++) {
      if (identical(deps[i], node)) return;
    }
    deps.add(node);
    _newDepVersions!.add(node._version);
  }

  /// Runs [body] while recording dependencies, then replaces the previous
  /// dependency list and updates subscriptions (INV-03).
  R _track<R>(R Function() body) {
    final previousActive = _startTracking();
    try {
      return body();
    } finally {
      _finishTracking(previousActive);
    }
  }

  /// Makes this the active computation; returns the previous one for
  /// [_finishTracking].
  _Computation? _startTracking() {
    // A computation never runs inside itself: a derived node that reads
    // itself throws CycleError before recomputing.
    final graph = _graph;
    final previousActive = graph._active;
    _cursor = 0;
    _diverged = false;
    _lastDependency = null;
    graph._active = this;
    return previousActive;
  }

  /// Restores [previousActive] and replaces the dependency list with the one
  /// recorded since [_startTracking].
  void _finishTracking(_Computation? previousActive) {
    _graph._active = previousActive;
    _lastDependency = null;
    final oldDeps = _deps;
    if (_diverged) {
      _deps = _newDeps!;
      _depVersions = _newDepVersions!;
      _newDeps = null;
      _newDepVersions = null;
      if (_isSubscribed) _resubscribe(oldDeps, _deps);
    } else if (_cursor < oldDeps.length) {
      // Same order, but fewer dependencies than last time.
      _deps = oldDeps.sublist(0, _cursor);
      _depVersions = _depVersions.sublist(0, _cursor);
      if (_isSubscribed) {
        for (var i = _cursor; i < oldDeps.length; i++) {
          _unsubscribeFrom(oldDeps[i]);
        }
      }
    }
    // Otherwise the dependencies are exactly the same: nothing to do.
  }

  void _resubscribe(List<Node<Object?>> oldDeps, List<Node<Object?>> newDeps) {
    if (oldDeps.isEmpty) {
      // A first run: everything is new.
      for (final dep in newDeps) {
        _subscribeTo(dep);
      }
      return;
    }
    // Compared with marks on the nodes, not identity sets: nothing is
    // allocated when nothing changes membership (ADR-0024). Both lists are
    // worked out before any subscription, whose hooks may run other code.
    final graph = _graph;
    final inNew = ++graph._epoch;
    for (final dep in newDeps) {
      dep._epochMark = inNew;
    }
    final kept = ++graph._epoch;
    List<Node<Object?>>? removed;
    for (final dep in oldDeps) {
      if (dep._epochMark == inNew) {
        dep._epochMark = kept;
      } else {
        (removed ??= []).add(dep);
      }
    }
    List<Node<Object?>>? added;
    for (final dep in newDeps) {
      if (dep._epochMark != kept) (added ??= []).add(dep);
    }
    if (removed != null) {
      for (final dep in removed) {
        _unsubscribeFrom(dep);
      }
    }
    if (added != null) {
      for (final dep in added) {
        _subscribeTo(dep);
      }
    }
  }

  void _subscribeTo(Node<Object?> dep) {
    // Inside a bulk, this observer may still be listed with a pending
    // removal: cancel the removal instead of listing it twice.
    final pending = _graph._pendingRemovals;
    if (pending == null || !(pending[dep]?.remove(this) ?? false)) {
      dep._addObserver(this);
    }
    if (_isLive) _graph._addLive(dep);
  }

  void _unsubscribeFrom(Node<Object?> dep) {
    final live = _isLive;
    final pending = _graph._pendingRemovals;
    if (pending != null) {
      (pending[dep] ??= Set<_Computation>.identity()).add(this);
    } else {
      dep._removeObserver(this);
    }
    if (live) _graph._removeLive(dep);
  }

  /// Re-validates dependencies in read order. Returns the first one that
  /// changed, or null.
  // Inlined: in a deep chain, validation recurses through this and
  // `_updateIfNeeded`; one frame per level instead of two (F0.8 profile).
  @pragma('vm:prefer-inline')
  Node<Object?>? _changedDependency() {
    for (var i = 0; i < _deps.length; i++) {
      final dep = _deps[i];
      // A type test instead of the virtual `dep._refresh()`: direct calls
      // the compiler can inline (F0.8 AOT profile).
      if (dep is SourceNode<Object?>) {
        if (dep._hasPending) dep._refresh();
      } else {
        (dep as DerivedNode<Object?>)._validate();
      }
      if (dep._version != _depVersions[i]) return dep;
    }
    return null;
  }

  /// Appends [node] to the dependencies outside a tracked run (see
  /// [WatcherNode.extend] and [EffectNode.extend]).
  void _extendWith(Node<Object?> node) {
    for (final dep in _deps) {
      if (identical(dep, node)) return;
    }
    node._refresh();
    _deps = [..._deps, node];
    _depVersions = [..._depVersions, node._version];
    if (_isSubscribed) _subscribeTo(node);
  }

  Cause _cause(Node<Object?>? changed) => changed == null
      ? Cause.initial
      : Cause(writeId: _causeWriteId, changedDependency: changed.ref);
}

/// A node computed from other nodes.
final class DerivedNode<T> extends Node<T> with _Computation {
  DerivedNode._(
    Graph graph,
    this._compute,
    Equality<T>? equals,
    String? label,
    bool sensitive,
  ) : _equals = equals,
      super._(graph, label, sensitive);

  @override
  String get kind => 'derived';

  final T Function() _compute;
  final Equality<T>? _equals;

  T? _value;

  /// The error of the last computation, if it threw. One field for error
  /// and stack: most nodes never fail (F0.8 memory).
  _Failure? _failure;
  DerivedNode<Object?>? _computingParent;

  bool _hasValue = false;
  bool _computing = false;

  /// Linked to its dependencies: from the first computation to dispose.
  bool _linked = false;

  /// Number of times [_compute] has run. For tests and diagnostics.
  int computeCount = 0;

  @override
  Graph get _graph => graph;

  @override
  bool get _isSubscribed => _linked;

  @override
  bool get _isLive => _liveObservers > 0;

  /// The nodes read by the last computation, in read order.
  List<Node<Object?>> get dependencies => List.unmodifiable(_deps);

  @override
  T get value {
    _validate();
    graph._track(this);
    final failure = _failure;
    if (failure != null) {
      Error.throwWithStackTrace(failure.error, failure.stack);
    }
    return _value as T;
  }

  @override
  T peek() {
    // See SourceNode.peek: validation and recomputation manage the active
    // computation themselves; this read itself is not tracked.
    _validate();
    final failure = _failure;
    if (failure != null) {
      Error.throwWithStackTrace(failure.error, failure.stack);
    }
    return _value as T;
  }

  @override
  void _refresh() => _validate();

  /// The fresh check of [_updateIfNeeded], inlined at read sites so a clean
  /// read costs no call (F0.8 AOT profile). When it passes, the node is
  /// neither disposed (no value) nor being computed (a computation never
  /// starts from this state).
  @pragma('vm:prefer-inline')
  void _validate() {
    if (_state == _State.clean && _hasValue) return;
    _updateIfNeeded();
  }

  void _updateIfNeeded() {
    if (_disposed) throw DisposedNodeError(label);
    if (_computing) {
      // Walk the chain from the innermost node back to this one, collecting
      // the nodes in between; the cycle is this -> ... -> this.
      final between = <String>[];
      for (
        var node = graph._computingTop;
        node != null && !identical(node, this);
        node = node._computingParent
      ) {
        between.add(node.label);
      }
      throw CycleError([label, ...between.reversed, label]);
    }
    if (_state == _State.clean && _hasValue) return;
    // In progress for the whole validation, not only the recomputation: a
    // dependency being validated may read this node back (INV-04).
    _computing = true;
    _computingParent = graph._computingTop;
    graph._computingTop = this;
    try {
      if (!_hasValue) {
        _recompute(null);
      } else {
        final changed = _changedDependency();
        if (changed != null) _recompute(changed);
      }
    } finally {
      graph._computingTop = _computingParent;
      _computingParent = null;
      _computing = false;
    }
    _state = _State.clean;
  }

  /// Recomputes; [changedDependency] is what made it necessary (null for the
  /// first computation).
  void _recompute(Node<Object?>? changedDependency) {
    computeCount++;
    final observer = graph.observer;
    final stopwatch = observer == null ? null : (Stopwatch()..start());
    // Not `_track(_compute)`: the generic call instantiated type arguments
    // on every recompute, and the equality helper was not inlined (F0.8 AOT
    // profile of the diamond, ~9% together).
    T? next;
    Object? error;
    StackTrace? errorStack;
    final previousActive = _startTracking();
    try {
      next = _compute();
    } on Object catch (e, stack) {
      error = e;
      errorStack = stack;
    }
    _finishTracking(previousActive);
    if (!_linked && !_disposed) {
      // First computation: link to what it read (ADR-0024). Later ones keep
      // the links up to date in _finishTracking.
      _linked = true;
      for (final dep in _deps) {
        _subscribeTo(dep);
      }
    }
    final bool changed;
    if (error != null) {
      // An error is always treated as a change (INV-31: it must be seen).
      _failure = _Failure(error, errorStack!);
      _hasValue = true;
      _value = null;
      _version++;
      changed = true;
    } else {
      final equals = _equals;
      changed =
          !_hasValue ||
          _failure != null ||
          !(equals == null ? _value == next : equals(_value as T, next as T));
      _failure = null;
      _value = next;
      _hasValue = true;
      if (changed) _version++;
    }
    if (observer != null) {
      final cause = _cause(changedDependency);
      observer.onEvent(NodeComputed(ref, cause, changed, stopwatch!.elapsed));
      if (error != null) {
        observer.onEvent(ComputationFailed(ref, error, errorStack!));
      }
      if (changed) {
        observer.onEvent(
          NodeChanged(
            ref,
            _version,
            error != null
                ? '<error: ${error.runtimeType}>'
                : graph._describe(sensitive, next),
            cause,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    if (_linked) {
      for (final dep in _deps) {
        _unsubscribeFrom(dep);
      }
      _linked = false;
    }
    // What read it recomputes on its next read (a container resolves the
    // definition again then, ADR-0024).
    _markAll(_observers, _State.dirty, graph._currentWriteId);
    _deps = _noDeps;
    _depVersions = _noVersions;
    _value = null;
    _failure = null;
    _hasValue = false;
    _disposed = true;
    graph.observer?.onEvent(NodeDisposed(ref));
  }
}

/// A side effect that re-runs when a node it read changes.
final class EffectNode with _Computation {
  EffectNode._(this._graph, this._run, String? label)
    : _label = label,
      id = _graph._nextId() {
    _graph.observer?.onEvent(NodeCreated(ref));
  }

  @override
  final Graph _graph;

  /// Graph-unique id.
  final int id;

  final String? _label;

  @override
  String get label => _label ?? 'effect#$id';

  /// A reference to this effect for events.
  @override
  NodeRef get ref => NodeRef(id, label, 'effect');

  final void Function() _run;
  bool _disposed = false;

  /// Whether this effect is linked in the graph's pending queue. Usually the
  /// same as "not clean", except after [runIfStale] ran it early: it stays
  /// linked until the flush reaches it, and must not be linked twice.
  bool _queued = false;

  /// Registered with [Graph.maintain], and counted in
  /// `Graph._staleMaintainers` while scheduled.
  bool _maintainer = false;
  bool _countedStale = false;

  void _countStale() {
    if (!_maintainer || _countedStale) return;
    _countedStale = true;
    _graph._staleMaintainers++;
  }

  void _uncountStale() {
    if (!_countedStale) return;
    _countedStale = false;
    _graph._staleMaintainers--;
  }

  /// Number of times the effect body has run. For tests and diagnostics.
  int runCount = 0;

  /// Whether [dispose] has been called.
  bool get isDisposed => _disposed;

  @override
  bool get _isSubscribed => !_disposed;

  @override
  bool get _isLive => !_disposed;

  /// The nodes read by the last run, in read order.
  List<Node<Object?>> get dependencies => List.unmodifiable(_deps);

  void _mark(_State state) {
    if (_disposed) return;
    if (_state == _State.clean) {
      _state = state;
      _causeWriteId = _graph._currentWriteId;
      if (_maintainer) _countStale();
      if (!_queued) {
        _queued = true;
        _graph._enqueue(this);
      }
    } else if (state == _State.dirty) {
      _state = _State.dirty;
    }
  }

  /// Called by the flush when this is queued.
  void _runIfNeeded() {
    _queued = false;
    _validateAndRun();
  }

  /// Runs the effect now if something it read changed since its last run,
  /// instead of waiting for the scheduler. Used so that a read of a node an
  /// effect maintains (an async node's state) is never stale (ADR-0007).
  ///
  /// Does nothing inside a derived computation, where writes are not
  /// allowed (the scheduled run still happens), or while this effect runs.
  void runIfStale() {
    if (_disposed || _state == _State.clean) return;
    final active = _graph._active;
    if (active is DerivedNode || identical(active, this)) return;
    _graph._batchDepth++;
    try {
      _validateAndRun();
    } finally {
      _graph._batchDepth--;
    }
    _graph._requestFlush();
  }

  void _validateAndRun() {
    if (_disposed) return;
    try {
      if (_state == _State.dirty) {
        _execute(null);
      } else {
        final changed = _changedDependency();
        if (changed != null) _execute(changed);
      }
    } finally {
      // Even if validation or the run throws, the effect must be clean, or it
      // could never be scheduled again (INV-13).
      if (_state != _State.dirty) {
        _state = _State.clean;
        _uncountStale();
      }
    }
  }

  /// Runs the effect; [changedDependency] is what made it necessary (null for
  /// the first run or a self-triggered rerun).
  void _execute(Node<Object?>? changedDependency) {
    runCount++;
    final graph = _graph;
    graph._effectRunsInFlush++;
    _state = _State.clean;
    final writesBefore = graph._writeCounter;
    final observer = graph.observer;
    if (observer == null) {
      // Without an observer (outside DevTools) there is no write context to
      // set and no event to send: one try/finally and a direct call
      // (reactivity suite profile, ADR-0024).
      final previousActive = _startTracking();
      try {
        _run();
      } finally {
        _finishTracking(previousActive);
      }
    } else {
      _executeObserved(observer, changedDependency);
    }
    // The run may have written a node it read (it was not subscribed yet on
    // the first run, so it was not notified). If so, it is already stale.
    // Without a write during the run, the versions it recorded are current.
    if (!_disposed &&
        graph._writeCounter != writesBefore &&
        _changedDependency() != null) {
      _mark(_State.dirty);
    }
  }

  void _executeObserved(
    GraphObserver observer,
    Node<Object?>? changedDependency,
  ) {
    final stopwatch = Stopwatch()..start();
    final previousContext = _graph._writeContext;
    // A first run has no cause (its write id is still 0).
    _graph._writeContext = WriteContext._(
      _causeWriteId == 0 ? null : _causeWriteId,
      this,
    );
    try {
      _track(_run);
    } on Object catch (error, stack) {
      observer.onEvent(ComputationFailed(ref, error, stack));
      rethrow;
    } finally {
      _graph._writeContext = previousContext;
      observer.onEvent(
        EffectRan(ref, _cause(changedDependency), stopwatch.elapsed),
      );
    }
  }

  /// Whether the effect body is running right now (reads are recorded).
  bool get isTracking => identical(_graph._active, this);

  /// Adds [node] to this effect's dependencies outside its run: for reads
  /// made after an `await` in work the run started. The next run replaces
  /// the list as usual.
  void extend(Node<Object?> node) {
    if (_disposed || isTracking) return;
    _extendWith(node);
  }

  /// Stops the effect and unsubscribes it from everything it read. It never
  /// runs again (INV-20).
  void dispose() {
    if (_disposed) return;
    for (final dep in _deps) {
      _unsubscribeFrom(dep);
    }
    _deps = _noDeps;
    _depVersions = _noVersions;
    _disposed = true;
    _uncountStale();
    if (_maintainer) _graph._maintainers.remove(this);
    _graph.observer?.onEvent(NodeDisposed(ref));
  }
}

/// Tracks what an external body reads and reports, once, when any of it
/// changes. See [Graph.watcher].
final class WatcherNode with _Computation {
  WatcherNode._(this._graph, this._onInvalidate, String? label)
    : _label = label,
      id = _graph._nextId() {
    // Not clean until first tracked: marks are ignored before that.
    _state = _State.dirty;
    _graph.observer?.onEvent(NodeCreated(ref));
  }

  @override
  final Graph _graph;

  /// Graph-unique id.
  final int id;

  final String? _label;
  final void Function() _onInvalidate;
  bool _disposed = false;

  @override
  String get label => _label ?? 'watcher#$id';

  /// A reference to this watcher for events.
  @override
  NodeRef get ref => NodeRef(id, label, 'watcher');

  /// Whether [dispose] has been called.
  bool get isDisposed => _disposed;

  /// Number of times [_onInvalidate] has been called. For tests.
  int invalidationCount = 0;

  @override
  bool get _isSubscribed => !_disposed;

  @override
  bool get _isLive => !_disposed;

  /// The nodes read by the last [track], in read order.
  List<Node<Object?>> get dependencies => List.unmodifiable(_deps);

  /// Runs [body], recording the nodes it reads as this watcher's
  /// dependencies (replacing the previous ones), and re-arms invalidation.
  T track<T>(T Function() body) {
    if (_disposed) throw DisposedNodeError(label);
    _state = _State.clean;
    final writesBefore = _graph._writeCounter;
    final result = _track(body);
    // A node read during the body may have changed during the body. The
    // write could not schedule this watcher (it was not subscribed yet), so
    // queue it and ask for a flush here.
    if (!_disposed &&
        _graph._writeCounter != writesBefore &&
        _changedDependency() != null) {
      _mark(_State.dirty);
      _graph._requestFlush();
    }
    return result;
  }

  /// Whether [track] is running right now (reads are being recorded).
  bool get isTracking => identical(_graph._active, this);

  /// Adds [node] to the current dependencies without a [track] call: for
  /// reads that belong to the last build but happen after it returned, such
  /// as a `LayoutBuilder` callback during layout. The next [track] replaces
  /// the list as usual.
  void extend(Node<Object?> node) {
    if (_disposed || isTracking) return;
    _extendWith(node);
  }

  void _mark(_State state) {
    if (_disposed || _state != _State.clean) return;
    _state = state;
    _causeWriteId = _graph._currentWriteId;
    _graph._enqueue(this);
  }

  /// Called by the flush when this is queued.
  void _runIfNeeded() {
    if (_disposed || _state == _State.clean) return;
    // A write that was undone before the flush is not a change.
    if (_state == _State.check && _changedDependency() == null) {
      _state = _State.clean;
      return;
    }
    // Stays non-clean until tracked again, so it reports only once.
    _state = _State.dirty;
    invalidationCount++;
    _onInvalidate();
  }

  /// Unsubscribes from everything. It never reports again.
  void dispose() {
    if (_disposed) return;
    for (final dep in _deps) {
      _unsubscribeFrom(dep);
    }
    _deps = _noDeps;
    _depVersions = _noVersions;
    _disposed = true;
    _graph.observer?.onEvent(NodeDisposed(ref));
  }
}

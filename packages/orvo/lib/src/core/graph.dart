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

  int _batchDepth = 0;

  /// Effects marked by [DerivedNode.invalidate] while a derived node was
  /// computing: flushed when the outermost computation ends.
  bool _flushAfterCompute = false;

  /// Derived nodes invalidated while they were being validated or
  /// computed: each computes again before its validation ends.
  List<DerivedNode<Object?>>? _invalidatedWhileComputing;

  /// The computation recording reads right now (a [DerivedNode], an
  /// [EffectNode] or a [WatcherNode]), or null.
  Object? get activeComputation => _active;

  /// Whether a [batch] is running: effects wait for its end.
  bool get inBatch => _batchDepth > 0;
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

  /// Nodes that lost their last live observer inside [bulkUnsubscribe],
  /// reported at its end if they are still unobserved then.
  List<Node<Object?>>? _pendingUnobserved;

  /// Counts one more live observer of [node]; at the first, the node becomes
  /// live, and so do the dependencies of a derived node.
  void _addLive(Node<Object?> node) {
    if (node._liveObservers++ != 0) return;
    if (node is DerivedNode<Object?>) {
      for (var link = node._deps; link != null; link = link.nextDep) {
        _addLive(link.dep);
      }
    }
    onObserved?.call(node);
  }

  /// Counts one live observer of [node] less; at the last, the node stops
  /// being live, and so do the dependencies of a derived node.
  void _removeLive(Node<Object?> node) {
    if (--node._liveObservers != 0) return;
    if (node is DerivedNode<Object?>) {
      for (var link = node._deps; link != null; link = link.nextDep) {
        _removeLive(link.dep);
      }
    }
    final deferred = _pendingUnobserved;
    if (deferred != null) {
      deferred.add(node);
    } else {
      onUnobserved?.call(node);
    }
  }

  /// Runs [body], reporting the nodes it leaves unobserved
  /// ([onUnobserved]) once, at its end, if they are still unobserved then.
  /// Releasing many keyed nodes at once then reports each node once, after
  /// all of them are gone. Unlinking itself is O(1) (links, ADR-0025).
  void bulkUnsubscribe(void Function() body) {
    if (_pendingUnobserved != null) {
      body();
      return;
    }
    final unobserved = _pendingUnobserved = [];
    try {
      body();
    } finally {
      _pendingUnobserved = null;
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

  /// Called for each node a [WatcherNode] reads, directly or through
  /// derived nodes, when the watcher stops being paused (ADR-0045): a
  /// query invalidated while only paused watchers watched it loads now.
  void Function(Node<Object?> node)? onResumed;

  /// How many live watchers are paused. While none is, [isActivelyObserved]
  /// is the observer count and costs nothing more.
  int _pausedWatchers = 0;

  /// Whether a live computation that is not paused observes [node]: an
  /// effect, a watcher that is not [WatcherNode.paused], or a live derived
  /// node actively observed itself (ADR-0045). Paused watchers keep a node
  /// live ([Node.observerCount]), so it is not released, but they do not
  /// make a trigger load it.
  bool isActivelyObserved(Node<Object?> node) {
    if (node._liveObservers == 0) return false;
    if (_pausedWatchers == 0) return true;
    return _activelyObserved(node, Set.identity());
  }

  bool _activelyObserved(Node<Object?> node, Set<Node<Object?>> seen) {
    for (var link = node._subs; link != null; link = link.nextSub) {
      final sub = link.sub;
      switch (sub) {
        case WatcherNode():
          if (!sub._disposed && !sub._paused) return true;
        case EffectNode():
          if (!sub._disposed) return true;
        case DerivedNode<Object?>():
          if (sub._liveObservers > 0 &&
              seen.add(sub) &&
              _activelyObserved(sub, seen)) {
            return true;
          }
      }
    }
    return false;
  }

  /// Reports [watcher]'s dependencies, and through derived nodes theirs,
  /// to [onResumed], each once.
  void _resumed(WatcherNode watcher) {
    final callback = onResumed;
    if (callback == null) return;
    final seen = Set<Node<Object?>>.identity();
    void visit(Node<Object?> node) {
      if (!seen.add(node)) return;
      if (node is DerivedNode<Object?>) {
        for (var link = node._deps; link != null; link = link.nextDep) {
          visit(link.dep);
        }
      }
      callback(node);
    }

    for (var link = watcher._deps; link != null; link = link.nextDep) {
      visit(link.dep);
    }
  }

  /// Called before a derived node computes again (not before its first
  /// computation), so its owner can release what the previous computation
  /// built (`ref.onDispose`, ADR-0039). Null until someone needs it: a
  /// recompute then costs one null check.
  void Function(DerivedNode<Object?> node)? beforeRecompute;

  /// Called for every dependency link a computation creates: `dependency`
  /// was read for the first time by `dependent` (a [DerivedNode], an
  /// [EffectNode] or a [WatcherNode]). Called after the computation's run
  /// has finished tracking, or right after [EffectNode.extend]. Null unless
  /// a container has subtree scopes (ADR-0031): then it costs one null
  /// check per new link and nothing per reused one.
  void Function(Node<Object?> dependency, Object dependent)? onLinked;

  /// Calls [visit] with each node [computation] read last time, in read
  /// order. [computation] is a [DerivedNode], an [EffectNode] or a
  /// [WatcherNode] (ADR-0031: a scope walks down a shared node's
  /// dependencies).
  void forEachDependency(
    Object computation,
    void Function(Node<Object?> node) visit,
  ) {
    if (computation is! _Computation) return;
    for (var link = computation._deps; link != null; link = link.nextDep) {
      visit(link.dep);
    }
  }

  /// Calls [visit] with each computation that read [node]: [DerivedNode]s,
  /// [EffectNode]s and [WatcherNode]s (ADR-0031: a scope walks up from a
  /// node that started reading an override). The list must not change
  /// while it is visited.
  void forEachSubscriber(
    Node<Object?> node,
    void Function(Object computation) visit,
  ) {
    for (var link = node._subs; link != null; link = link.nextSub) {
      visit(link.sub);
    }
  }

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

  /// Runs [body] with [catchUp] turned off: scheduled maintainers wait for
  /// the next read or flush after it. For a container deciding where a
  /// node lives (ADR-0031): its reads must not run other async work that
  /// could read the node being created.
  T withoutCatchUp<T>(T Function() body) {
    if (_catchingUp) return body();
    _catchingUp = true;
    try {
      return body();
    } finally {
      _catchingUp = false;
    }
  }

  void _catchUpEffect(EffectNode effect, Set<Object> visited) {
    if (effect._disposed || !visited.add(effect)) return;
    for (final dep in effect._dependencyList) {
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
      for (final dep in node._dependencyList) {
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
      active._addDependency(node);
    } else if (active is EffectNode) {
      active._addDependency(node);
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
    if (item is Node<Object?>) queue.addAll(item._subscriberList);
    if (item is _Computation) queue.addAll(item._dependencyList);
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
        dependents: refs(item._subscriberList),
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
        dependencies: refs(item._dependencyList),
        dependents: refs(item._subscriberList),
        runs: item.computeCount,
      );
    case EffectNode():
      return NodeSnapshot(
        node: item.ref,
        version: 0,
        state: stateOf(item, item._disposed),
        value: null,
        dependencies: refs(item._dependencyList),
        dependents: const [],
        runs: item.runCount,
      );
    case WatcherNode():
      return NodeSnapshot(
        node: item.ref,
        version: 0,
        state: stateOf(item, item._disposed),
        value: null,
        dependencies: refs(item._dependencyList),
        dependents: const [],
        runs: item.trackCount,
      );
  }
  throw ArgumentError.value(item);
}

/// Marks every subscriber from [first] on with [state], and everything
/// downstream of the derived nodes it newly marks with "check".
///
/// The last subscriber of a list is followed in the loop instead of by a
/// call, so a chain is marked without recursion; a node with subscribers
/// left to visit recurses (no stack to allocate). Type tests and direct
/// calls instead of the virtual `_mark`, which the AOT compiler cannot
/// inline through the mixin (ADR-0024).
void _markSubs(_Link first, _State state, int writeId) {
  _Link? link = first;
  var current = state;
  while (link != null) {
    final sub = link.sub;
    link = link.nextSub;
    if (sub is DerivedNode<Object?>) {
      if (sub._state == _State.clean) {
        sub
          .._state = current
          .._causeWriteId = writeId;
        final next = sub._subs;
        if (next != null) {
          if (link != null) {
            _markSubs(next, _State.check, writeId);
          } else {
            link = next;
            current = _State.check;
          }
        }
      } else if (current == _State.dirty) {
        sub._state = _State.dirty;
      }
    } else if (sub is EffectNode) {
      sub._mark(current);
    } else {
      (sub as WatcherNode)._mark(current);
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

  /// Every computation that read this node, oldest first: derived nodes,
  /// effects and watchers (links, see `_Link`).
  _Link? _subs;
  _Link? _subsTail;

  /// How many of the subscribers are live (see [observerCount]).
  int _liveObservers = 0;

  /// A slot for the code that created this node (the container keeps its
  /// per-node bookkeeping here instead of in maps keyed by node: a watch
  /// and an unwatch then cost field reads, not hash lookups).
  Object? owner;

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

  void _appendSub(_Link link) {
    final tail = _subsTail;
    link.prevSub = tail;
    if (tail == null) {
      _subs = link;
    } else {
      tail.nextSub = link;
    }
    _subsTail = link;
  }

  void _unlinkSub(_Link link) {
    final prev = link.prevSub, next = link.nextSub;
    if (prev == null) {
      _subs = next;
    } else {
      prev.nextSub = next;
    }
    if (next == null) {
      _subsTail = prev;
    } else {
      next.prevSub = prev;
    }
    link
      ..prevSub = null
      ..nextSub = null;
  }

  /// The subscribers, oldest first (diagnostics).
  List<_Computation> get _subscriberList => [
    for (var link = _subs; link != null; link = link.nextSub) link.sub,
  ];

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
    final writeId = ++graph._writeCounter;
    final observer = graph.observer;
    if (observer != null) {
      // Write ids as causes are only read by observer events (the observer
      // is fixed when the graph is created): not stored without one.
      _lastWriteId = writeId;
      graph._currentWriteId = writeId;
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
    final subs = _subs;
    // Unobserved: nothing to mark and nothing can have been queued (F0.8).
    if (subs == null) return;
    // Observers re-validate by version, so a write that is undone before
    // they look is not treated as a change.
    // Marking never subscribes or unsubscribes, so the list cannot change
    // while it is iterated; it only queues effects and never flushes, so it
    // needs no batch around it.
    _markSubs(subs, _State.check, writeId);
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

  /// The dependencies, in the order they were last read: a list of links,
  /// each also in its dependency's subscriber list (ADR-0025).
  _Link? _deps;

  /// While tracking, the last link this run has read (the next read is
  /// matched against the link after it); otherwise the last link.
  _Link? _depsTail;

  /// Links this run created; their liveness is counted when the run ends,
  /// so hooks never run inside a computation. Allocated only when a run
  /// reads something new.
  List<_Link>? _newLinks;

  _State _state = _State.dirty;

  /// The write whose propagation last marked this computation.
  int _causeWriteId = 0;

  /// The next computation in the graph's pending queue.
  _Computation? _nextPending;

  /// Whether this computation counts as a live observer of what it reads.
  bool get _isLive;

  /// Records [node] as read by the current run. A run usually reads what
  /// the last one read, in the same order: the link after the last one read
  /// is reused, which allocates nothing. Small enough to inline at every
  /// read; the rest is out of line.
  @pragma('vm:prefer-inline')
  void _addDependency(Node<Object?> node) {
    final tail = _depsTail;
    // The same node read again right away (a loop over one source).
    if (tail != null && identical(tail.dep, node)) return;
    final next = tail == null ? _deps : tail.nextDep;
    if (next != null && identical(next.dep, node)) {
      next.version = node._version;
      _depsTail = next;
      return;
    }
    _addDependencySlow(node, tail, next);
  }

  @pragma('vm:never-inline')
  void _addDependencySlow(Node<Object?> node, _Link? tail, _Link? next) {
    // A dependency already read earlier in this run.
    for (var link = _deps; link != null; link = link.nextDep) {
      if (identical(link.dep, node)) {
        link.version = node._version;
        return;
      }
      if (identical(link, tail)) break;
    }
    final link = _Link(node, this, node._version)
      ..prevDep = tail
      ..nextDep = next;
    if (next != null) next.prevDep = link;
    if (tail != null) {
      tail.nextDep = link;
    } else {
      _deps = link;
    }
    _depsTail = link;
    node._appendSub(link);
    (_newLinks ??= []).add(link);
  }

  /// Runs [body] while recording dependencies, then drops the ones it did
  /// not read again (INV-03).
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
    _depsTail = null;
    graph._active = this;
    return previousActive;
  }

  /// Restores [previousActive], drops the links this run did not read
  /// again, and counts the liveness of what it read for the first time.
  void _finishTracking(_Computation? previousActive) {
    _graph._active = previousActive;
    final tail = _depsTail;
    final stale = tail == null ? _deps : tail.nextDep;
    if (stale != null) {
      if (tail == null) {
        _deps = null;
      } else {
        tail.nextDep = null;
      }
      _dropLinks(stale);
    }
    final added = _newLinks;
    if (added != null) {
      _newLinks = null;
      if (_isLive) {
        for (final link in added) {
          _graph._addLive(link.dep);
        }
      }
      final onLinked = _graph.onLinked;
      if (onLinked != null) {
        for (final link in added) {
          onLinked(link.dep, this);
        }
      }
    }
  }

  /// Unlinks [first] and every link after it from their dependencies.
  void _dropLinks(_Link first) {
    final live = _isLive;
    final graph = _graph;
    for (_Link? link = first; link != null;) {
      final next = link.nextDep;
      link.dep._unlinkSub(link);
      link
        ..prevDep = null
        ..nextDep = null;
      if (live) graph._removeLive(link.dep);
      link = next;
    }
  }

  /// Unlinks every dependency (dispose).
  void _dropAllLinks() {
    final first = _deps;
    _deps = null;
    _depsTail = null;
    if (first != null) _dropLinks(first);
  }

  /// Re-validates dependencies in read order. Returns the first one that
  /// changed, or null.
  // Inlined: in a deep chain, validation recurses through this and
  // `_updateIfNeeded`; one frame per level instead of two (F0.8 profile).
  @pragma('vm:prefer-inline')
  Node<Object?>? _changedDependency() {
    for (var link = _deps; link != null; link = link.nextDep) {
      final dep = link.dep;
      // A type test instead of the virtual `dep._refresh()`: direct calls
      // the compiler can inline (F0.8 AOT profile).
      if (dep is SourceNode<Object?>) {
        if (dep._hasPending) dep._refresh();
      } else {
        (dep as DerivedNode<Object?>)._validate();
      }
      if (dep._version != link.version) return dep;
    }
    return null;
  }

  /// The dependencies, in read order (diagnostics, tests).
  List<Node<Object?>> get _dependencyList => [
    for (var link = _deps; link != null; link = link.nextDep) link.dep,
  ];

  /// Appends [node] to the dependencies outside a tracked run (see
  /// [WatcherNode.extend] and [EffectNode.extend]).
  void _extendWith(Node<Object?> node) {
    _Link? last;
    for (var link = _deps; link != null; link = link.nextDep) {
      if (identical(link.dep, node)) return;
      last = link;
    }
    node._refresh();
    final link = _Link(node, this, node._version)..prevDep = last;
    if (last == null) {
      _deps = link;
    } else {
      last.nextDep = link;
    }
    _depsTail = link;
    node._appendSub(link);
    if (_isLive) _graph._addLive(node);
    _graph.onLinked?.call(node, this);
  }

  Cause _cause(Node<Object?>? changed) => changed == null
      ? Cause.initial
      : Cause(writeId: _causeWriteId, changedDependency: changed.ref);
}

/// A dependency edge: [sub] read [dep] at [version]. Each link is in two
/// lists at once, [sub]'s dependencies and [dep]'s subscribers, so adding
/// and removing one is O(1) and a re-run reuses links in place (ADR-0025,
/// after alien_signals' `Link`).
final class _Link {
  _Link(this.dep, this.sub, this.version);

  final Node<Object?> dep;
  final _Computation sub;
  int version;

  _Link? prevSub;
  _Link? nextSub;
  _Link? prevDep;
  _Link? nextDep;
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

  /// Number of times [_compute] has run. For tests and diagnostics.
  int computeCount = 0;

  @override
  Graph get _graph => graph;

  @override
  bool get _isLive => _liveObservers > 0;

  /// The nodes read by the last computation, in read order.
  List<Node<Object?>> get dependencies => List.unmodifiable(_dependencyList);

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
      final again = graph._invalidatedWhileComputing;
      if (again != null && again.remove(this)) {
        // Invalidated while it was validated or computed (ADR-0031: a
        // scope's stand-in turned local): the reader gets the new value
        // now, and a change it can see.
        if (again.isEmpty) graph._invalidatedWhileComputing = null;
        _recompute(null);
      }
    } finally {
      graph._computingTop = _computingParent;
      _computingParent = null;
      _computing = false;
    }
    _state = _State.clean;
    if (graph._flushAfterCompute && graph._computingTop == null) {
      graph._flushAfterCompute = false;
      graph._requestFlush();
    }
  }

  /// Recomputes; [changedDependency] is what made it necessary (null for the
  /// first computation).
  void _recompute(Node<Object?>? changedDependency) {
    final before = graph.beforeRecompute;
    if (before != null && computeCount > 0) before(this);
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

  /// Makes this node recompute on its next read, as if a dependency had
  /// changed, and marks what reads it. For a container whose node now has
  /// to compute differently (a scope's shared node turning local,
  /// ADR-0031). If its validation or computation is in progress, it
  /// computes once more before that ends; effects it marks run when the
  /// outermost computation ends, never in the middle of one.
  void invalidate() {
    if (_disposed) return;
    if (_computing) {
      // Its validation or computation is in progress (possibly the very
      // computation that caused this): it computes once more before it
      // ends.
      (graph._invalidatedWhileComputing ??= []).add(this);
    } else {
      // A recompute without a changed dependency: as for a first
      // computation (no field for it: one more per node would cost every
      // node). The result counts as a change.
      _hasValue = false;
      _state = _State.dirty;
    }
    final subs = _subs;
    if (subs == null) return;
    _markSubs(subs, _State.check, graph._currentWriteId);
    // Not in the middle of a computation: an effect run now could read the
    // node being computed. The outermost one flushes when it ends.
    if (graph._computingTop != null) {
      graph._flushAfterCompute = true;
    } else {
      graph._requestFlush();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _dropAllLinks();
    // What read it recomputes on its next read (a container resolves the
    // definition again then, ADR-0024).
    final subs = _subs;
    if (subs != null) _markSubs(subs, _State.dirty, graph._currentWriteId);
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
  bool get _isLive => !_disposed;

  /// The nodes read by the last run, in read order.
  List<Node<Object?>> get dependencies => List.unmodifiable(_dependencyList);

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
    _dropAllLinks();
    _disposed = true;
    _uncountStale();
    if (_maintainer) _graph._maintainers.remove(this);
    _graph.observer?.onEvent(NodeDisposed(ref));
  }
}

/// Tracks what an external body reads and reports, once, when any of it
/// changes. See [Graph.watcher].
final class WatcherNode with _Computation {
  /// How many times [track] ran: a widget's builds. For diagnostics.
  int trackCount = 0;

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
  bool get _isLive => !_disposed;

  /// The nodes read by the last [track], in read order.
  List<Node<Object?>> get dependencies => List.unmodifiable(_dependencyList);

  /// Runs [body], recording the nodes it reads as this watcher's
  /// dependencies (replacing the previous ones), and re-arms invalidation.
  T track<T>(T Function() body) {
    if (_disposed) throw DisposedNodeError(label);
    trackCount++;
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

  bool _paused = false;

  /// Whether this watcher is paused (ADR-0045): a widget in a hidden
  /// subtree. A paused watcher still keeps what it reads live and is still
  /// told of changes, but it does not count for
  /// [Graph.isActivelyObserved]: a trigger does not load a query only
  /// paused watchers watch. Setting it back to false reports what it reads
  /// to [Graph.onResumed].
  bool get paused => _paused;
  set paused(bool value) {
    if (_disposed || value == _paused) return;
    _paused = value;
    if (value) {
      _graph._pausedWatchers++;
    } else {
      _graph._pausedWatchers--;
      _graph._resumed(this);
    }
  }

  /// Unsubscribes from everything. It never reports again.
  void dispose() {
    if (_disposed) return;
    if (_paused) {
      _paused = false;
      _graph._pausedWatchers--;
    }
    _dropAllLinks();
    _disposed = true;
    _graph.observer?.onEvent(NodeDisposed(ref));
  }
}

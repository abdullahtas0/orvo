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
/// - A derived node with no observers is not subscribed to anything; it
///   validates on read against the graph's global version (lazy, INV-02, and
///   collectable, INV-21).
///
/// This library must not import Flutter (ADR-0004, INV-40).
library;

import 'errors.dart';
import 'scheduler.dart';

/// Decides whether two values are equal. Defaults to `==` (INV-05).
typedef Equality<T> = bool Function(T previous, T next);

bool _defaultEquals(Object? a, Object? b) => a == b;

/// Maximum number of flush passes before [EffectLoopError] is thrown.
const int maxFlushPasses = 100;

/// An isolated reactive graph. Nodes from different graphs must not be mixed.
final class Graph {
  /// Creates a graph. [scheduler] decides when effects run after writes;
  /// reads are always current regardless of it.
  Graph({this.scheduler = const SyncScheduler()});

  /// Decides when pending effects run.
  final FlushScheduler scheduler;

  int _globalVersion = 0;
  int _batchDepth = 0;
  int _idCounter = 0;
  bool _flushing = false;
  bool _flushScheduled = false;

  /// The computation (derived node or effect) currently tracking reads.
  _Computation? _active;

  /// Derived nodes currently computing, outermost first. Used for cycle paths.
  final List<DerivedNode<Object?>> _computingStack = [];

  final List<EffectNode> _pending = [];

  /// Creates a writable node.
  SourceNode<T> source<T>(T initial, {Equality<T>? equals, String? label}) =>
      SourceNode<T>._(this, initial, equals, label);

  /// Creates a node computed from other nodes. [compute] runs lazily, on the
  /// first read, and again only when a dependency it read has changed.
  DerivedNode<T> derived<T>(
    T Function() compute, {
    Equality<T>? equals,
    String? label,
  }) => DerivedNode<T>._(this, compute, equals, label);

  /// Creates an effect: [run] executes now and again whenever a node it read
  /// has changed. Call [EffectNode.dispose] to stop it.
  EffectNode effect(void Function() run, {String? label}) {
    final effect = EffectNode._(this, run, label);
    if (_batchDepth > 0) {
      _pending.add(effect);
    } else {
      _batchDepth++;
      try {
        effect._execute();
      } finally {
        _batchDepth--;
      }
      _requestFlush();
    }
    return effect;
  }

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

  void _track(Node<Object?> node) {
    final active = _active;
    if (active != null) active._addDependency(node);
  }

  /// Asks the scheduler to run pending effects, unless a batch is open, a
  /// flush is running (it will pick them up) or one is already scheduled.
  void _requestFlush() {
    if (_batchDepth > 0 || _flushing || _flushScheduled || _pending.isEmpty) {
      return;
    }
    _flushScheduled = true;
    scheduler.schedule(_runScheduledFlush);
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
    final errors = <(Object, StackTrace)>[];
    try {
      var passes = 0;
      while (_pending.isNotEmpty) {
        if (++passes > maxFlushPasses) {
          // Leave the looping effects clean, so a later change can schedule
          // them again instead of leaving them stuck (INV-13).
          for (final effect in _pending) {
            effect._state = _State.clean;
          }
          _pending.clear();
          errors.add((EffectLoopError(maxFlushPasses), StackTrace.current));
          break;
        }
        final batch = List<EffectNode>.of(_pending);
        _pending.clear();
        for (final effect in batch) {
          // One failing effect must not stop the others (INV-12).
          try {
            effect._runIfNeeded();
          } on Object catch (error, stack) {
            errors.add((error, stack));
          }
        }
      }
    } finally {
      _flushing = false;
    }
    // Every error is reported, none is dropped (INV-31).
    if (errors.length == 1) {
      Error.throwWithStackTrace(errors.single.$1, errors.single.$2);
    }
    if (errors.isNotEmpty) throw EffectErrors(errors);
  }

  String _nextLabel(String kind) => '$kind#${++_idCounter}';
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
  Node._(this.graph, String? label, String kind)
    : label = label ?? graph._nextLabel(kind);

  /// The graph this node belongs to.
  final Graph graph;

  /// Name used in error messages and diagnostics.
  final String label;

  int _version = 0;
  bool _disposed = false;

  final List<_Computation> _observers = [];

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
  T peek() => graph.untracked(() => value);

  /// Number of computations observing this node. For tests and diagnostics.
  int get observerCount => _observers.length;

  /// Releases this node. Reading or writing it afterwards throws
  /// [DisposedNodeError].
  void dispose();

  void _addObserver(_Computation observer) => _observers.add(observer);

  void _removeObserver(_Computation observer) => _observers.remove(observer);

  void _checkNotDisposed() {
    if (_disposed) throw DisposedNodeError(label);
  }
}

/// A writable node.
final class SourceNode<T> extends Node<T> {
  SourceNode._(Graph graph, this._value, Equality<T>? equals, String? label)
    : _equals = equals ?? _defaultEquals,
      super._(graph, label, 'source');

  /// The committed value; [version] identifies it.
  T _value;

  /// A written value not yet committed. Writes are committed when the source
  /// is next read or validated, and only bump [version] if the committed
  /// value actually changes. So `A -> B -> A` inside a batch is no change at
  /// all (INV-02).
  T? _pending;
  bool _hasPending = false;
  final Equality<T> _equals;

  @override
  void _refresh() {
    if (!_hasPending) return;
    final next = _pending as T;
    _hasPending = false;
    _pending = null;
    if (!_equals(_value, next)) {
      _value = next;
      _version++;
    }
  }

  @override
  T get value {
    _checkNotDisposed();
    _refresh();
    graph._track(this);
    return _value;
  }

  /// Writes a new value. Does nothing if it equals the current value.
  set value(T next) {
    _checkNotDisposed();
    final active = graph._active;
    if (active is DerivedNode) {
      throw WriteDuringComputeError(label, active.label);
    }
    if (!_hasPending && _equals(_value, next)) return;
    _pending = next;
    _hasPending = true;
    graph._globalVersion++;
    graph._batchDepth++;
    try {
      // Observers re-validate by version, so a write that is undone before
      // they look is not treated as a change.
      for (final observer in List<_Computation>.of(_observers)) {
        observer._mark(_State.check);
      }
    } finally {
      graph._batchDepth--;
    }
    graph._requestFlush();
  }

  @override
  void dispose() {
    _disposed = true;
  }
}

/// Shared dependency tracking for derived nodes and effects.
mixin _Computation {
  Graph get _graph;
  String get label;

  List<Node<Object?>> _deps = const [];
  List<int> _depVersions = const [];
  List<Node<Object?>>? _newDeps;
  List<int>? _newDepVersions;

  /// Dependencies recorded in the current run, to keep edges unique.
  Set<Node<Object?>>? _newDepSet;
  _State _state = _State.dirty;

  /// Whether this computation is subscribed to its dependencies.
  bool get _isSubscribed;

  void _mark(_State state);

  void _addDependency(Node<Object?> node) {
    if (!_newDepSet!.add(node)) return;
    _newDeps!.add(node);
    _newDepVersions!.add(node._version);
  }

  /// Runs [body] while recording dependencies, then replaces the previous
  /// dependency list and updates subscriptions (INV-03).
  R _track<R>(R Function() body) {
    // A computation never runs inside itself: a derived node that reads
    // itself throws CycleError before recomputing.
    final graph = _graph;
    final previousActive = graph._active;
    _newDeps = [];
    _newDepVersions = [];
    _newDepSet = Set<Node<Object?>>.identity();
    graph._active = this;
    try {
      return body();
    } finally {
      graph._active = previousActive;
      final oldDeps = _deps;
      _deps = _newDeps!;
      _depVersions = _newDepVersions!;
      _newDeps = null;
      _newDepVersions = null;
      _newDepSet = null;
      if (_isSubscribed) _resubscribe(oldDeps, _deps);
    }
  }

  void _resubscribe(List<Node<Object?>> oldDeps, List<Node<Object?>> newDeps) {
    final kept = Set<Node<Object?>>.identity()..addAll(newDeps);
    for (final dep in oldDeps) {
      if (!kept.contains(dep)) _unsubscribeFrom(dep);
    }
    final old = Set<Node<Object?>>.identity()..addAll(oldDeps);
    for (final dep in newDeps) {
      if (!old.contains(dep)) _subscribeTo(dep);
    }
  }

  void _subscribeTo(Node<Object?> dep) {
    final wasObserved = dep._observers.isNotEmpty;
    dep._addObserver(this);
    if (!wasObserved && dep is DerivedNode<Object?>) dep._onObserved();
  }

  void _unsubscribeFrom(Node<Object?> dep) {
    dep._removeObserver(this);
    if (dep._observers.isEmpty && dep is DerivedNode<Object?>) {
      dep._onUnobserved();
    }
  }

  /// Re-validates dependencies in read order. Returns true if one changed.
  bool _dependenciesChanged() {
    for (var i = 0; i < _deps.length; i++) {
      final dep = _deps[i];
      dep._refresh();
      if (dep._version != _depVersions[i]) return true;
    }
    return false;
  }
}

/// A node computed from other nodes.
final class DerivedNode<T> extends Node<T> with _Computation {
  DerivedNode._(Graph graph, this._compute, Equality<T>? equals, String? label)
    : _equals = equals ?? _defaultEquals,
      super._(graph, label, 'derived');

  final T Function() _compute;
  final Equality<T> _equals;

  T? _value;
  bool _hasValue = false;
  Object? _error;
  StackTrace? _errorStack;
  bool _computing = false;
  bool _subscribed = false;
  int _seenGlobalVersion = -1;

  /// Number of times [_compute] has run. For tests and diagnostics.
  int computeCount = 0;

  @override
  Graph get _graph => graph;

  @override
  bool get _isSubscribed => _subscribed;

  /// The nodes read by the last computation, in read order.
  List<Node<Object?>> get dependencies => List.unmodifiable(_deps);

  @override
  T get value {
    _updateIfNeeded();
    graph._track(this);
    if (_error != null) Error.throwWithStackTrace(_error!, _errorStack!);
    return _value as T;
  }

  @override
  void _refresh() => _updateIfNeeded();

  void _updateIfNeeded() {
    _checkNotDisposed();
    if (_computing) {
      final stack = graph._computingStack;
      final start = stack.indexOf(this);
      throw CycleError([
        for (final node in stack.sublist(start)) node.label,
        label,
      ]);
    }
    if (_state == _State.clean &&
        _hasValue &&
        (_isSubscribed || _seenGlobalVersion == graph._globalVersion)) {
      return;
    }
    // In progress for the whole validation, not only the recomputation: a
    // dependency being validated may read this node back (INV-04).
    _computing = true;
    graph._computingStack.add(this);
    try {
      if (!_hasValue || _state == _State.dirty || _dependenciesChanged()) {
        _recompute();
      }
    } finally {
      graph._computingStack.removeLast();
      _computing = false;
    }
    _state = _State.clean;
    _seenGlobalVersion = graph._globalVersion;
  }

  void _recompute() {
    computeCount++;
    T? next;
    Object? error;
    StackTrace? errorStack;
    try {
      next = _track(_compute);
    } on Object catch (e, stack) {
      error = e;
      errorStack = stack;
    }
    if (error != null) {
      // An error is always treated as a change (INV-31: it must be seen).
      _error = error;
      _errorStack = errorStack;
      _hasValue = true;
      _value = null;
      _version++;
      return;
    }
    final changed =
        !_hasValue || _error != null || !_equals(_value as T, next as T);
    _error = null;
    _errorStack = null;
    _value = next;
    _hasValue = true;
    if (changed) _version++;
  }

  @override
  void _mark(_State state) {
    if (_state == _State.clean) {
      _state = state;
      for (final observer in List<_Computation>.of(_observers)) {
        observer._mark(_State.check);
      }
    } else if (state == _State.dirty) {
      _state = _State.dirty;
    }
  }

  void _onObserved() {
    // Bring the dependency list up to date while still unsubscribed, so the
    // recompute (if any) does not subscribe, then subscribe exactly once.
    _updateIfNeeded();
    _subscribed = true;
    for (final dep in _deps) {
      _subscribeTo(dep);
    }
  }

  void _onUnobserved() {
    _subscribed = false;
    for (final dep in _deps) {
      _unsubscribeFrom(dep);
    }
    // No longer notified by pushes; validate against the global version.
    _seenGlobalVersion = -1;
  }

  @override
  void dispose() {
    if (_disposed) return;
    if (_subscribed) {
      _subscribed = false;
      for (final dep in _deps) {
        _unsubscribeFrom(dep);
      }
    }
    _deps = const [];
    _depVersions = const [];
    _value = null;
    _error = null;
    _hasValue = false;
    _disposed = true;
  }
}

/// A side effect that re-runs when a node it read changes.
final class EffectNode with _Computation {
  EffectNode._(this._graph, this._run, String? label)
    : label = label ?? _graph._nextLabel('effect');

  @override
  final Graph _graph;

  @override
  final String label;

  final void Function() _run;
  bool _disposed = false;

  /// Number of times the effect body has run. For tests and diagnostics.
  int runCount = 0;

  /// Whether [dispose] has been called.
  bool get isDisposed => _disposed;

  @override
  bool get _isSubscribed => !_disposed;

  /// The nodes read by the last run, in read order.
  List<Node<Object?>> get dependencies => List.unmodifiable(_deps);

  @override
  void _mark(_State state) {
    if (_disposed) return;
    if (_state == _State.clean) {
      _state = state;
      _graph._pending.add(this);
    } else if (state == _State.dirty) {
      _state = _State.dirty;
    }
  }

  void _runIfNeeded() {
    if (_disposed) return;
    try {
      if (_state == _State.dirty || _dependenciesChanged()) {
        _execute();
      }
    } finally {
      // Even if validation or the run throws, the effect must be clean, or it
      // could never be scheduled again (INV-13).
      if (_state != _State.dirty) _state = _State.clean;
    }
  }

  void _execute() {
    runCount++;
    _state = _State.clean;
    _track(_run);
    // The run may have written a node it read (it was not subscribed yet on
    // the first run, so it was not notified). If so, it is already stale.
    if (!_disposed && _dependenciesChanged()) _mark(_State.dirty);
  }

  /// Stops the effect and unsubscribes it from everything it read. It never
  /// runs again (INV-20).
  void dispose() {
    if (_disposed) return;
    for (final dep in _deps) {
      _unsubscribeFrom(dep);
    }
    _deps = const [];
    _depVersions = const [];
    _disposed = true;
  }
}

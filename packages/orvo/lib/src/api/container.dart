/// The container: where the values of definitions live.
library;

import 'dart:async';

import 'package:meta/meta.dart';

import '../core/errors.dart';
import '../core/graph.dart';
import '../core/lifecycle.dart';
import '../core/observer.dart';
import '../core/scheduler.dart';
import 'action_result.dart';
import 'async_value.dart';
import 'defs.dart';
import 'persist.dart' show DeletablePersistStore, PersistStore;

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

  /// Writes a state from its current value. For a `persisted` state whose
  /// store has not answered yet, [update] runs again on the stored value when
  /// it arrives: compute the new value from the argument, without side
  /// effects.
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
  ///
  /// `retry` is the retry policy of queries that do not set their own
  /// (ADR-0023); `RetryPolicy.none` turns retries off, for example in
  /// tests. `queryDefaults` gives them their freshness, cache time and
  /// refetch triggers (ADR-0044).
  OrvoContainer({
    List<Override> overrides = const [],
    FlushScheduler scheduler = const SyncScheduler(),
    GraphObserver? observer,
    ValueDescriber describeValue = describeTypeOnly,
    DateTime Function()? clock,
    this._retry,
    this._queryDefaults = const QueryDefaults(),
  }) : clock = clock ?? DateTime.now,
       graph = Graph(
         scheduler: scheduler,
         observer: observer,
         describeValue: describeValue,
       ),
       _overrides = {for (final o in overrides) ?o.def: o},
       _familyOverrides = {
         for (final o in overrides) ?o.family: o.familyReplacement!,
       },
       _parent = null {
    _root = this;
    graph
      ..onUnobserved = _onUnobserved
      ..onObserved = _onObserved
      ..onResumed = _onResumed;
  }

  /// A subtree scope of [parent] (ADR-0031).
  OrvoContainer._scoped(OrvoContainer parent, List<Override> overrides)
    : clock = parent.clock,
      graph = parent.graph,
      _retry = parent._retry,
      _queryDefaults = parent._queryDefaults,
      _overrides = {for (final o in overrides) ?o.def: o},
      _familyOverrides = {
        for (final o in overrides) ?o.family: o.familyReplacement!,
      },
      _parent = parent {
    _root = parent._root;
  }

  /// Creates a scope below this container (ADR-0031): a container that
  /// shares this one's graph and replaces [overrides] in it and in its own
  /// scopes.
  ///
  /// - A state or action that is not overridden is this container's:
  ///   writes from the scope reach it. An action reads and writes through
  ///   the scope that runs it.
  /// - A computed definition (derived, async, query) is shared with this
  ///   container unless it depends on an override, directly or through
  ///   other definitions; then the scope computes its own. This is
  ///   followed as dependencies change: nothing has to be declared.
  ///
  /// Dispose the scope when its subtree goes away; disposing this
  /// container disposes it too. A nested `OrvoScope` creates one.
  OrvoContainer scope({List<Override> overrides = const []}) {
    if (_disposed) throw StateError('OrvoContainer used after dispose');
    final child = OrvoContainer._scoped(this, overrides);
    _children.add(child);
    if (overrides.isNotEmpty) _root._registerScope(child);
    return child;
  }

  /// What queries that do not set their own use (ADR-0044).
  final QueryDefaults _queryDefaults;

  /// The container this scope was made from, or null for a root.
  final OrvoContainer? _parent;

  /// The root of this container's scope tree: itself for a root.
  late final OrvoContainer _root;

  final List<OrvoContainer> _children = [];

  /// Root only: what scopes override and what depends on it, while some
  /// scope overrides anything (ADR-0031).
  _ScopeRegistry? _registry;

  /// Root only: definitions and families a computation tried to read where
  /// creating the node threw (ADR-0031). A definition a scope overrides
  /// often throws outside it, so no node exists to link the reader to.
  /// Recorded on failure only, scopes or not: a scope made later must see
  /// the reads made before it.
  Expando<Set<Object>>? _failedReads;
  List<WeakReference<Object>>? _failedReaders;

  /// Root only: the effect of the async work reading after an await, for
  /// [_recordFailedRead] (no computation is active then).
  EffectNode? _lateReader;

  /// Root only: faults DevTools injected into the next run of an async
  /// node, by the id of its state node (ADR-0033). Null unless DevTools
  /// injected one.
  Map<int, QueryFault>? _faults;

  /// Helpers that show themselves in DevTools (offline queues), in this
  /// container.
  final List<DebugInspectable> _inspectables = [];

  /// Async values of this container tree waiting for a read or watch to
  /// run (ADR-0046). Zero on the usual path: then a watch checks nothing.
  int _staleAsync = 0;

  /// Whether an async value in this container waits for a read or watch
  /// to run (ADR-0046). Internal.
  @internal
  bool get hasStaleAsync => _root._staleAsync != 0;

  /// Before [def] is watched: an async value marked stale while nothing
  /// watched it starts its load now, so the watcher reads the new run, not
  /// the old result and then the new one (ADR-0046). Internal.
  @internal
  void wakeBeforeWatch(NodeDef<Object?> def) {
    if (!hasStaleAsync) return;
    final source = def is AsyncFutureDef
        ? (def as AsyncFutureDef<Object?>).source
        : def is AsyncDerivedDef
        ? def as AsyncDerivedDef<Object?>
        : null;
    if (source == null) return;
    final runner = _runnerFor(source);
    if (runner == null || !runner._stale) return;
    // In a derived computation (a `select` of the value, read and not
    // watched): it may not write, so the load starts right after it; the
    // next read of the derived value sees it.
    runner._outsideDerived(() => runner.reloadOnRead(future: false));
  }

  /// Shows [tool] in DevTools while this container lives. Internal.
  @internal
  void addInspectable(DebugInspectable tool) {
    _inspectables.add(tool);
    addDisposer(() => _inspectables.remove(tool));
  }

  /// The async nodes of this container and its scopes, for DevTools'
  /// query inspector (ADR-0033). Values are described with
  /// [describe]; sensitive ones are redacted (INV-51). Internal.
  @internal
  List<Map<String, Object?>> debugQueries(ValueDescriber describe) {
    final now = clock();
    final faults = _root._faults;
    return [
      for (final c in _scopeTree())
        for (final MapEntry(key: def, value: r) in c._asyncRunners.entries)
          r.debugJson(
            describe,
            now,
            key: (r.state.owner as _NodeInfo?)?.member?.key,
            sensitive: def.sensitive,
            scoped: !identical(c, this),
            fault: faults?[r.state.id],
          ),
    ];
  }

  /// The offline queues and other helpers of this container and its
  /// scopes, for DevTools. Internal.
  @internal
  List<Map<String, Object?>> debugTools(ValueDescriber describe) => [
    for (final c in _scopeTree())
      for (final (i, t) in c._inspectables.indexed)
        {'id': '${c._scopeIndex}:$i', ...t.debugJson(describe)},
  ];

  /// Runs a DevTools action on the async node whose state node has [id]:
  /// `invalidate`, `refetch`, `failNext`, `delayNext:<ms>` or `clearFault`
  /// (ADR-0033). Returns false if there is no such node. Internal.
  @internal
  bool debugQueryAction(int id, String action) {
    for (final c in _scopeTree()) {
      for (final r in c._asyncRunners.values) {
        if (r.state.id != id) continue;
        switch (action) {
          case 'invalidate':
            r.invalidate();
          case 'refetch':
            r.refresh();
          case 'failNext':
            (_root._faults ??= {})[id] = const QueryFault.fail();
          case 'clearFault':
            _root._faults?.remove(id);
          case final a when a.startsWith('delayNext:'):
            final ms = int.tryParse(a.substring('delayNext:'.length));
            if (ms == null || ms < 0) {
              throw ArgumentError.value(action, 'action');
            }
            (_root._faults ??= {})[id] = QueryFault.delay(
              Duration(milliseconds: ms),
            );
          default:
            throw ArgumentError.value(action, 'action');
        }
        return true;
      }
    }
    return false;
  }

  /// Runs a DevTools action on a helper listed by [debugTools]. Internal.
  @internal
  bool debugToolAction(String id, String action) {
    for (final c in _scopeTree()) {
      for (final (i, t) in c._inspectables.indexed) {
        if ('${c._scopeIndex}:$i' == id) {
          t.debugAction(action);
          return true;
        }
      }
    }
    return false;
  }

  /// [def]'s value if its node exists, else null: DevTools looks without
  /// creating anything. Internal.
  @internal
  T? peekIfCreated<T>(NodeDef<T> def) {
    final node = _nodes[_canonical(def)];
    return node == null || node.isDisposed ? null : node.peek() as T;
  }

  /// This container and its scopes, depth first.
  Iterable<OrvoContainer> _scopeTree() sync* {
    yield this;
    for (final child in _children) {
      yield* child._scopeTree();
    }
  }

  /// A stable id for this container among its root's scopes.
  late final int _scopeIndex = _root._nextScopeIndex++;
  int _nextScopeIndex = 0;

  void _recordFailedRead(
    Object? reader,
    NodeDef<Object?> def,
    ({Family<Object?, NodeDef<Object?>> family, Object? key})? member,
  ) {
    if (reader == null) return;
    final reads = _failedReads ??= Expando('failedReads');
    final keys = reads[reader];
    if (keys == null) {
      reads[reader] = Set.identity();
      (_failedReaders ??= []).add(WeakReference(reader));
    }
    reads[reader]!
      ..add(def)
      ..addAll([?member?.family]);
    final registry = _registry;
    if (registry != null &&
        (registry.counts.containsKey(def) ||
            (member != null && registry.counts.containsKey(member.family)))) {
      registry.spread(reader);
    }
  }

  /// Scope only: member definitions built from this scope's own family
  /// overrides.
  Set<NodeDef<Object?>>? _ownMembers;

  /// Scope only: the stand-ins for shared computed definitions.
  final Map<NodeDef<Object?>, _Proxy> _proxies = Map.identity();

  /// Scope only: cancel signals of shared actions this scope ran; they
  /// are cancelled when it is disposed.
  final Set<CancelSignal> _callerSignals = Set.identity();

  /// Whether [def] is overridden in this scope (directly or by a family
  /// override), so it lives here whatever it reads.
  bool _isLocal(NodeDef<Object?> def) =>
      _overrides.containsKey(def) || (_ownMembers?.contains(def) ?? false);

  /// Replaces the values of this scope's overrides; a nested `OrvoScope`
  /// calls it when it rebuilds (ADR-0031).
  ///
  /// A value given with `overrideWithValue` that changed (by `==`) is
  /// written to the local state, or recomputes the local derived value.
  /// `overrideWith` functions keep their first version. The overridden
  /// definitions must stay the same.
  void updateOverrides(List<Override> overrides) {
    if (_parent == null) {
      throw StateError('updateOverrides is for scopes (OrvoContainer.scope)');
    }
    final next = {for (final o in overrides) ?o.def: o};
    final families = {for (final o in overrides) ?o.family};
    if (next.length != _overrides.length ||
        !next.keys.every(_overrides.containsKey) ||
        families.length != _familyOverrides.length ||
        !families.every(_familyOverrides.containsKey)) {
      throw ArgumentError.value(
        overrides,
        'overrides',
        'A scope cannot add or remove overrides; give the OrvoScope a new '
            'key for a different set',
      );
    }
    batch(() {
      for (final MapEntry(key: def, value: override) in next.entries) {
        final previous = _overrides[def]!;
        if (!override.hasValue ||
            !previous.hasValue ||
            override.value == previous.value) {
          continue;
        }
        _overrides[def] = override;
        switch (_nodes[def]) {
          case final SourceNode<Object?> node:
            node.value = override.value;
          case final DerivedNode<Object?> node:
            node.invalidate();
          default:
        }
      }
    });
  }

  /// The graph holding this container's nodes. Internal: the graph is not
  /// part of the public API (read values through [Ref]).
  @internal
  final Graph graph;

  /// The time source for [AsyncData.updatedAt]; replaceable in tests.
  final DateTime Function() clock;

  /// The retry policy of queries that do not set their own (ADR-0023).
  final RetryPolicy? _retry;

  final Map<NodeDef<Object?>, _AsyncRunner<Object?>> _asyncRunners =
      Map.identity();
  final Map<NodeDef<Object?>, _ActionRunnerBase> _actionRunners =
      Map.identity();

  final Map<NodeDef<Object?>, Override> _overrides;
  final Map<
    Family<Object?, NodeDef<Object?>>,
    Family<Object?, NodeDef<Object?>>
  >
  _familyOverrides;

  /// The definition each family key resolves to in this container
  /// (ADR-0021): the first one made for it, or the override's.
  final Map<_Key, NodeDef<Object?>> _members = {};

  final Set<_Key> _releaseCandidates = {};
  Timer? _releaseTimer;

  /// Queries that lost their last watcher, checked on [_unwatchedTimer].
  /// A list with a flag on each runner (`_AsyncRunner.unwatchedQueued`):
  /// no hashing per unwatch.
  final List<_AsyncRunner<Object?>> _unwatchedCandidates = [];
  Timer? _unwatchedTimer;

  // Queries (ADR-0023).
  final Set<_AsyncRunner<Object?>> _queries = Set.identity();
  LifecycleHook? _queriesVisible;
  LifecycleHook? _queriesHidden;
  void Function()? _stopOnline;
  final Map<NodeDef<Object?>, Node<Object?>> _nodes = Map.identity();
  // A set: stopping a listener removes it in O(1) (a list made stopping
  // 10k listeners quadratic; keyed_async benchmark).
  _Listener? _firstListener;
  bool _disposed = false;

  /// The app lifecycle, as a graph node with hooks (ADR-0012). A scope
  /// uses its root's.
  late final LifecycleController lifecycle =
      _parent?.lifecycle ?? LifecycleController(graph);

  @override
  OrvoContainer get container => this;

  /// A snapshot of every node, effect and widget watcher in this container
  /// with their edges, for DevTools and diagnostics. It has no side
  /// effects: nothing is computed and pending writes stay pending; values
  /// are described like observer events (type only by default, sensitive
  /// nodes redacted).
  GraphSnapshot inspect() => inspectGraph(_nodes.values);

  /// The node backing [def] in this container, created on first use.
  /// Internal: nodes are not part of the public API (read values through
  /// [Ref]).
  @internal
  Node<T> nodeOf<T>(NodeDef<T> def) => _node(def) as Node<T>;

  /// [nodeOf] without the cast to the call site's type: casting to
  /// `Node<T>` is a generic type test on every read.
  @pragma('vm:prefer-inline')
  Node<Object?> _node(NodeDef<Object?> def) {
    final cached = def.cacheNode;
    if (identical(def.cacheOwner, this) &&
        !(cached as Node<Object?>).isDisposed) {
      if (graph.hasStaleMaintainers) graph.catchUp();
      return cached;
    }
    return _resolveNode(def);
  }

  Node<Object?> _resolveNode(NodeDef<Object?> original) {
    var def = original;
    final member = memberOf(def);
    if (member != null) def = _resolve(def, member);
    final parent = _parent;
    if (parent != null) {
      if (_disposed) throw StateError('OrvoContainer used after dispose');
      // A state or action that is not overridden is the parent's
      // (ADR-0031).
      if ((def is StateDef || def is ActionDef) && !_isLocal(def)) {
        return parent._node(def);
      }
    }
    final existing = _nodes[def];
    if (existing != null) {
      // Async nodes are written by effects. If a change has scheduled one
      // that has not run yet (Flutter runs effects in a microtask), run it,
      // and what it depends on, first: reads are never deferred (ADR-0007),
      // also for nodes that depend on async nodes (ADR-0020).
      if (graph.hasStaleMaintainers) graph.catchUp();
      // The cache on the definition is the root's: scopes look up their
      // own nodes.
      if (parent == null) {
        original
          ..cacheOwner = this
          ..cacheNode = existing;
      }
      return existing;
    }
    if (_disposed) throw StateError('OrvoContainer used after dispose');
    // With scopes, creating a node can turn a scope's stand-in local and
    // schedule what watches it (ADR-0031). Those effects run after the
    // node exists, not halfway through creating it, where reading it again
    // would look like a cycle.
    if ((parent != null || _root._registry != null) && !graph.inBatch) {
      return graph.batch(() => _resolveNode(original));
    }
    // Created with the definition's own value type (not the call site's T,
    // which may be a supertype such as num for an int state).
    // A definition read while its own node is being created (its initial
    // value, or the synchronous part of its first run, reads itself) would
    // otherwise get a second node, orphaned but still running.
    if (!_creating.add(def)) {
      final label = def.name ?? def.runtimeType.toString();
      throw CycleError([label, label]);
    }
    final Node<Object?> node;
    try {
      node = _create(def);
    } on Object {
      // A definition a scope overrides often has no value outside it (its
      // initial value throws). Reading it still makes the reader depend on
      // the override, though no node exists to link (ADR-0031).
      _root._recordFailedRead(
        graph.activeComputation ?? _root._lateReader,
        def,
        member,
      );
      rethrow;
    } finally {
      _creating.remove(def);
    }
    _nodes[def] = node;
    final restoring = _restoring;
    _restoring = null;
    if (restoring != null && restoring.$2 != null) {
      final (persist, store!, pending, initial) = restoring;
      final persister = _Persister(
        this,
        node as SourceNode<Object?>,
        persist,
        store,
        pending,
        initial,
      );
      _infoOf(node).persister = persister;
      _persisters.add(persister);
      _persistHidden ??= lifecycle.on(LifecycleTransition.hidden, () {
        for (final p in List.of(_persisters)) {
          p.flush();
        }
      });
    }
    if (member != null) {
      if (parent != null) _members[member] = def;
      _infoOf(node).member = member;
      // Released at the end of the turn unless something watches it.
      _scheduleRelease(member);
    } else if (def is AsyncDerivedDef<Object?>) {
      // A query only read, never watched, is released too (ADR-0041).
      final runner = _asyncRunners[def];
      if (runner != null && runner.release != null) {
        _scheduleGlobalRelease(runner);
      }
    }
    // A stream only read, never watched, is unsubscribed after this event
    // (ADR-0042).
    if (def is AsyncDerivedDef<Object?>) {
      final runner = _asyncRunners[def];
      if (runner != null && runner.isStream) _scheduleUnwatched(runner);
    }
    _root._registry?.markIfShadowed(node, def, member);
    if (parent == null) {
      original
        ..cacheOwner = this
        ..cacheNode = node;
    }
    return node;
  }

  /// The definition [def]'s family key resolves to in this container.
  NodeDef<T> _resolve<T>(NodeDef<T> def, _Key key) {
    if (def case AsyncFutureDef(source: final futureSource)) {
      final source = _resolve(futureSource, key) as AsyncDerivedDef<Object?>;
      nodeOf(source);
      return source.future as NodeDef<T>;
    }
    final existing = _members[key];
    if (existing != null) return existing as NodeDef<T>;
    final replacement = _familyOverrides[key.family];
    final parent = _parent;
    if (replacement == null && parent != null) {
      // The parent's member: recorded here once this scope makes a node
      // for it (ADR-0031).
      return parent._canonical(def);
    }
    final resolved = replacement == null
        ? def
        : buildMember(key.family, key.key, replacement);
    if (parent != null) (_ownMembers ??= Set.identity()).add(resolved);
    _members[key] = resolved;
    return resolved as NodeDef<T>;
  }

  NodeDef<T> _canonical<T>(NodeDef<T> def) {
    final member = memberOf(def);
    return member == null ? def : _resolve(def, member);
  }

  /// The container's bookkeeping for [node], created on first use.
  _NodeInfo _infoOf(Node<Object?> node) =>
      (node.owner ??= _parent == null ? _NodeInfo() : _ScopedInfo(this))
          as _NodeInfo;

  void _onUnobserved(Node<Object?> node) {
    final info = node.owner as _NodeInfo?;
    if (info == null) return;
    // The graph is the root's; a scope's node is the scope's to handle.
    if (info is _ScopedInfo && !identical(info.container, this)) {
      info.container._onUnobserved(node);
      return;
    }
    final query = info.query;
    if (query != null && query.hasUnwatchedWork && !query.watched) {
      _scheduleUnwatched(query);
    }
    final key = info.member;
    if (key != null) {
      _scheduleRelease(key);
    } else if (query != null) {
      _scheduleGlobalRelease(query);
    }
  }

  /// A query or paged list that is not in a family, unwatched now: released
  /// after its cache time unless watched again (ADR-0041, ADR-0050).
  void _scheduleGlobalRelease(_AsyncRunner<Object?> runner) {
    final options = runner.release;
    if (_disposed || options == null || options.keepAlive || runner.watched) {
      return;
    }
    runner.cacheTimer?.cancel();
    runner.cacheEndsAt = clock().add(options.cacheTime);
    runner.cacheTimer = Timer(options.cacheTime, () {
      runner.cacheTimer = null;
      _releaseGlobal(runner);
    });
  }

  void _releaseGlobal(_AsyncRunner<Object?> runner) {
    if (_disposed || runner.isDisposed || runner.watched) return;
    final def = runner.def;
    if (!identical(_asyncRunners[def], runner)) return;
    if (runner.awaited) {
      // Someone awaits this load's future: release after it (INV-32).
      runner.onPeriodEnd = () => _scheduleGlobalRelease(runner);
      return;
    }
    _asyncRunners.remove(def);
    runner.dispose();
    for (final NodeDef<Object?> d in [def, def.future]) {
      final node = _nodes.remove(d);
      if (node == null) continue;
      _runNodeDisposers(node);
      node.owner = null;
      node.dispose();
      if (identical(d.cacheOwner, this)) {
        d
          ..cacheOwner = null
          ..cacheNode = null;
      }
    }
    // Scopes below read it through stand-ins: they read the next node.
    void dropStandIns(OrvoContainer scope) {
      for (final NodeDef<Object?> d in [def, def.future]) {
        final proxy = scope._proxies[d];
        if (proxy != null && !proxy.switched) {
          scope._proxies.remove(d);
          scope._nodes.remove(d)?.dispose();
        }
      }
      scope._children.forEach(dropStandIns);
    }

    _children.forEach(dropStandIns);
  }

  void _onObserved(Node<Object?> node) {
    final info = node.owner as _NodeInfo?;
    if (info == null) return;
    if (info is _ScopedInfo && !identical(info.container, this)) {
      info.container._onObserved(node);
      return;
    }
    final query = info.query;
    if (query != null && query.cacheTimer != null) {
      query.cacheTimer!.cancel();
      query.cacheTimer = null;
    }
    if (info.member != null) {
      // Watched again within its cache time: keep it.
      // Leaving its bucket is enough: the bucket's timer skips it.
      info
        ..cacheBucket = null
        ..cacheExpired = false;
    }
    info.query?.onWatched();
  }

  /// A paused watcher (a widget in a hidden subtree) reads [node] and is
  /// shown again (ADR-0045).
  void _onResumed(Node<Object?> node) {
    final info = node.owner as _NodeInfo?;
    if (info == null) return;
    if (info is _ScopedInfo && !identical(info.container, this)) {
      info.container._onResumed(node);
      return;
    }
    info.query?.onResumed();
  }

  void _registerQuery(_AsyncRunner<Object?> query) {
    _queries.add(query);
    _infoOf(query.state).query = query;
    _infoOf(query.future).query = query;
    _queriesVisible ??= lifecycle.on(
      LifecycleTransition.visible,
      () => batch(() {
        for (final q in List.of(_queries)) {
          if (q.options!.refetchOnVisible &&
              q.activelyWatched &&
              q.shouldRefetch) {
            q.refresh();
          } else {
            q.schedulePoll();
          }
        }
      }),
    );
    _queriesHidden ??= lifecycle.on(LifecycleTransition.hidden, () {
      for (final q in _queries) {
        q.stopPolling();
      }
    });
    if (query.options!.refetchOnReconnect && _stopOnline == null) {
      _stopOnline = listen<bool>(online, (previous, next) {
        if (previous != false || !next) return;
        // Listeners run inside the write's flush: the reloads already
        // land together.
        for (final q in List.of(_queries)) {
          if (q.options!.refetchOnReconnect) q.refetchIfStale();
        }
      });
    }
  }

  void _unregisterQuery(_AsyncRunner<Object?> query) {
    _queries.remove(query);
    (query.state.owner as _NodeInfo?)?.query = null;
    (query.future.owner as _NodeInfo?)?.query = null;
  }

  /// The runner of [def] in this scope's view if one exists; never creates
  /// it (ADR-0048).
  _AsyncRunner<Object?>? _existingRunner(AsyncDerivedDef<Object?> def) {
    var resolved = def;
    final member = memberOf(def);
    if (member != null) {
      // Looked up, not registered: a key nobody read stays unknown.
      final existing = _members[member];
      if (existing == null) {
        if (_familyOverrides.containsKey(member.family)) return null;
        return _sharedRunner(def);
      }
      resolved = existing as AsyncDerivedDef<Object?>;
    }
    final runner = _asyncRunners[resolved];
    if (runner != null) return runner;
    if (_isLocal(resolved) || (_proxies[resolved]?.switched ?? false)) {
      return null;
    }
    return _sharedRunner(resolved);
  }

  /// The parent's runner of [def], if this scope would share it: not when
  /// it depends on something this scope overrides, where this scope would
  /// compute its own value (ADR-0031).
  _AsyncRunner<Object?>? _sharedRunner(AsyncDerivedDef<Object?> def) {
    final runner = _parent?._existingRunner(def);
    if (runner == null || _dependsOnShadowed(runner.state)) return null;
    return runner;
  }

  /// Makes [target] stale: a query (async definition), a key of a family,
  /// or a whole family (ADR-0023).
  void _invalidate(Invalidatable target, [bool restart = true]) {
    switch (target) {
      case AsyncDerivedDef<Object?>():
        final def = _canonical(target) as AsyncDerivedDef<Object?>;
        final runner = _asyncRunners[def];
        if (runner != null) {
          runner.invalidate(restart: restart);
        } else if (!_isLocal(def) && !(_proxies[def]?.switched ?? false)) {
          // Shared with the parent (ADR-0031).
          _parent?._invalidate(def, restart);
        }
      case Family<Object?, NodeDef<Object?>>():
        // Together: what depends on several keys runs once.
        batch(() {
          for (final entry in List.of(_members.entries)) {
            if (identical(entry.key.family, target)) {
              _asyncRunners[entry.value]?.invalidate(restart: restart);
            }
          }
          if (!_familyOverrides.containsKey(target)) {
            _parent?._invalidate(target, restart);
          }
        });
    }
  }

  /// Checks [query] after the current event, like a keyed release: an async
  /// dependent that re-runs drops its dependencies and watches them again
  /// after its awaits, which are microtasks.
  void _scheduleUnwatched(_AsyncRunner<Object?> query) {
    if (_disposed) return;
    if (!query.unwatchedQueued) {
      query.unwatchedQueued = true;
      _unwatchedCandidates.add(query);
    }
    _unwatchedTimer ??= Timer(Duration.zero, () {
      _unwatchedTimer = null;
      final candidates = List.of(_unwatchedCandidates);
      _unwatchedCandidates.clear();
      for (final q in candidates) {
        q.unwatchedQueued = false;
        if (!q.watched) q.onUnwatched();
      }
    });
  }

  /// Cache-time timers running (see [_releaseCandidatesNow]).
  final Set<_CacheBucket> _cacheBuckets = Set.identity();

  _CacheBucket _newCacheBucket(Duration cacheTime) {
    late final _CacheBucket bucket;
    bucket = _CacheBucket(
      Timer(cacheTime, () {
        _cacheBuckets.remove(bucket);
        for (final (info, key) in bucket.entries) {
          // Watched again or released since: no longer in this bucket.
          if (!identical(info.cacheBucket, bucket)) continue;
          info
            ..cacheBucket = null
            ..cacheExpired = true;
          _scheduleRelease(key);
        }
      }),
      clock(),
      cacheTime,
    );
    _cacheBuckets.add(bucket);
    return bucket;
  }

  void _scheduleRelease(_Key key) {
    if (_disposed) return;
    _releaseCandidates.add(key);
    if (_releaseTimer != null) return;
    // A timer, not a microtask: async work re-runs by dropping its
    // dependencies and watches them again after awaits on completed
    // futures, which are microtasks. Checking after them keeps those keys.
    _releaseTimer = Timer(Duration.zero, _releaseUnwatched);
  }

  /// Releases the keyed nodes that nothing watches (INV-34).
  void _releaseUnwatched() {
    _releaseTimer = null;
    // One pass per shared dependency for all the unsubscriptions below.
    graph.bulkUnsubscribe(_releaseCandidatesNow);
  }

  void _releaseCandidatesNow() {
    // Whole batches: taking `first` and removing it one at a time is
    // quadratic on a LinkedHashSet, whose removals leave holes that `first`
    // walks over (20k keys took 4x as long as 10k).
    // Keys found unwatched in this pass share one timer per cache time,
    // not one each (1000 timers made re-watching 1000 keys 2x slower than
    // riverpod in query_bench).
    Map<Duration, _CacheBucket>? buckets;
    while (_releaseCandidates.isNotEmpty && !_disposed) {
      final batch = _releaseCandidates.toList();
      _releaseCandidates.clear();
      for (final key in batch) {
        if (_disposed) return;
        final def = _members[key];
        if (def == null || _isWatched(def)) continue;
        // A keyed query or paged list is kept for its cache time first
        // (ADR-0023, ADR-0050). A scope's stand-in for a shared query goes
        // at once: the parent's query keeps the cache.
        final options = _asyncRunners[def]?.release;
        if (options != null && options.keepAlive) continue;
        if (options != null && options.cacheTime > Duration.zero) {
          final info = _infoOf(_nodes[def]!);
          if (info.cacheExpired) {
            info.cacheExpired = false;
          } else {
            if (info.cacheBucket == null) {
              final bucket = (buckets ??= {})[options.cacheTime] ??=
                  _newCacheBucket(options.cacheTime);
              info.cacheBucket = bucket;
              bucket.entries.add((info, key));
            }
            continue;
          }
        }
        final runner = _asyncRunners[def];
        if (runner != null && runner.awaited) {
          // Someone awaits this load's future: release after it (INV-32).
          runner.onPeriodEnd = () => _scheduleRelease(key);
          continue;
        }
        _release(key, def);
      }
    }
  }

  bool _isWatched(NodeDef<Object?> def) {
    if ((_nodes[def]?.observerCount ?? 0) > 0) return true;
    if (def is AsyncDerivedDef<Object?> &&
        (_nodes[def.future]?.observerCount ?? 0) > 0) {
      return true;
    }
    final runner = _asyncRunners[def];
    return runner != null && runner.future.observerCount > 0;
  }

  void _release(_Key key, NodeDef<Object?> def) {
    _members.remove(key);
    final persister = (_nodes[def]?.owner as _NodeInfo?)?.persister;
    if (persister != null) {
      _persisters.remove(persister);
      persister.close();
    }
    _asyncRunners.remove(def)?.dispose();
    for (final d in [def, if (def is AsyncDerivedDef) def.future]) {
      final node = _nodes.remove(d);
      if (node == null) continue;
      _runNodeDisposers(node);
      _proxies.remove(d)?.local?.dispose();
      (node.owner as _NodeInfo?)?.cacheBucket = null;
      node.owner = null;
      // Disposing a derived node unsubscribes it from its dependencies,
      // which schedules the keyed ones among them.
      node.dispose();
    }
  }

  /// Definitions whose node is being created right now.
  final Set<NodeDef<Object?>> _creating = Set.identity();

  /// Persisted states of this container (ADR-0028).
  final List<_Persister> _persisters = [];
  LifecycleHook? _persistHidden;

  /// Handed from the node factory to [_resolveNode]: the persisted state
  /// just created, its store, and its restore if it is still running.
  (Persist, PersistStore?, Future<Object?>?, Object? initial)? _restoring;

  /// Reads [persist]'s stored value: at once if the store and the codec
  /// answer synchronously, else as a future. Failures are reported and
  /// leave the initial value (ADR-0028).
  ({
    bool restored,
    Object? value,
    Future<Object?>? pending,
    PersistStore? store,
  })
  _restore(Persist persist) {
    final store = read(persist.store) as PersistStore?;
    if (store == null) {
      if (persist.storeRequired) throw MissingPersistStoreError(persist.key);
      // A restorable state where the platform has no restoration (web,
      // desktop) or the scope has no restorationId (ADR-0029).
      return (restored: false, value: null, pending: null, store: null);
    }
    void fail(Object error, StackTrace stackTrace) => persist.report(
      PersistError(persist.key, error, saving: false),
      stackTrace,
    );
    try {
      final closing = _Persister._closing[store]?[persist.key];
      // Reads once the last save of the key, which still runs, is stored.
      Future<Object?> readAfter(Future<void> closing) => closing
          .then((_) => store.read(persist.key))
          .then((text) => text == null ? _absent : persist.decode(text));
      if (closing != null && persist.merge != null) {
        final pending = readAfter(closing);
        return (restored: false, value: null, pending: pending, store: store);
      }
      final raw = store.read(persist.key);
      if (raw is Future<String?>) {
        if (closing != null) {
          raw.ignore();
          final pending = readAfter(closing);
          return (restored: false, value: null, pending: pending, store: store);
        }
        return (
          restored: false,
          value: null,
          pending: raw.then(
            (text) => text == null ? _absent : persist.decode(text),
          ),
          store: store,
        );
      }
      if (raw == null) {
        return (restored: false, value: null, pending: null, store: store);
      }
      final decoded = persist.decode(raw);
      if (decoded is Future<Object?>) {
        if (closing != null) decoded.ignore();
        final pending = closing == null ? decoded : readAfter(closing);
        return (restored: false, value: null, pending: pending, store: store);
      }
      return (restored: true, value: decoded, pending: null, store: store);
    } on Object catch (error, stackTrace) {
      if (persist.merge != null) {
        // Not to be written over: handled like an asynchronous failure.
        final failed = Future<Object?>.error(error, stackTrace);
        return (restored: false, value: null, pending: failed, store: store);
      }
      fail(error, stackTrace);
      return (restored: false, value: null, pending: null, store: store);
    }
  }

  /// Completes when the persisted [def] as it is now has been saved; null if
  /// it has been. For a state made with `persistedLog`.
  @internal
  Future<void>? savingOf(StateDef<Object?> def) =>
      (_node(def).owner as _NodeInfo?)?.persister?.saving;

  /// Changes that stay on their targets, on nodes made later too, in the
  /// order they are applied (ADR-0054).
  final List<StandingChanges> _standing = [];

  /// Makes [changes], in this order, the ones [owner] shows. Those it
  /// showed before and no longer lists are undone; the others stay where
  /// they are among the changes of their targets.
  @internal
  void showStanding(Object owner, List<StandingChanges> changes) {
    final listed = Set<StandingChanges>.identity()..addAll(changes);
    final known = Set<StandingChanges>.identity()..addAll(_standing);
    final gone = [
      for (final c in _standing)
        if (identical(c.owner, owner) && !listed.contains(c)) c,
    ];
    final added = [
      for (final c in changes)
        if (!known.contains(c)) c,
    ];
    if (gone.isEmpty && added.isEmpty) return;
    gone.forEach(_standing.remove);
    for (final c in added) {
      _standing.insert(c.placeIn(_standing), c);
    }
    batch(() {
      for (final entry in List.of(_asyncRunners.entries)) {
        final runner = entry.value;
        gone.forEach(runner.removeStanding);
        for (final c in added) {
          runner.addStanding(c, entry.key as AsyncDerivedDef<Object?>);
        }
      }
    });
  }

  /// The request of [changes] succeeded: they settle like the changes of
  /// `ref.optimistic`.
  @internal
  void settleStanding(StandingChanges changes, {required bool reload}) {
    _standing.remove(changes);
    batch(() {
      for (final runner in List.of(_asyncRunners.values)) {
        for (final layer in List.of(runner._layers)) {
          if (identical(layer.standing, changes)) {
            runner.settleLayer(layer, reload: reload);
          }
        }
      }
    });
  }

  /// Why the stored items of [def], made with `persistedLog`, could not be
  /// read; null if they are known.
  @internal
  PersistError? unreadOf(StateDef<Object?> def) =>
      (_node(def).owner as _NodeInfo?)?.persister?.unread;

  /// Reads the items of [unreadOf] again.
  @internal
  void readAgain(StateDef<Object?> def) =>
      (_node(def).owner as _NodeInfo?)?.persister?.readAgain();

  /// Gives the items of [unreadOf] up: what [def] holds replaces them.
  @internal
  void discardUnread(StateDef<Object?> def) =>
      (_node(def).owner as _NodeInfo?)?.persister?.discardUnread();

  /// Completes when the stored value of the persisted [def] has been read,
  /// or failed to be; null if nothing is being read.
  @internal
  Future<void>? restoringOf(StateDef<Object?> def) =>
      (_node(def).owner as _NodeInfo?)?.persister?.restoring;

  Node<Object?> _create(NodeDef<Object?> def) {
    if (_parent != null && !_isLocal(def)) {
      final shared = graph.withoutCatchUp(() => _createShared(def));
      if (shared != null) return shared;
    }
    return def.accept(_NodeFactory(this, _overrides[def]));
  }

  /// A stand-in for [def]'s node in the parent, or null if [def] must be
  /// computed in this scope because it depends on an override (ADR-0031).
  Node<Object?>? _createShared(NodeDef<Object?> def) {
    final parent = _parent!;
    switch (def) {
      case AsyncFutureDef<Object?>(:final source):
        _node(source);
        // A local runner: the factory returns its future.
        if (_asyncRunners.containsKey(source)) return null;
        final node = _newProxy(def);
        // Turned local, its runner not made yet: so does its future.
        if (_proxies[source]?.switched ?? false) _proxies[def]!.switched = true;
        return node;
      case DerivedDef<Object?>() || AsyncDerivedDef<Object?>():
        final parentNode = parent._node(def);
        // Computed, so what it reads is known. An async node's first run
        // waits for the end of the creating batch: what it reads then is
        // caught when it happens (and a shared future is wrapped, see
        // _ProxyFactory.visitAsyncFuture).
        if (parentNode is DerivedNode<Object?>) {
          try {
            parentNode.peek();
          } on Object {
            // An error is a value like any other here.
          }
        }
        if (_dependsOnShadowed(parentNode)) return null;
        return _newProxy(def);
      default:
        return null;
    }
  }

  Node<Object?> _newProxy(NodeDef<Object?> def) {
    final proxy = _Proxy(this, def);
    final node = def.accept(_ProxyFactory(proxy)) as DerivedNode<Object?>;
    proxy.node = node;
    _proxies[def] = proxy;
    _root._registry?.proxyOf[node] = proxy;
    return node;
  }

  /// [def] was shared and now depends on an override: compute it here
  /// from now on. What read the stand-in reads the local node next.
  ///
  /// Only marks the stand-in: this runs while the graph reports a new
  /// link, possibly in the middle of creating a node, and a local async
  /// node would start running user code right away. The local node is made
  /// when the stand-in is next read ([_localNodeFor]).
  void _makeLocal(NodeDef<Object?> def) {
    if (def is AsyncFutureDef<Object?>) return _makeLocal(def.source);
    final proxy = _proxies[def];
    if (proxy == null || proxy.switched || _disposed) return;
    proxy.switched = true;
    proxy.node.invalidate();
    if (def is AsyncDerivedDef<Object?>) {
      final future = _proxies[def.future];
      if (future != null && !future.switched) {
        future.switched = true;
        future.node.invalidate();
      }
    }
  }

  /// The local node of [def], a definition this scope shared and then
  /// turned local: made on first use.
  Node<Object?> _localNodeFor(NodeDef<Object?> def) {
    if (def is AsyncFutureDef<Object?>) {
      _localNodeFor(def.source);
      return _asyncRunners[def.source]!.future;
    }
    final proxy = _proxies[def]!;
    final existing = proxy.local;
    if (existing != null) return existing;
    if (!graph.inBatch) return graph.batch(() => _localNodeFor(def));
    if (!_creating.add(def)) {
      final label = def.name ?? def.runtimeType.toString();
      throw CycleError([label, label]);
    }
    try {
      final local = def.accept(_NodeFactory(this, null));
      proxy.local = local;
      final registry = _root._registry;
      if (registry != null) {
        registry.ownerOf[local] = proxy;
        if (def is AsyncDerivedDef<Object?>) {
          final future = _proxies[def.future];
          if (future != null) {
            registry.ownerOf[_asyncRunners[def]!.future] = future;
          }
        }
      }
      return local;
    } finally {
      _creating.remove(def);
    }
  }

  /// Whether [start], or what it depends on, is a node this scope
  /// overrides in an ancestor. Only tainted nodes can lead there.
  bool _dependsOnShadowed(Object start) {
    final registry = _root._registry;
    if (registry == null) return false;
    final seen = Set<Object>.identity();
    final stack = <Object>[start];
    while (stack.isNotEmpty) {
      final item = stack.removeLast();
      if (!seen.add(item)) continue;
      if (!identical(item, start) && registry.tainted[item] != true) {
        continue;
      }
      if (_failedToRead(item)) return true;
      if (item is Node<Object?>) {
        if (_shadows(item, registry)) return true;
        // A stand-in turned local reads its local node, though its links
        // may still point at the parent until it is read again.
        final local = registry.proxyOf[item]?.effectiveLocal;
        if (local != null) stack.add(local);
        final runner = registry.runnerOf[item];
        if (runner != null) {
          stack.add(runner._effect);
          continue;
        }
      }
      graph.forEachDependency(item, stack.add);
    }
    return false;
  }

  /// Whether [computation] tried to read something this scope overrides
  /// and creating its node threw in an ancestor.
  bool _failedToRead(Object computation) {
    final keys = _root._failedReads?[computation];
    if (keys == null) return false;
    return keys.any(
      (key) => _overrides.containsKey(key) || _familyOverrides.containsKey(key),
    );
  }

  /// Whether [node] is an ancestor's node for a definition this scope
  /// overrides.
  bool _shadows(Node<Object?> node, _ScopeRegistry registry) {
    for (var c = _parent; c != null; c = c._parent) {
      for (final def in _overrides.keys) {
        if (identical(c._nodes[def], node)) return true;
        if (def is AsyncDerivedDef<Object?> &&
            identical(c._nodes[def.future], node)) {
          return true;
        }
      }
    }
    if (_familyOverrides.isNotEmpty) {
      // A keyed async node's future carries no key: its state does.
      final keyed = registry.runnerOf[node]?.state ?? node;
      final info = keyed.owner;
      if (info is _NodeInfo) {
        final member = info.member;
        if (member != null && _familyOverrides.containsKey(member.family)) {
          return true;
        }
      }
    }
    return false;
  }

  void _registerScope(OrvoContainer scope) {
    final registry = _registry ??= _newRegistry();
    for (final key in [
      ...scope._overrides.keys,
      ...scope._familyOverrides.keys,
    ]) {
      registry.counts[key] = (registry.counts[key] ?? 0) + 1;
    }
    final readers = _failedReaders;
    if (readers != null) {
      readers.removeWhere((r) => r.target == null);
      for (final ref in List.of(readers)) {
        final reader = ref.target;
        if (reader != null && scope._failedToRead(reader)) {
          registry.spread(reader);
        }
      }
    }
    for (var c = scope._parent; c != null; c = c._parent) {
      for (final def in scope._overrides.keys) {
        for (final d in [def, if (def is AsyncDerivedDef) def.future]) {
          final node = c._nodes[d];
          if (node != null) registry.spread(node);
        }
      }
      if (scope._familyOverrides.isEmpty) continue;
      for (final entry in List.of(c._members.entries)) {
        if (!scope._familyOverrides.containsKey(entry.key.family)) continue;
        final value = entry.value;
        for (final d in [value, if (value is AsyncDerivedDef) value.future]) {
          final node = c._nodes[d];
          if (node != null) registry.spread(node);
        }
      }
    }
  }

  void _unregisterScope(OrvoContainer scope) {
    final registry = _registry;
    if (registry == null) return;
    for (final key in [
      ...scope._overrides.keys,
      ...scope._familyOverrides.keys,
    ]) {
      final count = (registry.counts[key] ?? 1) - 1;
      if (count > 0) {
        registry.counts[key] = count;
      } else {
        registry.counts.remove(key);
      }
    }
    if (registry.counts.isEmpty) {
      // No scope overrides anything any more: back to no cost.
      _registry = null;
      graph.onLinked = null;
    }
  }

  _ScopeRegistry _newRegistry() {
    final registry = _ScopeRegistry(graph);
    void addRunners(OrvoContainer c) {
      for (final runner in c._asyncRunners.values) {
        registry.addRunner(runner);
      }
      for (final proxy in c._proxies.values) {
        registry.proxyOf[proxy.node] = proxy;
        final local = proxy.effectiveLocal;
        if (local != null) registry.ownerOf[local] = proxy;
      }
      c._children.forEach(addRunners);
    }

    addRunners(this);
    graph.onLinked = registry.onLinked;
    return registry;
  }

  /// The runner behind [def] in this scope's view: its own, or the
  /// parent's for a shared definition.
  _AsyncRunner<Object?>? _runnerFor(AsyncDerivedDef<Object?> def) {
    final resolved = _canonical(def) as AsyncDerivedDef<Object?>;
    _node(resolved);
    if (_proxies[resolved]?.switched ?? false) _localNodeFor(resolved);
    return _asyncRunners[resolved] ?? _parent?._runnerFor(resolved);
  }

  @override
  T watch<T>(NodeDef<T> def) {
    wakeBeforeWatch(def);
    return _node(def).value as T;
  }

  @override
  T read<T>(NodeDef<T> def) {
    final node = _node(def);
    // Reading (not watching) a future: the caller may await it, and a read
    // leaves no trace to tell when it stops, so a keyed node is kept, and a
    // query's load is not cancelled, until this load ends (INV-34,
    // ADR-0023). A watcher is followed instead.
    if (def is AsyncFutureDef) {
      final runner = _runnerFor((def as AsyncFutureDef<Object?>).source);
      if (runner != null) {
        // Start the new load now, so the old one can no longer complete the
        // future this read returns.
        if (runner.reloadOnRead(future: true) && graph.hasStaleMaintainers) {
          graph.catchUp();
        }
        runner.markFutureRead();
      }
    } else if (def is AsyncDerivedDef) {
      // A stale value starts its load, and the read shows it (ADR-0046).
      final runner = _runnerFor(def as AsyncDerivedDef<Object?>);
      if (runner != null &&
          runner.reloadOnRead(future: false) &&
          graph.hasStaleMaintainers) {
        graph.catchUp();
      }
    }
    return node.peek() as T;
  }

  @override
  void set(StateWrite<Object?> write) {
    // The value matches the node's type: StateDef.to checked it.
    final node = _node(write.def) as SourceNode<Object?>;
    final recorder = _root._stateWriteRecorder;
    if (recorder == null) {
      node.value = write.value;
    } else {
      _recorded(recorder, write.def, node, write.value);
    }
    (node.owner as _NodeInfo?)?.persister?.changed();
  }

  @override
  void update<T>(StateDef<T> def, T Function(T current) update) {
    final node = nodeOf(def) as SourceNode<T>;
    final recorder = _root._stateWriteRecorder;
    if (recorder == null) {
      node.value = update(read(def));
    } else {
      _recorded(recorder, def, node, update(read(def)));
    }
    final persister = (node.owner as _NodeInfo?)?.persister;
    if (persister != null) persister.changed((value) => update(value as T));
  }

  /// Root only: told about every state write made with [set] or [update]
  /// while DevTools records history (ADR-0032).
  StateWriteRecorder? _stateWriteRecorder;

  /// Sets the recorder of state writes in this container and its scopes
  /// (ADR-0032). Internal: the DevTools bridge uses it.
  @internal
  set stateWriteRecorder(StateWriteRecorder? recorder) =>
      _root._stateWriteRecorder = recorder;

  void _recorded(
    StateWriteRecorder recorder,
    StateDef<Object?> def,
    SourceNode<Object?> node,
    Object? value,
  ) {
    final previous = node.peek();
    node.value = value;
    final next = node.peek();
    if (identical(previous, next)) return;
    recorder(
      _ownerOf(def),
      _canonical(def) as StateDef<Object?>,
      previous,
      next,
    );
  }

  /// The container whose node [def] is: this one, or the ancestor a scope
  /// shares it with.
  OrvoContainer _ownerOf(NodeDef<Object?> def) {
    var c = this;
    while (true) {
      final parent = c._parent;
      if (parent == null || c._isLocal(c._canonical(def))) return c;
      c = parent;
    }
  }

  /// Writes [value] to [def] in this container without recording it, for
  /// time travel (ADR-0032). Does nothing after dispose. Internal.
  @internal
  void restoreState(StateDef<Object?> def, Object? value) {
    if (_disposed) return;
    final node = _node(def) as SourceNode<Object?>;
    node.value = value;
    (node.owner as _NodeInfo?)?.persister?.changed();
  }

  /// Runs [def]'s asynchronous work again, even though nothing it watched
  /// changed (for example pull to refresh). Earlier data is kept while it
  /// runs.
  ///
  /// Completes with the value once the load settles: [AsyncData], or
  /// [AsyncError] if it failed. Never throws (ADR-0037), so it can be
  /// passed to `RefreshIndicator.onRefresh` or left unawaited.
  Future<AsyncValue<T>> refresh<T>(AsyncDerivedDef<T> def) {
    if (_disposed) throw StateError('OrvoContainer used after dispose');
    var existed = false;
    for (OrvoContainer? c = this; c != null && !existed; c = c._parent) {
      existed = c._asyncRunners.containsKey(c._canonical(def));
    }
    final runner = _runnerFor(def)! as _AsyncRunner<T>;
    // A node created just now has started its first run already.
    if (existed) runner.refresh();
    AsyncValue<T> settled() => runner.current;
    return read(def.future)
        .then((_) => settled(), onError: (Object _) => settled());
  }

  @override
  Future<T?> run<A, T>(ActionDef<A, T> action, A argument) {
    // Never throws (see Ref.run), also after dispose: a tap that lands while
    // the scope is going away must not crash (INV-20).
    if (_disposed) return Future<T?>.value();
    return _runnerOf(action)
        .start(argument, this)
        .then((outcome) => outcome.value);
  }

  @override
  Future<T> runOrThrow<A, T>(ActionDef<A, T> action, A argument) {
    if (_disposed) {
      return Future<T>.error(
        ActionCancelled(action.toString(), ActionCancelReason.disposed),
      );
    }
    final runner = _runnerOf(action);
    return runner
        .start(argument, this)
        .then((outcome) => outcome.unwrap(runner.name));
  }

  _ActionRunner<A, T> _actionRunnerOf<A, T>(ActionDef<A, T> action) {
    if (_disposed) throw StateError('OrvoContainer used after dispose');
    return _runnerOf(action);
  }

  Future<ActionResult<T>> _attempt<A, T>(ActionDef<A, T> action, A argument) {
    if (_disposed) {
      return Future.value(ActionSkipped<T>(ActionCancelReason.disposed));
    }
    return _runnerOf(action)
        .start(argument, this)
        .then(
          (outcome) => switch (outcome) {
            _Outcome(:final error?, :final stackTrace?) => ActionFailed<T>(
              error,
              stackTrace,
            ),
            _Outcome(:final cancelled?) => ActionSkipped<T>(cancelled),
            _Outcome(:final value) => ActionDone<T>(value as T),
          },
        );
  }

  _ActionRunner<A, T> _runnerOf<A, T>(ActionDef<A, T> action) {
    nodeOf(action);
    // Not overridden in a scope: the parent's runner (ADR-0031).
    return (_actionRunners[action] ?? _parent!._runnerOf(action))
        as _ActionRunner<A, T>;
  }

  /// How many keys of [action] have calls that are not finished.
  @visibleForTesting
  int debugActionKeyCount(ActionDef<Object?, Object?> action) =>
      _runnerOf(action)._lanes.length;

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
    // A paused widget may keep a stale value live: this listener is then no
    // first observation, so wake it here (ADR-0046).
    wakeBeforeWatch(def);
    final node = _node(def);
    var first = true;
    T? previous;
    final name = def.name;
    final effect = graph.effect(
      () {
        final next = node.value as T;
        if (!first || fireImmediately) {
          graph.callUntracked(listener, first ? null : previous, next);
        }
        first = false;
        previous = next;
      },
      // A constant without a name: no string built per listener.
      label: name == null ? 'listen(node)' : 'listen($name)',
    );
    // Listeners are linked in a list (removal is O(1) without hashing: a
    // set's hash lookups were most of a watch in the query benchmark).
    final entry = _Listener(effect);
    final head = _firstListener;
    if (head != null) {
      entry.next = head;
      head.previous = entry;
    }
    _firstListener = entry;
    return () {
      if (entry.removed) return;
      entry.removed = true;
      effect.dispose();
      final previous = entry.previous, next = entry.next;
      if (previous == null) {
        _firstListener = next;
      } else {
        previous.next = next;
      }
      next?.previous = previous;
    };
  }

  /// Runs [callback] when this container is disposed, before its nodes
  /// go: for helpers that keep timers or listeners per container (the
  /// offline queue, ADR-0030).
  @internal
  void addDisposer(void Function() callback) => _disposers.add(callback);

  final List<void Function()> _disposers = [];

  /// Whether [dispose] was called. A disposed container cannot be used:
  /// check it in code that outlives the widgets (a reconnect timer, a
  /// long-lived listener).
  bool get isDisposed => _disposed;

  /// Callbacks registered with `ref.onDispose` in a derived computation or
  /// a state's initial value, by node (ADR-0039). Null until one is.
  Map<Node<Object?>, List<void Function()>>? _nodeDisposers;

  /// Collects `ref.onDispose` callbacks while a state's initial value is
  /// computed; null otherwise.
  List<void Function()>? _initDisposers;

  /// Root only: the graph's [Graph.beforeRecompute] hook, for every
  /// container in this scope tree.
  void _beforeRecompute(DerivedNode<Object?> node) {
    final info = node.owner;
    final owner = info is _ScopedInfo ? info.container : _ownerOfNode(node);
    owner?._runNodeDisposers(node);
  }

  /// The container in this scope tree whose callbacks [node] has.
  OrvoContainer? _ownerOfNode(Node<Object?> node) {
    if (_nodeDisposers?.containsKey(node) ?? false) return this;
    for (final child in _children) {
      final found = child._ownerOfNode(node);
      if (found != null) return found;
    }
    return null;
  }

  /// Runs and forgets [node]'s `ref.onDispose` callbacks: before it
  /// computes again, and when it is released or disposed.
  void _runNodeDisposers(Node<Object?> node) {
    final map = _nodeDisposers;
    if (map == null) return;
    final callbacks = map.remove(node);
    if (callbacks != null) runDisposeCallbacks(callbacks);
  }

  /// Where `ref.onDispose` goes when the ref is this container: the derived
  /// node computing now, the state whose initial value is being computed,
  /// or else this container.
  void _onDispose(void Function() callback) {
    if (_disposed) {
      runDisposeCallbacks([callback]);
      return;
    }
    final init = _initDisposers;
    if (init != null) {
      init.add(callback);
      return;
    }
    final active = graph.activeComputation;
    if (active is DerivedNode<Object?>) {
      ((_nodeDisposers ??= Map.identity())[active] ??= []).add(callback);
      // Before it computes again, the previous computation's callbacks run.
      // The graph is shared with scopes: each node's owner runs its own.
      graph.beforeRecompute ??= _root._beforeRecompute;
      return;
    }
    _disposers.add(callback);
  }

  /// Stops every listener and releases every node. The container cannot be
  /// used afterwards.
  void dispose() {
    if (_disposed) return;
    for (final child in List.of(_children)) {
      child.dispose();
    }
    _disposed = true;
    final parent = _parent;
    if (parent != null) {
      parent._children.remove(this);
      if (_overrides.isNotEmpty || _familyOverrides.isNotEmpty) {
        _root._unregisterScope(this);
      }
      // Shared actions this scope started read through it: cancelled.
      for (final signal in List.of(_callerSignals)) {
        signal.cancel();
      }
      _callerSignals.clear();
    }
    final disposers = List.of(_disposers);
    _disposers.clear();
    runDisposeCallbacks(disposers);
    // No timer outlives the container (widget tests check for pending
    // timers when the tree is disposed).
    _releaseTimer?.cancel();
    _releaseTimer = null;
    _unwatchedTimer?.cancel();
    _unwatchedTimer = null;
    _unwatchedCandidates.clear();
    for (final bucket in _cacheBuckets) {
      bucket.timer.cancel();
    }
    _cacheBuckets.clear();
    _queriesVisible?.cancel();
    _queriesHidden?.cancel();
    // Pending saves start now; their writes finish on their own (ADR-0028).
    _persistHidden?.cancel();
    for (final persister in _persisters) {
      persister.close();
    }
    _persisters.clear();
    for (var l = _firstListener; l != null; l = l.next) {
      l
        ..removed = true
        ..effect.dispose();
    }
    _firstListener = null;
    for (final runner in _asyncRunners.values) {
      runner.dispose();
    }
    _asyncRunners.clear();
    for (final runner in _actionRunners.values) {
      runner.dispose();
    }
    _actionRunners.clear();
    for (final proxy in _proxies.values) {
      proxy.local?.dispose();
    }
    _proxies.clear();
    final nodeDisposers = _nodeDisposers;
    _nodeDisposers = null;
    if (nodeDisposers != null) {
      for (final callbacks in nodeDisposers.values) {
        runDisposeCallbacks(callbacks);
      }
    }
    for (final MapEntry(key: def, value: node) in _nodes.entries) {
      node.dispose();
      // Global definitions outlive containers: drop the reference.
      if (identical(def.cacheOwner, this)) {
        def
          ..cacheOwner = null
          ..cacheNode = null;
      }
    }
    _nodes.clear();
  }
}

/// Runs one [AsyncDerivedDef] in a container: an effect re-runs the work when
/// a dependency changes, and a source holds the resulting [AsyncValue].
/// A fault DevTools injected into the next run of an async node
/// (ADR-0033): it fails, or arrives later. The work itself still runs, so
/// its dependencies stay tracked. Internal.
@internal
final class QueryFault {
  /// The next run fails with a [SimulatedFailure].
  const QueryFault.fail() : delay = null;

  /// The next run's result arrives [delay] later.
  const QueryFault.delay(Duration this.delay);

  /// Null for a failure.
  final Duration? delay;

  /// Applies this fault to a run's [result].
  Future<T> apply<T>(Future<T> result) {
    final delay = this.delay;
    if (delay == null) {
      return result.then<T>(
        (_) => throw const SimulatedFailure(),
        onError: (Object _) => throw const SimulatedFailure(),
      );
    }
    return result.then(
      (value) => Future<T>.delayed(delay, () => value),
      onError: (Object error, StackTrace stack) => Future<T>.delayed(
        delay,
        () => Error.throwWithStackTrace(error, stack),
      ),
    );
  }

  /// For DevTools.
  String describe() =>
      delay == null ? 'fails next' : 'next delayed ${delay!.inMilliseconds} ms';
}

/// The failure DevTools injects into a query (ADR-0033). An [Exception], so
/// retry policies retry it like a network error.
final class SimulatedFailure implements Exception {
  /// Creates the failure.
  const SimulatedFailure();

  @override
  String toString() => 'Simulated failure (orvo DevTools)';
}

/// A helper (an offline queue) that shows itself in DevTools. Internal.
@internal
abstract interface class DebugInspectable {
  /// What DevTools shows, values described with [describe].
  Map<String, Object?> debugJson(ValueDescriber describe);

  /// Runs an action DevTools offers.
  void debugAction(String action);
}

/// Told about a state write while DevTools records history (ADR-0032):
/// the container that owns the state, the state, and its values before and
/// after.
@internal
typedef StateWriteRecorder = void Function(
  OrvoContainer owner,
  StateDef<Object?> def,
  Object? previous,
  Object? next,
);

/// A family key: the family and the key.
typedef _Key = ({Family<Object?, NodeDef<Object?>> family, Object? key});

/// A listener started by [OrvoContainer.listen], linked in the container's
/// list.
final class _Listener {
  _Listener(this.effect);
  final EffectNode effect;
  _Listener? previous;
  _Listener? next;
  bool removed = false;
}

/// What a container keeps per node (`Node.owner`).
class _NodeInfo {
  /// The family key of a keyed node, to release it when it is unwatched.
  _Key? member;

  /// The query this node is the state or future of (ADR-0023).
  _AsyncRunner<Object?>? query;

  /// Saves this persisted state (ADR-0028).
  _Persister? persister;

  /// The cache-time bucket a keyed query waits in after its last watcher
  /// left, and whether its cache time has run out (ADR-0023).
  _CacheBucket? cacheBucket;
  bool cacheExpired = false;
}

/// What a scope keeps per node: the graph's hooks go to the root, which
/// hands the node to [container] (ADR-0031).
final class _ScopedInfo extends _NodeInfo {
  _ScopedInfo(this.container);
  final OrvoContainer container;
}

/// A scope's stand-in for a computed definition it shares with its parent
/// (ADR-0031): a derived node that reads the parent's node, until the
/// definition depends on an override; then it reads [local].
final class _Proxy {
  _Proxy(this.scope, this.def);

  final OrvoContainer scope;
  final NodeDef<Object?> def;
  late final DerivedNode<Object?> node;

  /// [def] depends on an override: the scope computes it ([local]).
  bool switched = false;

  /// The scope's own node, made on first read once [switched].
  Node<Object?>? local;

  Object? compute() {
    if (!switched) {
      // Reading the parent's node can be what reveals that it now reads an
      // override: the scope turns local before this read returns, and the
      // local value is what this computation sees.
      try {
        final value = scope._parent!._node(def).value;
        if (!switched) return value;
      } on Object {
        if (!switched) rethrow;
      }
    }
    return scope._localNodeFor(def).value;
  }

  /// The local node this stand-in reads once [switched], if it exists yet.
  Node<Object?>? get effectiveLocal {
    if (!switched) return null;
    final local = this.local;
    if (local != null) return local;
    final def = this.def;
    return def is AsyncFutureDef<Object?>
        ? scope._asyncRunners[def.source]?.future
        : null;
  }

  /// What the parent's node reads changed: make [def] local if it now
  /// depends on an override of [scope].
  void recheck() {
    if (switched || scope._disposed) return;
    if (scope._dependsOnShadowed(node)) scope._makeLocal(def);
  }
}

/// Creates a [_Proxy]'s node, typed by the definition.
final class _ProxyFactory implements DefVisitor<Node<Object?>> {
  _ProxyFactory(this.proxy);

  final _Proxy proxy;

  Node<Object?> _derived<X>(NodeDef<X> def) => proxy.scope.graph.derived<X>(
    () => proxy.compute() as X,
    // The parent's node already decided what is a change.
    equals: identical,
    label: def.name,
    sensitive: def.sensitive,
  );

  @override
  Node<Object?> visitDerived<X>(DerivedDef<X> def) => _derived(def);

  @override
  Node<Object?> visitAsync<X>(AsyncDerivedDef<X> def) => _derived(def);

  /// A shared future is wrapped: if the scope turns local before it
  /// completes (the parent's run read an override after an await), whoever
  /// awaits it gets the scope's result, not the parent's.
  @override
  Node<Object?> visitAsyncFuture<X>(AsyncFutureDef<X> def) =>
      proxy.scope.graph.derived<Future<X>>(
        () {
          final future = proxy.compute() as Future<X>;
          if (proxy.switched) return future;
          Future<X> local() =>
              proxy.scope._localNodeFor(def).peek() as Future<X>;
          return future.then<X>(
            (value) => proxy.switched ? local() : value,
            onError: (Object error, StackTrace stackTrace) =>
                proxy.switched ? local() : Future<X>.error(error, stackTrace),
          )..ignore();
        },
        equals: identical,
        label: def.name,
        sensitive: def.sensitive,
      );

  @override
  Node<Object?> visitState<X>(StateDef<X> def) => throw StateError('shared');

  @override
  Node<Object?> visitAction<A, X>(ActionDef<A, X> def) =>
      throw StateError('shared');
}

/// The root's record of what its scopes override and what depends on it
/// (ADR-0031). Kept only while some scope overrides something.
final class _ScopeRegistry {
  _ScopeRegistry(this.graph);

  final Graph graph;

  /// Nodes that depend on a node some scope overrides, or are one. Never
  /// cleared: an extra mark only costs an extra check.
  final Expando<bool> tainted = Expando('tainted');

  /// The runner behind an async node's effect, state and future.
  final Expando<_AsyncRunner<Object?>> runnerOf = Expando('runner');
  final Expando<_Proxy> proxyOf = Expando('proxy');

  /// The stand-in a local node replaces: what depends on the stand-in
  /// depends on the local node, before the stand-in's links say so.
  final Expando<_Proxy> ownerOf = Expando('owner');

  /// How many scopes override each definition or family.
  final Map<Object, int> counts = Map.identity();

  void addRunner(_AsyncRunner<Object?> runner) {
    runnerOf[runner._effect] = runner;
    runnerOf[runner.state] = runner;
    runnerOf[runner.future] = runner;
    // Its first run read before it was registered here.
    var tainted = false;
    graph.forEachDependency(runner._effect, (node) {
      if (this.tainted[node] == true) tainted = true;
    });
    if (tainted) spread(runner._effect);
  }

  /// [node] was just created: mark it if a scope overrides its definition.
  void markIfShadowed(
    Node<Object?> node,
    NodeDef<Object?> def,
    ({Family<Object?, NodeDef<Object?>> family, Object? key})? member,
  ) {
    if (counts.containsKey(def) ||
        (def is AsyncFutureDef<Object?> && counts.containsKey(def.source)) ||
        (member != null && counts.containsKey(member.family))) {
      tainted[node] = true;
    }
  }

  /// A computation read [dependency] for the first time.
  void onLinked(Node<Object?> dependency, Object dependent) {
    if (tainted[dependency] == true) spread(dependent);
  }

  /// Marks [start] and everything that depends on it, and lets each
  /// stand-in on the way decide whether it must turn local.
  void spread(Object start) {
    final seen = Set<Object>.identity();
    final stack = <Object>[start];
    while (stack.isNotEmpty) {
      final item = stack.removeLast();
      if (!seen.add(item)) continue;
      if (item is Node<Object?>) {
        tainted[item] = true;
        proxyOf[item]?.recheck();
        final owner = ownerOf[item];
        if (owner != null) stack.add(owner.node);
        graph.forEachSubscriber(item, stack.add);
      } else if (item is EffectNode) {
        tainted[item] = true;
        final runner = runnerOf[item];
        if (runner != null) {
          stack
            ..add(runner.state)
            ..add(runner.future);
        }
      }
    }
  }
}

/// Keyed queries whose cache time started in the same release pass, with
/// one timer for all of them.
final class _CacheBucket {
  _CacheBucket(this.timer, this.startedAt, this.cacheTime);
  final Timer timer;

  /// When its cache time started, for DevTools (ADR-0033).
  final DateTime startedAt;
  final Duration cacheTime;
  final List<(_NodeInfo, _Key)> entries = [];
}

final class _AsyncRunner<T> {
  _AsyncRunner(this.container, this.def, Override? override)
    : _compute = override != null
          ? ((AsyncRef ref) => override.create!(ref) as FutureOr<T>)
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
      _label = def.name ?? 'node',
      options = def.queryOptions?.resolve(container._root._queryDefaults),
      paging = def.paging,
      _subscribe = def.streamSource == null
          ? null
          : override != null
          ? override.create!
          : ((Ref ref) => def.streamSource!(ref as AsyncRef)) {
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
    container.graph
      ..maintain(state, _effect)
      ..maintain(future, _effect);
    if (options != null) {
      container._registerQuery(this);
    } else {
      // To hear when it is watched again (a stale value runs, ADR-0046) and
      // when nothing watches it (a page load is cancelled, a stream
      // unsubscribed).
      container._infoOf(state).query = this;
      container._infoOf(future).query = this;
    }
  }

  /// Subscribes a `stream` definition (ADR-0042): returns its stream, or a
  /// value or future when an override replaced it with `overrideWith`.
  final Object? Function(Ref ref)? _subscribe;

  bool get isStream => _subscribe != null;

  /// Whether [onUnwatched] has anything to do: cancel a query's load, a
  /// page load or a stream subscription. A plain async value has not.
  bool get hasUnwatchedWork =>
      options != null || paging != null || _subscribe != null;

  /// The paging behavior (ADR-0026), or null.
  final Paging? paging;

  /// The definition this runner runs.
  final AsyncDerivedDef<T> def;

  /// A query that is not in a family waits its cache time on this timer
  /// once unwatched (ADR-0041).
  Timer? cacheTimer;

  /// When [cacheTimer] releases it, for DevTools.
  DateTime? cacheEndsAt;

  bool get isDisposed => _disposed;

  /// The cancel signal of the page load in progress, or null.
  CancelSignal? _moreSignal;

  /// Loads the next page, if the value is data with a next page and no page
  /// is loading (INV-39).
  Future<void> loadMore() {
    final paging = this.paging;
    if (paging == null || _disposed || _moreSignal != null) {
      return Future.value();
    }
    if (_stale) {
      // The list is from old inputs or invalidated: load it from its first
      // page instead of extending it (ADR-0046).
      reloadOnRead(future: false);
      final period = _period;
      if (period == null) return Future.value();
      return period.future.then<void>((_) {}, onError: (Object _) {});
    }
    final value = _server;
    if (value is! AsyncData<T> || !paging.hasMore(value.value)) {
      return Future.value();
    }
    final current = value.value;
    final signal = _moreSignal = CancelSignal();
    _show(
      AsyncData<T>(paging.loading(current) as T, updatedAt: value.updatedAt),
    );
    final context = container.graph.currentWriteContext;
    // Current while no new run started: a new run (refresh, a dependency
    // changed) makes this page's result stale.
    final ref = _PageRef(this, _generation, signal);
    bool applies() => ref.isCurrent && identical(_moreSignal, signal);
    return Future<Object?>.sync(() => paging.loadMore(ref, current)).then(
      (longer) {
        if (!applies()) return;
        _moreSignal = null;
        _write(
          context,
          AsyncData<T>(longer as T, updatedAt: container.clock()),
        );
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!applies()) return;
        _moreSignal = null;
        _reportFailure(error, stackTrace, FailureSource.page);
        _write(
          context,
          AsyncData<T>(
            paging.failed(current, error, stackTrace) as T,
            updatedAt: value.updatedAt,
          ),
        );
      },
    );
  }

  /// Tells the observer that a load or page load failed (ADR-0047).
  void _reportFailure(
    Object error,
    StackTrace stackTrace,
    FailureSource source, {
    bool willRetry = false,
  }) {
    container.graph.observer?.onEvent(
      ComputationFailed(
        state.ref,
        error,
        stackTrace,
        source: source,
        willRetry: willRetry,
        // The first page's retries; a next page is never retried.
        retryCount: source == FailureSource.page ? 0 : _retryCount,
      ),
    );
  }

  /// Cancels the page load in progress, if any.
  void _cancelMore() {
    final signal = _moreSignal;
    if (signal == null) return;
    _moreSignal = null;
    signal.cancel();
  }

  /// The query behavior (ADR-0023), or null for a plain async definition.
  final QueryOptions? options;

  /// How long it is kept when nothing watches it: a query's settings
  /// (ADR-0041) or a paged list's (ADR-0050); null for other async values,
  /// which are kept (or, keyed, released at once).
  late final ({Duration cacheTime, bool keepAlive})? release = switch ((
    options,
    def.pagedRequest,
  )) {
    (final QueryOptions o, _) => (
      cacheTime: o.cacheTime,
      keepAlive: o.keepAlive,
    ),
    (null, final PagedRequest p) => (
      cacheTime: p.cacheTime ?? container._root._queryDefaults.cacheTime,
      keepAlive: p.keepAlive,
    ),
    _ => null,
  };

  /// How a failed load is retried: a query's (ADR-0023) or a paged list's
  /// first page (ADR-0050). Null: not retried.
  RetryPolicy? get _retryPolicy {
    final RetryPolicy? own;
    if (options != null) {
      own = options!.retry;
    } else if (def.pagedRequest != null) {
      own = def.pagedRequest!.retry;
    } else {
      return null;
    }
    return own ?? container._retry ?? const RetryPolicy.exponential();
  }

  int _retryCount = 0;
  Object? _lastError;
  StackTrace? _lastStackTrace;
  bool _isRetry = false;

  /// In the container's unwatched queue.
  bool unwatchedQueued = false;

  /// A load was cancelled because nothing watched it any more: the next
  /// watcher starts it again.
  bool _interrupted = false;

  /// What the current run watched after an await. A new run drops these
  /// dependencies and usually watches them again only after its own
  /// awaits, so [_retainer] keeps them watched until a run settles:
  /// otherwise a query or a keyed node read that way would look unwatched
  /// in between and be cancelled or released (found by the dogfood app:
  /// refreshing the feed restarted every item).
  Set<Node<Object?>> _lateDeps = Set.identity();
  WatcherNode? _retainer;

  void _retainLateDeps() {
    if (_lateDeps.isEmpty) return;
    final retainer = _retainer ??= container.graph.watcher(
      _noop,
      label: '$_label (previous run)',
    );
    for (final node in _lateDeps) {
      retainer.extend(node);
    }
    _lateDeps = Set.identity();
  }

  /// A load invalidated while nothing watched it ended in an error: the
  /// invalidate still waits, so the next read or watch loads (ADR-0046).
  void _keepPendingInvalidate() {
    if (!_staleLoad) return;
    _staleLoad = false;
    _setStale(true);
  }

  void _releaseRetained() {
    final retainer = _retainer;
    if (retainer == null) return;
    _retainer = null;
    retainer.dispose();
  }

  static void _noop() {}
  bool _invalidated = false;
  Timer? _retryTimer;
  Timer? _pollTimer;

  /// Whether anything watches this value or its future.
  bool get watched => state.observerCount > 0 || future.observerCount > 0;

  /// Whether something that is not paused watches it (ADR-0045). A widget
  /// in a hidden subtree keeps the query [watched] (it is not released),
  /// but a trigger does not load it for that widget alone.
  bool get activelyWatched {
    final graph = container.graph;
    return graph.isActivelyObserved(state) || graph.isActivelyObserved(future);
  }

  /// Whether a trigger should reload it: not loading, and invalidated,
  /// failed, or older than its stale time.
  bool get shouldRefetch {
    final value = _server;
    if (value is AsyncLoading<T>) return false;
    if (_invalidated || _interrupted) return true;
    if (value case AsyncData<T>(:final updatedAt)) {
      return container.clock().difference(updatedAt) >= options!.staleTime;
    }
    return true;
  }

  /// Watched again after nothing watched it.
  void onWatched() {
    if (_disposed) return;
    if (_depsStale || _stale || _staleLoad) {
      // Changed or invalidated while nothing watched it (ADR-0046).
      _outsideDerived(_wakeStale);
      return;
    }
    if (isStream) {
      // Unsubscribed when the last watcher left: subscribe again.
      if (_interrupted) {
        _outsideDerived(() {
          if (_interrupted) refresh();
        });
      }
      return;
    }
    if (options == null) return;
    if (shouldRefetch) {
      _outsideDerived(() {
        if (shouldRefetch) refresh();
      });
    } else {
      schedulePoll();
    }
  }

  /// Starts the load a stale value waits for, if it still waits: a wake
  /// deferred past a derived computation may find it already started.
  void _wakeStale() {
    if (_depsStale) {
      _rerun();
    } else if (_staleLoad && _server is AsyncLoading<T>) {
      _staleLoad = false;
      refresh();
    } else if (_stale) {
      refresh();
    }
  }

  /// Runs [wake] now, or after the derived computation in progress: a
  /// derived node that starts watching this value may not write, and the
  /// watch event would be gone by the time it finishes.
  void _outsideDerived(void Function() wake) {
    if (container.graph.computingDerivedLabel == null) {
      wake();
      return;
    }
    // The deferred wake checks again: another may have started the load.
    scheduleMicrotask(() {
      if (!_disposed) wake();
    });
  }

  /// A trigger (visible, online): reload if watched and stale.
  void refetchIfStale() {
    if (activelyWatched && shouldRefetch) refresh();
  }

  /// A paused watcher of this is shown again (ADR-0045): load what the
  /// triggers skipped while only paused watchers watched it.
  void onResumed() {
    if (_disposed || !activelyWatched) return;
    if (_depsStale || _stale || _staleLoad) {
      _outsideDerived(_wakeStale);
    } else if (_invalidated && _server is! AsyncLoading<T>) {
      _outsideDerived(() {
        if (_invalidated && _server is! AsyncLoading<T>) refresh();
      });
    } else if (_pollTimer == null && _server is! AsyncLoading<T>) {
      schedulePoll();
    }
  }

  void invalidate({bool restart = true}) {
    _invalidated = true;
    if (!activelyWatched) {
      if (_server is! AsyncLoading<T>) {
        _setStale(true);
      } else if (restart && _period != null) {
        // The load in flight may have read the data before the write: its
        // result is stale too, and a read restarts it (ADR-0046).
        _staleLoad = true;
      }
      return;
    }
    // The load in flight counts as the reload (ADR-0044): its data clears
    // the mark when it lands.
    if (!restart && _server is AsyncLoading<T> && _period != null) return;
    refresh();
  }

  /// This node for DevTools' query inspector (ADR-0033).
  Map<String, Object?> debugJson(
    ValueDescriber describe,
    DateTime now, {
    required Object? key,
    required bool sensitive,
    required bool scoped,
    required QueryFault? fault,
  }) {
    String show(Object? v) => sensitive ? redactedValue : describe(v);
    final value = _server;
    final options = this.options;
    final updatedAt = value is AsyncData<T>
        ? value.updatedAt
        : value is AsyncLoading<T>
        ? value.previous?.updatedAt
        : value is AsyncError<T>
        ? value.previous?.updatedAt
        : null;
    final bucket = (state.owner as _NodeInfo?)?.cacheBucket;
    return {
      'id': state.id,
      'label': _label,
      'kind': options != null
          ? 'query'
          : paging != null
          ? 'paged'
          : 'async',
      if (key != null) 'key': sensitive ? redactedValue : '$key',
      if (scoped) 'scoped': true,
      'status': switch (value) {
        AsyncLoading<T>(:final previous) =>
          previous == null ? 'loading' : 'refreshing',
        AsyncError<T>() => 'error',
        AsyncData<T>() => 'data',
        AsyncIdle<T>() => 'idle',
      },
      'watched': watched,
      if (updatedAt != null) 'updatedAt': updatedAt.toIso8601String(),
      if (options != null && updatedAt != null)
        'staleInMs':
            (options.staleTime - now.difference(updatedAt)).inMilliseconds,
      if (_invalidated) 'invalidated': true,
      if (bucket != null)
        'cacheEndsInMs':
            (bucket.cacheTime - now.difference(bucket.startedAt)).inMilliseconds
      else if (cacheTimer != null && cacheEndsAt != null)
        'cacheEndsInMs': cacheEndsAt!.difference(now).inMilliseconds,
      if (_retryCount > 0) 'retryCount': _retryCount,
      if (value case AsyncError<T>(:final error))
        'error': sensitive ? redactedValue : '${error.runtimeType}: $error',
      if (value case AsyncData<T>(value: final data)) 'value': show(data),
      if (value case AsyncLoading<T>(previous: AsyncData<T>(value: final d)))
        'value': show(d),
      if (_layers.isNotEmpty) 'optimisticLayers': _layers.length,
      if (fault != null) 'fault': fault.describe(),
    };
  }

  void schedulePoll() {
    stopPolling();
    if (_disposed || !activelyWatched) return;
    if (!container.lifecycle.state.peek().visible) return;
    final interval = _pollInterval();
    if (interval == null) return;
    _pollTimer = Timer(interval, () {
      _pollTimer = null;
      // Only paused watchers now: the poll starts again when one is shown.
      if (activelyWatched && container.lifecycle.state.peek().visible) {
        refresh();
      }
    });
  }

  /// The wait before the next poll, or null for none: what
  /// `refetchIntervalFor` says about the confirmed data, or
  /// `refetchInterval` without that function or without data (ADR-0051).
  Duration? _pollInterval() {
    final options = this.options;
    if (options == null) return null;
    final intervalFor = options.refetchIntervalFor;
    final data = _serverData;
    if (intervalFor == null || data == null) return options.refetchInterval;
    try {
      // Settled layers are confirmed (setData, or a request that
      // succeeded). A change still waiting for its request is not: it may
      // be undone, so it must not stop the polling.
      Object? value = data.value;
      for (final layer in _layers) {
        if (layer.settledAt != null) value = layer.update(value);
      }
      return intervalFor(value);
    } on Object catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
      return null;
    }
  }

  /// The confirmed data changed without a load: ask `refetchIntervalFor`
  /// again. A load in flight does that when it lands.
  void _repollAfterChange() {
    if (options?.refetchIntervalFor == null) return;
    if (_server is! AsyncLoading<T>) schedulePoll();
  }

  /// Nothing watches it any more. A load in progress, or a retry waiting,
  /// is cancelled unless someone awaits its future, and the previous value
  /// comes back; the next watcher starts the load again (INV-37). Found by
  /// the property test: a retry used to call the backend after the last
  /// watcher had left.
  void onUnwatched() {
    if (_disposed) return;
    if (_moreSignal != null) {
      _cancelMore();
      final value = _server;
      if (value is AsyncData<T>) {
        _show(
          AsyncData<T>(
            paging!.idle(value.value) as T,
            updatedAt: value.updatedAt,
          ),
        );
      }
    }
    if (isStream) {
      // Unsubscribe and keep the last value (ADR-0042), unless someone
      // awaits the first event.
      if (_interrupted) return;
      if (awaited) {
        // Check again once the awaited event has come.
        final previous = onPeriodEnd;
        onPeriodEnd = () {
          previous?.call();
          container._scheduleUnwatched(this);
        };
        return;
      }
      _generation++;
      _signal?.cancel();
      _signal = null;
      _interrupted = true;
      _releaseRetained();
      final value = _server;
      if (value is AsyncLoading<T> && value.previous != null) {
        _show(value.previous!);
      }
      return;
    }
    if (options == null) {
      if (_retryTimer != null && !awaited) _parkRetry();
      return;
    }
    stopPolling();
    final value = _server;
    if (value is! AsyncLoading<T> || awaited) return;
    _generation++; // the cancelled run's result is ignored
    _signal?.cancel();
    _signal = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _interrupted = true;
    _releaseRetained();
    _show(value.previous ?? AsyncIdle<T>());
  }

  /// A paged list waiting to retry its first page lost its last watcher:
  /// the retry waits for the next read or watch, which loads it again
  /// (INV-37, ADR-0050). Until then it shows the last error.
  void _parkRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
    final error = _lastError!;
    final stackTrace = _lastStackTrace ?? StackTrace.empty;
    final (previous, refetch) = switch (_server) {
      AsyncLoading<T>(:final previous, :final refetch) => (previous, refetch),
      _ => (null, false),
    };
    _generation++;
    _signal?.cancel();
    _signal = null;
    _isRetry = false;
    _setStale(true);
    _show(
      AsyncError<T>(error, stackTrace, previous: previous, refetch: refetch),
    );
    _settle()?.completeError(error, stackTrace);
    _releaseRetained();
  }

  void stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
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

  /// Whether [future] was read during the current loading period: someone
  /// may await it, so a keyed node is not released before it completes.
  bool _futureRead = false;

  /// Called once when the current loading period ends.
  void Function()? onPeriodEnd;

  void markFutureRead() {
    if (_period != null) _futureRead = true;
  }

  /// Whether a loading period is running and its future may be awaited.
  bool get awaited => _period != null && _futureRead;

  late final EffectNode _effect;
  int _generation = 0;
  CancelSignal? _signal;
  bool _disposed = false;

  /// True while the synchronous part of the work runs inside the effect
  /// (before its first await). The effect field is not assigned yet during
  /// the very first run, so this flag, not the effect, tells where we are.
  bool _inRun = false;

  /// `ref.onDispose` callbacks of the current run (ADR-0039).
  List<void Function()>? _runDisposers;

  void _endRun() {
    final callbacks = _runDisposers;
    if (callbacks == null) return;
    _runDisposers = null;
    runDisposeCallbacks(callbacks);
  }

  void addRunDisposer(int generation, void Function() callback) {
    if (_disposed || generation != _generation) {
      runDisposeCallbacks([callback]);
    } else {
      (_runDisposers ??= []).add(callback);
    }
  }

  void _run() {
    _refreshToken.value; // Tracked: refresh() re-runs the work.
    final requested = _runRequested;
    _runRequested = false;
    if (!requested && _generation > 0 && _deferChange()) {
      // A dependency changed and nothing that is shown watches it: mark it
      // stale and drop its dependencies; the next read or watch runs it
      // (ADR-0046, INV-67). Like a derived, it does no work for nobody.
      _depsStale = true;
      _setStale(true);
      // The previous run is over: its page loads, stream events and
      // onDispose resources belong to the old inputs.
      _generation++;
      _signal?.cancel();
      _signal = null;
      _cancelMore();
      _endRun();
      _lateDeps = Set.identity();
      _releaseRetained();
      // A widget's build cannot start the load, so it would show this value
      // until the next frame: drop the old inputs' data now (INV-70). Idle,
      // not loading: no work is in progress until a read or watch.
      if (!def.keepPrevious) _show(AsyncIdle<T>());
      return;
    }
    // What it watched changed while nothing watched it (ADR-0046): a
    // refresh now is not a reload of the same inputs (ADR-0049).
    final inputsChanged = _depsStale;
    _depsStale = false;
    _staleLoad = false;
    _setStale(false);
    _endRun();
    final generation = ++_generation;
    _signal?.cancel();
    final signal = _signal = CancelSignal();
    _cancelMore();
    final refetchRun = _refetchRequested && !inputsChanged;
    _refetchRequested = false;
    // With keepPrevious: false, a change of what it watched drops the old
    // data (ADR-0049); a reload of the same inputs keeps it.
    final previous = !refetchRun && !def.keepPrevious
        ? null
        : switch (_server) {
            AsyncData<T>(:final value, :final updatedAt) when paging != null =>
              AsyncData<T>(paging!.idle(value) as T, updatedAt: updatedAt),
            AsyncData<T>() && final data => data,
            AsyncLoading<T>(:final previous) => previous,
            AsyncError<T>(:final previous) => previous,
            AsyncIdle<T>() => null,
          };
    final isRetry = _isRetry;
    _isRetry = false;
    // A refresh, not a change of what it watched (ADR-0041).
    final refetch = refetchRun && previous != null;
    _interrupted = false;
    if (!isRetry) {
      _retryCount = 0;
      _lastError = null;
    }
    _retryTimer?.cancel();
    _retryTimer = null;
    stopPolling();
    _retainLateDeps();
    _show(
      AsyncLoading<T>(
        previous: previous,
        lastError: isRetry ? _lastError : null,
        retryCount: isRetry ? _retryCount : 0,
        refetch: refetch,
      ),
    );
    if (_period == null) {
      final period = _period = _newPeriod();
      future.value = period.future;
    }
    // Writes after the await are linked to the change that started this run
    // (ADR-0015). Null without an observer.
    final context = container.graph.currentWriteContext;
    final ref = _AsyncRefImpl(this, generation, signal);
    if (isStream) {
      _listen(ref, signal, context);
      return;
    }
    final Future<T> result;
    _inRun = true;
    try {
      final fault = container._root._faults?.remove(state.id);
      result = fault == null
          ? Future<T>.sync(() => _compute(ref))
          : fault.apply(Future<T>.sync(() => _compute(ref)));
    } finally {
      _inRun = false;
    }
    result.then(
      (value) {
        if (!ref.isCurrent) return;
        if (_staleLoad) {
          // Invalidated while this load ran and nothing watched it: the
          // data may be from before the write. The next read loads again.
          _staleLoad = false;
          _setStale(true);
        } else {
          _invalidated = false;
        }
        // Confirmed changes are in this data now (ADR-0027).
        _layers.removeWhere(
          (layer) => layer.settledAt != null && layer.settledAt! < generation,
        );
        _write(context, AsyncData<T>(value, updatedAt: container.clock()));
        _settle()?.complete(value);
        _releaseRetained();
        if (options != null) schedulePoll();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!ref.isCurrent) return;
        final delay = _retryPolicy?.delayFor(_retryCount, error);
        _reportFailure(
          error,
          stackTrace,
          FailureSource.load,
          willRetry: delay != null,
        );
        if (delay != null) {
          // Retry (ADR-0023): stay loading, keep the period's future open.
          final next = _retryCount + 1;
          _lastError = error;
          _lastStackTrace = stackTrace;
          _write(
            context,
            AsyncLoading<T>(
              previous: previous,
              lastError: error,
              retryCount: next,
              refetch: refetch,
            ),
          );
          _releaseRetained();
          _retryTimer = Timer(delay, () {
            _retryTimer = null;
            if (_disposed) return;
            if (options == null && !watched && !awaited) {
              _parkRetry();
              return;
            }
            _retryCount = next;
            _isRetry = true;
            refresh();
          });
          return;
        }
        _keepPendingInvalidate();
        _write(
          context,
          AsyncError<T>(
            error,
            stackTrace,
            previous: previous,
            refetch: refetch,
          ),
        );
        _settle()?.completeError(error, stackTrace);
        _releaseRetained();
        if (options != null) schedulePoll();
      },
    );
  }

  /// Subscribes the stream of a `stream` definition for this run
  /// (ADR-0042); [signal] cancels the subscription.
  void _listen(_AsyncRefImpl ref, CancelSignal signal, WriteContext? context) {
    Object? produced;
    _inRun = true;
    try {
      produced = _subscribe!(ref);
    } on Object catch (error, stackTrace) {
      produced = Stream<T>.error(error, stackTrace);
    } finally {
      _inRun = false;
    }
    final Stream<T> source = produced is Stream<T>
        ? produced
        : Stream<T>.fromFuture(Future<T>.sync(() => produced as FutureOr<T>));
    var gotEvent = false;
    final subscription = source.listen(
      (value) {
        if (!ref.isCurrent) return;
        gotEvent = true;
        if (_staleLoad) {
          // Invalidated while nothing watched it: this event may predate
          // the write, so the next read or watch loads again (ADR-0046).
          _staleLoad = false;
          _setStale(true);
        } else {
          _invalidated = false;
        }
        final data = AsyncData<T>(value, updatedAt: container.clock());
        _write(context, data);
        _settle()?.complete(value);
        _releaseRetained();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!ref.isCurrent) return;
        gotEvent = true;
        _reportFailure(error, stackTrace, FailureSource.load);
        _keepPendingInvalidate();
        _write(
          context,
          AsyncError<T>(error, stackTrace, previous: _serverData),
        );
        _settle()?.completeError(error, stackTrace);
        _releaseRetained();
      },
      onDone: () {
        if (!ref.isCurrent || gotEvent) return;
        final error = StateError('stream "$_label" ended without an event');
        final stackTrace = StackTrace.current;
        _reportFailure(error, stackTrace, FailureSource.load);
        _keepPendingInvalidate();
        _write(
          context,
          AsyncError<T>(error, stackTrace, previous: _serverData),
        );
        _settle()?.completeError(error);
        _releaseRetained();
      },
    );
    signal.onCancel(subscription.cancel);
  }

  /// A new loading period. Its failure is not reported to the zone when
  /// nobody awaits it: the error is already in [state] (INV-31).
  static Completer<T> _newPeriod<T>() => Completer<T>()..future.ignore();

  /// Ends the loading period, returning its completer.
  Completer<T>? _settle() {
    final period = _period;
    _period = null;
    _futureRead = false;
    final end = onPeriodEnd;
    onPeriodEnd = null;
    end?.call();
    return period;
  }

  void _write(WriteContext? context, AsyncValue<T> value) {
    if (context == null) {
      _show(value);
    } else {
      container.graph.runWithWriteContext(context, () => _show(value));
    }
  }

  /// The value from the work itself, without optimistic layers. The node
  /// shows it with the layers applied (ADR-0027).
  AsyncValue<T> _server = AsyncLoading<T>();

  /// Optimistic changes waiting for their request, oldest first.
  final List<_Layer> _layers = [];

  /// The value shown, also after this runner was disposed (released or
  /// container disposed), when its node can no longer be read.
  AsyncValue<T> get current => _disposed ? _layered(_server) : state.peek();

  void _show(AsyncValue<T> value) {
    _server = value;
    state.value = _layered(value);
  }

  AsyncValue<T> _layered(AsyncValue<T> value) {
    if (_layers.isEmpty) return value;
    AsyncData<T> apply(AsyncData<T> data) {
      Object? result = data.value;
      for (final layer in _layers) {
        result = layer.update(result);
      }
      return AsyncData<T>(result as T, updatedAt: data.updatedAt);
    }

    return switch (value) {
      AsyncData<T>() => apply(value),
      AsyncLoading<T>(
        :final previous?,
        :final lastError,
        :final retryCount,
        :final refetch,
      ) =>
        AsyncLoading<T>(
          previous: apply(previous),
          lastError: lastError,
          retryCount: retryCount,
          refetch: refetch,
        ),
      AsyncError<T>(
        :final error,
        :final stackTrace,
        :final previous?,
        :final refetch,
      ) =>
        AsyncError<T>(
          error,
          stackTrace,
          previous: apply(previous),
          refetch: refetch,
        ),
      _ => value,
    };
  }

  /// Adds an optimistic change on top of the server value (ADR-0027).
  _Layer addLayer(Object? Function(Object? current) update) {
    final layer = _Layer(update);
    _layers.add(layer);
    if (!_disposed) state.value = _layered(_server);
    return layer;
  }

  /// Adds the changes of [standing] that are for this node's [def]
  /// (ADR-0054), in their place among its layers. [onTop]: they are given in
  /// the order they are applied.
  void addStanding(
    StandingChanges standing,
    AsyncDerivedDef<Object?> def, {
    bool onTop = false,
  }) {
    final added = [
      for (final change in standing.changes)
        if (change._isFor(def)) _Layer(standing.guarded(change), standing),
    ];
    if (added.isEmpty) return;
    final at = onTop
        ? _layers.length
        : standing.placeIn([for (final layer in _layers) layer.standing]);
    _layers.insertAll(at, added);
    // A node being created has no data to change yet, and may not be
    // written while something computes.
    if (_serverData != null) state.value = _layered(_server);
  }

  /// Takes the changes of [standing] off, as if they never were.
  void removeStanding(StandingChanges standing) {
    if (_layers.isEmpty) return;
    final before = _layers.length;
    _layers.removeWhere((layer) => identical(layer.standing, standing));
    if (_layers.length != before) state.value = _layered(_server);
  }

  /// The request of [layer] failed: only its change is undone.
  void removeLayer(_Layer layer) {
    if (!_layers.remove(layer) || _disposed) return;
    state.value = _layered(_server);
  }

  /// The request of [layer] succeeded: the target reloads, and the layer
  /// goes when data from a load started after now arrives; at once if
  /// nothing watches the target (no reload).
  ///
  /// With [reload] false (ADR-0048) the change becomes part of the data
  /// instead, without a reload. While a load or page load is in flight,
  /// or when older changes are still waiting, it stays a layer until data
  /// from a load started after now arrives.
  void settleLayer(_Layer layer, {bool reload = true}) {
    if (_disposed || !_layers.contains(layer)) return;
    if (!reload) {
      if (identical(_layers.first, layer) && _canWriteData) {
        _layers.remove(layer);
        _writeData(layer.update);
      } else {
        layer.settledAt = _generation;
      }
      _repollAfterChange();
      return;
    }
    layer.settledAt = _generation;
    invalidate();
    if (!watched) removeLayer(layer);
  }

  /// The data in [_server]: its data, or the data a loading or error state
  /// kept. A direct write (ADR-0048) is in it too.
  AsyncData<T>? get _serverData => switch (_server) {
    AsyncData<T>() && final data => data,
    AsyncLoading<T>(:final previous) => previous,
    AsyncError<T>(:final previous) => previous,
    AsyncIdle<T>() => null,
  };

  /// Whether [_writeData] can change the data in place: there is data, and
  /// no load or page load that would replace it is in flight.
  bool get _canWriteData =>
      _moreSignal == null &&
      switch (_server) {
        AsyncData<T>() => true,
        AsyncError<T>(previous: _?) => true,
        _ => false,
      };

  /// Changes the data in place, now (ADR-0048). The caller checked
  /// [_canWriteData].
  void _writeData(Object? Function(Object? current) update) {
    final now = container.clock();
    switch (_server) {
      case AsyncData<T>(:final value):
        _show(AsyncData<T>(update(value) as T, updatedAt: now));
      case AsyncError<T>(
        :final error,
        :final stackTrace,
        :final previous?,
        :final refetch,
      ):
        _show(
          AsyncError<T>(
            error,
            stackTrace,
            previous: AsyncData<T>(update(previous.value) as T, updatedAt: now),
            refetch: refetch,
          ),
        );
      default:
        break;
    }
  }

  /// `ref.setData` (ADR-0048, INV-69): changes the data without loading.
  /// While a load or page load is in flight the change is a settled layer,
  /// so the result of that load shows it too. False when there is no data.
  bool setData(Object? Function(Object? current) update) {
    if (_disposed) return false;
    // Rejected before anything changes, like any write (OV003).
    final active = container.graph.activeComputation;
    if (active is DerivedNode<Object?>) {
      throw WriteDuringComputeError(_label, active.label);
    }
    if (_layers.isEmpty && _canWriteData) {
      _writeData(update);
      _repollAfterChange();
      return true;
    }
    final now = container.clock();
    switch (_server) {
      // Under older layers: the data counts as just loaded (staleTime).
      case AsyncData<T>(:final value):
        _server = AsyncData<T>(value, updatedAt: now);
      case AsyncError<T>(
        :final error,
        :final stackTrace,
        :final previous?,
        :final refetch,
      ):
        _server = AsyncError<T>(
          error,
          stackTrace,
          previous: AsyncData<T>(previous.value, updatedAt: now),
          refetch: refetch,
        );
      case AsyncLoading<T>(previous: _?):
        // The load in flight brings its own time.
        break;
      default:
        return false;
    }
    addLayer(update).settledAt = _generation;
    _repollAfterChange();
    return true;
  }

  /// Set by [refresh]: the next run reloads the same inputs.
  bool _refetchRequested = false;

  void refresh() {
    if (_disposed) return;
    _refetchRequested = true;
    _rerun();
  }

  /// A dependency changed while nothing that is shown watched it, so the
  /// work did not run (ADR-0046).
  bool _depsStale = false;

  /// Waiting for a read or watch to run: [_depsStale], or invalidated while
  /// nothing that is shown watched it. Counted in the root's `_staleAsync`.
  /// Cleared when a run starts, so a failed reload stays visible.
  bool _stale = false;

  /// Invalidated while a load nothing watched was in flight: a read
  /// restarts it, and its result is stale (ADR-0046).
  bool _staleLoad = false;

  void _setStale(bool stale) {
    if (_stale == stale) return;
    _stale = stale;
    container._root._staleAsync += stale ? 1 : -1;
  }

  /// Set by [refresh] and [_rerun]: the next run is wanted even if nothing
  /// watches it.
  bool _runRequested = false;

  /// Whether a run that a dependency change scheduled waits for the next
  /// read or watch instead (ADR-0046): nothing shown watches the value,
  /// nobody awaits its future, and no load is in flight (that one restarts
  /// as before).
  bool _deferChange() =>
      !activelyWatched && !awaited && _server is! AsyncLoading<T>;

  /// Runs the work again, as a change of its inputs (not a refetch).
  void _rerun() {
    if (_disposed) return;
    _runRequested = true;
    // The new loading period starts now, not when the work runs (the
    // scheduler may run it later): a `.future` read right after (for
    // example by [reloadOnRead]) gets the new result, not the previous
    // one.
    if (_period == null) {
      final period = _period = _newPeriod();
      future.value = period.future;
    }
    _refreshToken.value = _refreshToken.peek() + 1;
  }

  /// A read of the value ([future] false) or its future: a value marked
  /// stale while nothing watched it (a dependency changed, or
  /// `invalidate`) starts its load now, so the read sees the new run, not
  /// the old result (ADR-0046, INV-67). Reading the future of a query that
  /// failed starts a new load too: whoever awaits it gets an answer, not a
  /// known failure. Fresh and merely stale data is returned as it is
  /// (INV-36). Not inside a derived computation, which may not write.
  /// Returns whether a load started.
  bool reloadOnRead({required bool future}) {
    if (_disposed) return false;
    if (container.graph.computingDerivedLabel != null) return false;
    final value = _server;
    if (value is AsyncLoading<T>) {
      if (!_staleLoad) return false;
      _staleLoad = false;
      refresh();
      return true;
    }
    if (_depsStale) {
      _rerun();
    } else if (_stale ||
        (future &&
            options != null &&
            (value is AsyncError<T> || _invalidated))) {
      refresh();
    } else {
      return false;
    }
    return true;
  }

  void dispose() {
    if (_disposed) return;
    _setStale(false);
    _disposed = true;
    _generation++;
    _signal?.cancel();
    _cancelMore();
    _layers.clear();
    _retryTimer?.cancel();
    stopPolling();
    _releaseRetained();
    if (options != null) container._unregisterQuery(this);
    _endRun();
    cacheTimer?.cancel();
    cacheTimer = null;
    _settle()?.completeError(DisposedNodeError(_label));
    _effect.dispose();
    _refreshToken.dispose();
  }
}

final class _AsyncRefImpl implements AsyncRef, DisposeHost {
  _AsyncRefImpl(this._runner, this._generation, this.cancelSignal);

  @override
  void addDisposeCallback(void Function() callback) =>
      _runner.addRunDisposer(_generation, callback);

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
    container.wakeBeforeWatch(def);
    // Before the first await: the effect is running and tracks this read.
    if (_runner._inRun) return container.nodeOf(def).value;
    final root = container._root;
    final previous = root._lateReader;
    root._lateReader = _runner._effect;
    final Node<T> node;
    try {
      node = container.nodeOf(def);
    } finally {
      root._lateReader = previous;
    }
    // After an await: still a dependency of this run, if it is current.
    if (isCurrent) {
      _runner._effect.extend(node);
      _runner._lateDeps.add(node);
    }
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

/// An optimistic change (ADR-0027). [settledAt] is the run generation when
/// its request succeeded.
final class _Layer {
  _Layer(this.update, [this.standing]);

  final Object? Function(Object? current) update;

  /// The changes this layer belongs to, if they are standing (ADR-0054).
  final StandingChanges? standing;
  int? settledAt;
}

/// The ref of a later page's load (ADR-0026): [watch] reads without
/// depending. What the list restarts on is what its first page watched;
/// a later page depending on item data would send the list back to its
/// first page whenever one item reloads.
final class _PageRef implements AsyncRef, DisposeHost {
  _PageRef(this._runner, this._generation, this.cancelSignal);

  @override
  void addDisposeCallback(void Function() callback) =>
      _runner.addRunDisposer(_generation, callback);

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
    final outerDisposers = container._initDisposers;
    final disposers = container._initDisposers = [];
    X initial;
    try {
      initial = _graph.untracked(
        () => override != null
            ? override.create!(container) as X
            : def.initial(container),
      );
    } finally {
      container._initDisposers = outerDisposers;
    }
    final persist = def.persist;
    if (override == null && persist != null) {
      // After the initial value: a persisted state created while computing
      // it has picked up its own restore already.
      final restore = container._restore(persist);
      final computed = initial;
      if (restore.restored) initial = restore.value as X;
      container._restoring = (
        persist,
        restore.store,
        restore.pending,
        computed,
      );
    }
    final node = _graph.source<X>(
      initial,
      equals: def.equals,
      label: def.name,
      sensitive: def.sensitive,
    );
    if (disposers.isNotEmpty) {
      (container._nodeDisposers ??= Map.identity())[node] = disposers;
    }
    return node;
  }

  @override
  Node<Object?> visitDerived<X>(DerivedDef<X> def) {
    final override = replacement;
    // A scope's value override can be replaced when it rebuilds
    // (ADR-0031): read the current one.
    final compute = override != null
        ? (Ref ref) => (container._overrides[def] ?? override).create!(ref) as X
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
    for (final standing in container._standing) {
      runner.addStanding(standing, def, onTop: true);
    }
    container._root._registry?.addRunner(runner);
    return runner.state;
  }

  @override
  Node<Object?> visitAsyncFuture<X>(AsyncFutureDef<X> def) {
    // Only the runner is needed here, not a fresh value: no catching up,
    // which could run a scheduled async node that reads this very future
    // while it is being created (a false cycle, OV001).
    container.graph.withoutCatchUp(() => container.nodeOf(def.source));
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

/// The calls of an action that its concurrency policy applies to together:
/// all of them, or those with one key (ADR-0053).
final class _Lane<T> {
  /// Bodies that have not finished, also those that were cancelled.
  int running = 0;

  /// Calls that have not started: waiting for their turn (`queue`), or for
  /// the call they replace to be cancelled (`restart`).
  int waiting = 0;
  CancelSignal? latest;
  Future<void> queueTail = Future<void>.value();
  Timer? debounceTimer;
  Completer<_Outcome<T>>? debounced;

  bool get idle => running == 0 && waiting == 0 && debounced == null;
}

/// Runs one [ActionDef] in a container, applying its concurrency policy.
final class _ActionRunner<A, T> extends _ActionRunnerBase {
  _ActionRunner(this.container, ActionDef<A, T> def, Override? replacement)
    : _name = def.name ?? 'action',
      _concurrency = def.concurrency,
      _keyOf = def.concurrencyKey,
      _body = replacement != null
          ? replacement.create!(container)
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
  final Object? Function(A argument)? _keyOf;
  final FutureOr<T> Function(ActionRef ref, A argument) _body;
  final SourceNode<AsyncValue<T>> state;

  int _generation = 0;
  bool _disposed = false;
  final Map<CancelSignal, ActionCancelReason> _active = Map.identity();

  /// Without a key every call is in the lane of null, which stays. The lane
  /// of a key is removed when it has nothing left to do (INV-73).
  final Map<Object?, _Lane<T>> _lanes = {};

  void _releaseIfIdle(Object? key, _Lane<T> lane) {
    if (_keyOf != null && lane.idle && identical(_lanes[key], lane)) {
      _lanes.remove(key);
    }
  }

  /// Name used in errors.
  String get name => _name;

  /// Starts a run for [caller]: the container whose ref the body gets (a
  /// scope running a shared action, ADR-0031).
  Future<_Outcome<T>> start(A argument, OrvoContainer caller) {
    final computing = container.graph.computingDerivedLabel;
    if (computing != null) throw ActionDuringComputeError(_name, computing);
    if (_disposed) {
      return Future.value(
        const _Outcome.cancelled(ActionCancelReason.disposed),
      );
    }
    final Object? key;
    try {
      key = _keyOf?.call(argument);
    } on Object catch (error, stackTrace) {
      // As if its body had thrown (ADR-0053); it affects no other call.
      final previous = _previousData;
      _generation++;
      _reportFailure(error, stackTrace);
      state.value = AsyncError<T>(error, stackTrace, previous: previous);
      return Future.value(_Outcome<T>.error(error, stackTrace));
    }
    final lane = _lanes[key] ??= _Lane<T>();
    switch (_concurrency) {
      case Debounce(:final duration):
        lane.debounced?.complete(
          const _Outcome.cancelled(ActionCancelReason.debounced),
        );
        lane.debounceTimer?.cancel();
        final pending = lane.debounced = Completer<_Outcome<T>>();
        lane.debounceTimer = Timer(duration, () {
          lane.debounced = null;
          lane.debounceTimer = null;
          pending.complete(_execute(argument, caller, key, lane));
        });
        return pending.future;
      case final policy when identical(policy, Concurrency.drop):
        if (lane.running > 0) {
          return Future.value(
            const _Outcome.cancelled(ActionCancelReason.dropped),
          );
        }
        return _execute(argument, caller, key, lane);
      case final policy when identical(policy, Concurrency.restart):
        final previous = lane.latest;
        if (previous != null && _active.containsKey(previous)) {
          _active[previous] = ActionCancelReason.superseded;
          // The cancelled call may end inside cancel(): the lane is still
          // in use.
          lane.waiting++;
          try {
            previous.cancel();
          } on Object {
            // A cancel callback threw: the replacement does not start.
            lane.waiting--;
            _releaseIfIdle(key, lane);
            rethrow;
          }
          lane.waiting--;
        }
        return _execute(argument, caller, key, lane);
      case final policy when identical(policy, Concurrency.queue):
        final done = Completer<_Outcome<T>>();
        final previousTail = lane.queueTail;
        lane.queueTail = done.future.then((_) {});
        lane.waiting++;
        previousTail.then((_) {
          lane.waiting--;
          done.complete(_execute(argument, caller, key, lane));
        });
        return done.future;
      default:
        return _execute(argument, caller, key, lane);
    }
  }

  /// The data the state shows or kept.
  AsyncData<T>? get _previousData => switch (state.peek()) {
    AsyncData<T>() && final data => data,
    AsyncLoading<T>(:final previous) => previous,
    AsyncError<T>(:final previous) => previous,
    AsyncIdle<T>() => null,
  };

  /// The caller of a failed call gets the error: a real failure (ADR-0047).
  void _reportFailure(Object error, StackTrace stackTrace) =>
      container.graph.observer?.onEvent(
        ComputationFailed(
          state.ref,
          error,
          stackTrace,
          source: FailureSource.action,
        ),
      );

  Future<_Outcome<T>> _execute(
    A argument,
    OrvoContainer caller,
    Object? key,
    _Lane<T> lane,
  ) {
    if (_disposed || caller._disposed) {
      _releaseIfIdle(key, lane);
      return Future.value(
        const _Outcome.cancelled(ActionCancelReason.disposed),
      );
    }
    final generation = ++_generation;
    final signal = lane.latest = CancelSignal();
    _active[signal] = ActionCancelReason.disposed;
    lane.running++;
    final previous = _previousData;
    state.value = AsyncLoading<T>(previous: previous);
    final ref = _ActionRefImpl(this, generation, signal, caller);
    final scoped = !identical(caller, container);
    if (scoped) caller._callerSignals.add(signal);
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
            _reportFailure(error, stackTrace);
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
          lane.running--;
          _releaseIfIdle(key, lane);
          _active.remove(signal);
          if (scoped) caller._callerSignals.remove(signal);
          ref.end();
        });
    return outcome.future;
  }

  bool _isCurrent(int generation) => !_disposed && generation == _generation;

  /// Back to idle (ADR-0037, INV-57): runs in progress keep going, but
  /// their results are no longer applied to the state.
  void reset() {
    if (_disposed) return;
    _generation++;
    state.value = AsyncIdle<T>();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final lane in _lanes.values) {
      lane.debounceTimer?.cancel();
      lane.debounced?.complete(
        const _Outcome.cancelled(ActionCancelReason.disposed),
      );
      lane.debounced = null;
    }
    for (final signal in List.of(_active.keys)) {
      _active[signal] = ActionCancelReason.disposed;
      signal.cancel();
    }
  }
}

final class _ActionRefImpl implements ActionRef, DisposeHost {
  _ActionRefImpl(
    this._runner,
    this._generation,
    this.cancelSignal,
    this.container,
  );

  /// `ref.onDispose` callbacks, run when the run ends (ADR-0039).
  List<void Function()>? _disposers;
  bool _ended = false;

  @override
  void addDisposeCallback(void Function() callback) {
    if (_ended) {
      runDisposeCallbacks([callback]);
    } else {
      (_disposers ??= []).add(callback);
    }
  }

  void end() {
    _ended = true;
    final callbacks = _disposers;
    _disposers = null;
    if (callbacks != null) runDisposeCallbacks(callbacks);
  }

  final _ActionRunner<Object?, Object?> _runner;
  final int _generation;

  @override
  final CancelSignal cancelSignal;

  @override
  bool get isCurrent => _runner._isCurrent(_generation);

  /// The container that ran the action: a scope reads through itself.
  @override
  final OrvoContainer container;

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

/// Invalidation and refresh of async definitions (ADR-0023, ADR-0037).
extension QueryInvalidation on Ref {
  /// Makes [target] stale: an async definition (usually a `query`), one key
  /// of a family (`item(42)`), or a whole family (`item`). A watched query
  /// reloads at once; an unwatched one on its next read or watch, so an
  /// action that reads it after this gets the new load (ADR-0046).
  ///
  /// Use it after a write that makes the data old (at the end of an
  /// action). To reload now and wait for it (pull to refresh), use
  /// [refresh].
  ///
  /// A watched query that is loading restarts its load, since the load may
  /// have started before what made the data old. When you know it started
  /// after (a push channel that reconnects right after the app came back,
  /// whose own refetch is already loading), pass `restartLoading: false`:
  /// the load in flight counts as the reload.
  void invalidate(Invalidatable target, {bool restartLoading = true}) =>
      container._invalidate(target, restartLoading);

  /// Runs [def] again now, watched or not, and completes with the value
  /// once the load settles: [AsyncData], or [AsyncError] if it failed.
  /// Never throws: the error is in the value.
  ///
  /// ```dart
  /// RefreshIndicator(
  ///   onRefresh: () => ref.refresh(catalog),
  ///   child: list,
  /// )
  /// ```
  Future<AsyncValue<T>> refresh<T>(AsyncDerivedDef<T> def) =>
      container.refresh(def);
}

/// A ref that owns the listeners made through it (a widget's, ADR-0038).
/// Internal.
@internal
abstract interface class ListenHost {
  /// Listens to [def] for as long as this host decides.
  void Function() listenFrom<T>(
    NodeDef<T> def,
    void Function(T? previous, T next) listener, {
    required bool fireImmediately,
  });
}

/// Calls each of [callbacks] in order; an error goes to the zone and does
/// not stop the others. Internal.
@internal
void runDisposeCallbacks(List<void Function()> callbacks) {
  for (final callback in callbacks) {
    try {
      callback();
    } on Object catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }
}

/// A ref that decides itself when its `onDispose` callbacks run (a run of
/// async work, an action run, a widget; ADR-0039). Internal.
@internal
abstract interface class DisposeHost {
  /// Runs [callback] when what this ref belongs to goes away.
  void addDisposeCallback(void Function() callback);
}

/// Releasing what a computation built (ADR-0039).
extension RefDispose on Ref {
  /// Runs [callback] when what this ref belongs to is done with the value
  /// it built:
  ///
  /// - in a `derived` computation: before it computes again, and when its
  ///   node is released or the container is disposed;
  /// - in a `state`'s initial value: when the node is released or the
  ///   container is disposed;
  /// - in async work (`asyncDerived`, `query`): when the next run starts,
  ///   and when the node is released or the container is disposed;
  /// - in an action: when the run ends;
  /// - in a widget: when the widget is disposed;
  /// - on a container, outside any of these: when it is disposed.
  ///
  /// ```dart
  /// final pushService = derived((ref) {
  ///   final service = PushService(ref.watch(api));
  ///   ref.onDispose(service.dispose);
  ///   return service;
  /// });
  /// ```
  ///
  /// A callback registered after that moment runs at once. Errors go to
  /// the zone and do not stop the other callbacks.
  void onDispose(void Function() callback) {
    final self = this;
    if (self is DisposeHost) {
      (self as DisposeHost).addDisposeCallback(callback);
    } else {
      container._onDispose(callback);
    }
  }
}

/// Listening from any ref (ADR-0038).
extension RefListen on Ref {
  /// Calls [listener] with the previous and new value whenever [def]
  /// changes; with [fireImmediately], also now, with a null previous
  /// value. Returns a function that stops listening.
  ///
  /// From a widget (`OrvoWidget`, `OrvoState`, `OrvoBuilder`) the listener
  /// belongs to the widget and stops when it is disposed:
  ///
  /// - in `initState` or an event handler, it listens until then;
  /// - in `build`, it listens while each build makes the same call, and
  ///   always calls the latest callback:
  ///
  /// ```dart
  /// Widget build(BuildContext context, Ref ref) {
  ///   ref.listen(saveNote, (previous, next) {
  ///     if (next case AsyncError(:final error)) showError(context, error);
  ///   });
  ///   return ...;
  /// }
  /// ```
  ///
  /// Elsewhere (a container, an action), call the returned function to
  /// stop. Not inside a derived computation, which must not have effects.
  void Function() listen<T>(
    NodeDef<T> def,
    void Function(T? previous, T next) listener, {
    bool fireImmediately = false,
  }) {
    final self = this;
    if (self is ListenHost) {
      return (self as ListenHost).listenFrom(
        def,
        listener,
        fireImmediately: fireImmediately,
      );
    }
    final computing = container.graph.computingDerivedLabel;
    if (computing != null) {
      throw StateError(
        'ref.listen was called while "$computing" was computing. Derived '
        'computations must not have side effects; listen from a widget, '
        'an action, or the container.',
      );
    }
    return container.listen(def, listener, fireImmediately: fireImmediately);
  }
}

/// Resetting, attempting and triggering actions (ADR-0037).
extension ActionControls on Ref {
  /// Puts [action]'s state back to [AsyncIdle], for example when a screen
  /// that shows its outcome opens again. Runs in progress are not
  /// cancelled: their callers still get the result, but it is no longer
  /// applied to the state (INV-57).
  void reset<A, T>(ActionDef<A, T> action) =>
      container._actionRunnerOf(action).reset();

  /// Runs [action] with [argument] and tells how the call ended:
  /// [ActionDone], [ActionFailed] or [ActionSkipped] (dropped, superseded,
  /// debounced, disposed). Never throws.
  ///
  /// ```dart
  /// switch (await ref.attempt(save, note)) {
  ///   case ActionDone(): showSnack('Saved');
  ///   case ActionFailed(:final error): showSnack('$error');
  ///   case ActionSkipped(): break;
  /// }
  /// ```
  ///
  /// When the UI changed before the call (optimistically), roll it back on
  /// [ActionSkipped] too: the call did not run.
  Future<ActionResult<T>> attempt<A, T>(ActionDef<A, T> action, A argument) =>
      container._attempt(action, argument);

  /// Runs an action without an argument, made with `task`: like
  /// `run(action, null)`.
  Future<T?> trigger<T>(ActionDef<Null, T> action) => run(action, null);

  /// Like [trigger], but like [Ref.runOrThrow].
  Future<T> triggerOrThrow<T>(ActionDef<Null, T> action) =>
      runOrThrow(action, null);

  /// Like [attempt], for an action without an argument, made with `task`:
  /// [ActionDone], [ActionFailed] or [ActionSkipped]. Never throws.
  ///
  /// ```dart
  /// switch (await ref.attemptTrigger(restorePurchases)) { ... }
  /// ```
  Future<ActionResult<T>> attemptTrigger<T>(ActionDef<Null, T> action) =>
      attempt(action, null);
}

/// Loads the next page of a `paged` definition in [container] (ADR-0026).
/// `ref.setData` (ADR-0048): the runner behind [def] if it exists, without
/// creating it.
@internal
bool setDataOf<T>(
  OrvoContainer container,
  AsyncDerivedDef<T> def,
  T Function(T current) update,
) {
  final runner = container._existingRunner(def);
  if (runner == null) return false;
  return runner.setData((current) => update(current as T));
}

@internal
Future<void> loadMoreOf<T>(OrvoContainer container, AsyncDerivedDef<T> def) {
  final resolved = container._canonical(def) as AsyncDerivedDef<T>;
  container.nodeOf(resolved);
  return container._asyncRunners[resolved]!.loadMore();
}

/// Applies [update] to [target] in [container] until [request] settles
/// (ADR-0027).
@internal
Future<R> optimisticOf<T, R>(
  OrvoContainer container,
  AsyncDerivedDef<T> target,
  T Function(T current) update,
  Future<R> Function() request, {
  bool reload = true,
}) {
  final resolved = container._canonical(target) as AsyncDerivedDef<T>;
  container.nodeOf(resolved);
  final runner = container._asyncRunners[resolved]!;
  final layer = runner.addLayer((current) => update(current as T));
  return Future<R>.sync(request).then(
    (result) {
      runner.settleLayer(layer, reload: reload);
      return result;
    },
    onError: (Object error, StackTrace stackTrace) {
      runner.removeLayer(layer);
      Error.throwWithStackTrace(error, stackTrace);
    },
  );
}

/// Applies every change of [changes] until [request] settles, as one
/// transaction (ADR-0034): the layers go on together, are undone together
/// if [request] fails, and settle together if it succeeds.
@internal
Future<R> optimisticAllOf<R>(
  OrvoContainer container,
  List<OptimisticChange<Object?>> changes,
  Future<R> Function() request, {
  bool reload = true,
}) {
  final layers = <(_AsyncRunner<Object?>, _Layer)>[];
  container.batch(() {
    for (final change in changes) {
      for (final runner in change._runners(container)) {
        layers.add((runner, runner.addLayer(change.update)));
      }
    }
  });
  return Future<R>.sync(request).then(
    (result) {
      container.batch(() {
        for (final (runner, layer) in layers) {
          runner.settleLayer(layer, reload: reload);
        }
      });
      return result;
    },
    onError: (Object error, StackTrace stackTrace) {
      container.batch(() {
        for (final (runner, layer) in layers) {
          runner.removeLayer(layer);
        }
      });
      Error.throwWithStackTrace(error, stackTrace);
    },
  );
}

/// One change of an optimistic transaction (ADR-0034): to an async
/// definition, or to every member of a family that has a node. Made with
/// `def.change(update)` or `family.changeEach(update)` from
/// `package:orvo/query.dart`.
final class OptimisticChange<T> {
  /// A change to [def].
  OptimisticChange.of(AsyncDerivedDef<T> this.def, T Function(T current) apply)
    : family = null,
      update = ((current) => apply(current as T));

  /// A change to every member of [family] that exists when the transaction
  /// starts.
  OptimisticChange.each(
    Family<Object?, AsyncDerivedDef<T>> this.family,
    T Function(T current) apply,
  ) : def = null,
      update = ((current) => apply(current as T));

  /// The definition changed, or null for a family change.
  final AsyncDerivedDef<T>? def;

  /// The family changed, or null.
  final Family<Object?, AsyncDerivedDef<T>>? family;

  /// The change, untyped.
  @internal
  final Object? Function(Object? current) update;

  /// Whether this changes [target], a definition as a container resolved it.
  bool _isFor(AsyncDerivedDef<Object?> target) {
    final def = this.def;
    final member = memberOf(target);
    if (def == null) return identical(member?.family, family);
    final key = memberOf(def);
    return key == null ? identical(def, target) : key == member;
  }

  Iterable<_AsyncRunner<Object?>> _runners(OrvoContainer container) {
    final def = this.def;
    if (def != null) return [container._runnerFor(def)!];
    // Members with a node, in this container's view: its own and its
    // ancestors' (shared members live in the ancestor).
    final runners = <_AsyncRunner<Object?>>{};
    for (OrvoContainer? c = container; c != null; c = c._parent) {
      for (final entry in List.of(c._members.entries)) {
        final value = entry.value;
        if (!identical(entry.key.family, family) ||
            value is! AsyncDerivedDef<Object?> ||
            !c._nodes.containsKey(value)) {
          continue;
        }
        final runner = container._runnerFor(value);
        if (runner != null) runners.add(runner);
      }
    }
    return runners;
  }
}

/// The changes of one queued call, on their targets until they are settled
/// or withdrawn (ADR-0054).
@internal
final class StandingChanges {
  /// Changes to show together, of a call in the queue of [owner].
  StandingChanges(this.owner, this.changes, {this.restored});

  /// Who shows them.
  final Object owner;

  /// The changes.
  final List<OptimisticChange<Object?>> changes;

  /// The place of the call among those an earlier session left; null for a
  /// call of this session.
  final int? restored;

  bool _failed = false;

  /// Where these go in [others], what is applied in order (null: a change of
  /// another kind): last, or for a call of an earlier session before all that
  /// was changed in this one.
  int placeIn(List<StandingChanges?> others) {
    final restored = this.restored;
    if (restored == null) return others.length;
    final before = others.lastIndexWhere((other) {
      final place = other?.restored;
      return place != null &&
          place < restored &&
          identical(other!.owner, owner);
    });
    return before + 1;
  }

  /// The update of [change]. If it throws, the data stays as it was: the call
  /// is queued and runs all the same, so this is not for its caller. Reported
  /// once.
  Object? Function(Object? current) guarded(OptimisticChange<Object?> change) =>
      (current) {
        try {
          return change.update(current);
        } on Object catch (error, stackTrace) {
          if (!_failed) {
            _failed = true;
            Zone.current.handleUncaughtError(error, stackTrace);
          }
          return current;
        }
      };
}

/// Nothing was stored under the key.
const Object _absent = Object();

/// Saves one persisted state (ADR-0028): debounced, in order, at once when
/// the app is hidden, the node released or the container disposed.
final class _Persister {
  _Persister(
    this.container,
    this.node,
    this.persist,
    this.store,
    Future<Object?>? pending,
    this.initial,
  ) : _latest = node.peek(),
      _previous = _closing[store]?[persist.key] {
    _previous?.whenComplete(() => _previous = null);
    if (pending == null) return;
    if (persist.merge == null) _updates = [];
    _awaitRead(pending);
  }

  /// The persister of the key that closed and is still reading or writing:
  /// a write of this one starts after it. Null if there is none.
  Future<void>? _previous;

  /// The updates made while the store has not answered: made again from the
  /// stored value. Not saved until then. Null once it has answered, or when
  /// the value was set and no longer depends on the stored one (ADR-0028).
  List<Object? Function(Object? value)>? _updates;

  bool get _hasUpdates => _updates?.isNotEmpty ?? false;

  void _awaitRead(Future<Object?> read) {
    restoring = read.then(
      (value) {
        restoring = null;
        unread = null;
        final hadUpdates = _hasUpdates;
        if (!identical(value, _absent)) _restored(value);
        _updates = null;
        if (hadUpdates || persist.merge != null) flush();
        _endIfDone();
      },
      onError: (Object error, StackTrace stackTrace) {
        restoring = null;
        final isMerged = persist.merge != null;
        final hadUpdates = _hasUpdates;
        _updates = null;
        if (!isMerged && _closed && !hadUpdates) {
          _endIfDone();
          return;
        }
        final failure = PersistError(persist.key, error, saving: false);
        // Once, however often it is tried again.
        final isFirst = unread == null;
        // Before the report: its handler may dispose the container, and
        // [close] must not write over what was not read.
        if (isMerged) {
          unread = failure;
          if (_closed) _readOnceMore();
        }
        if (isFirst) persist.report(failure, stackTrace);
        if (isMerged) return;
        // Like after a failed read of a store that answers at once: the
        // stored value stays until the user changes it, and they did.
        if (hadUpdates) flush();
        _endIfDone();
      },
    );
  }

  /// Why the stored items are not known; null once they are read. They are
  /// not written over until then (ADR-0030). Only with [Persist.merge].
  PersistError? unread;

  /// Reads again what could not be read.
  void readAgain() {
    if (unread == null || restoring != null) return;
    _awaitRead(
      Future.sync(() async {
        final text = await store.read(persist.key);
        return text == null ? _absent : await persist.decode(text);
      }),
    );
  }

  /// Gives up what could not be read: the value as it is now replaces it.
  void discardUnread() {
    if (unread == null || restoring != null) return;
    unread = null;
    _due = true;
    flush();
  }

  bool _isLastRead = false;

  /// After [close], for items that are not stored yet. If this read fails
  /// too they are lost, and who waits for them is told.
  void _readOnceMore() {
    if (_due && !_isLastRead) {
      _isLastRead = true;
      readAgain();
      return;
    }
    _savedNext?.completeError(DisposedNodeError(persist.key));
    _savedNext = null;
    _endIfDone();
  }

  /// By store and key: persisters that closed while they still had to read
  /// or write. A container opened right after on the same store reads after
  /// them, or one would overwrite the calls of the other.
  static final Expando<Map<String, Future<void>>> _closing = Expando();
  Completer<void>? _ended;

  /// For who waits for the write that runs, and for the one after it.
  Completer<void>? _saved;
  Completer<void>? _savedNext;

  /// Completes when the value as it is now has been saved, or failed to be
  /// (reported as a [PersistError]); null if nothing is being saved. Does not
  /// wait for the writes of later changes.
  Future<void>? get saving {
    if (restoring != null || unread != null || _dirty) {
      return (_savedNext ??= Completer<void>()).future;
    }
    return _writing ? (_saved ??= Completer<void>()).future : null;
  }

  /// After [close]: lets the next persister of the key read.
  void _endIfDone() {
    if (restoring != null || _writing) return;
    // Asked for while reading, and nothing was left to write.
    _savedNext?.complete();
    _savedNext = null;
    final ended = _ended;
    if (ended == null) return;
    _ended = null;
    final closing = _closing[store]!;
    if (identical(closing[persist.key], ended.future)) {
      closing.remove(persist.key);
    }
    ended.complete();
  }

  /// Completes when an asynchronous store has answered (or failed) and the
  /// value is in the node; null after that, and for a synchronous store.
  Future<void>? restoring;

  void _restored(Object? stored) {
    final merge = persist.merge;
    final updates = _updates;
    var value = stored;
    if (merge != null) {
      if (_changed) value = merge(stored, _latest);
    } else if (updates == null) {
      return; // A value set in the meantime wins.
    } else {
      // Restoring alone is not a change to save.
      for (final update in updates) {
        try {
          value = update(value);
        } on Object catch (error, stackTrace) {
          persist.report(
            PersistError(persist.key, error, saving: false),
            stackTrace,
          );
        }
      }
    }
    _latest = value;
    if (!_closed) node.value = value;
  }

  final OrvoContainer container;
  final SourceNode<Object?> node;
  final Persist persist;
  final PersistStore store;

  /// The initial value the definition computed, before any restore: with
  /// `deleteWhenInitial`, writing it removes the key (ADR-0040).
  final Object? initial;

  /// The value to save next.
  Object? _latest;

  /// Written since it was created (a late restore must not override it).
  bool _changed = false;

  /// A change not yet handed to the store.
  bool _due = false;

  /// A write is running; [_dirty] asks for another after it.
  bool _writing = false;
  bool _dirty = false;
  bool _closed = false;
  Timer? _timer;

  /// The node was written: with [update] applied to its value, or set.
  void changed([Object? Function(Object? value)? update]) {
    _changed = true;
    if (update == null) {
      _updates = null;
    } else {
      _updates?.add(update);
    }
    _latest = node.peek();
    _due = true;
    if (_closed) return;
    _timer?.cancel();
    // No debounce (restorable): writing to the restoration bucket is a
    // change in memory, sent to the engine at the end of the frame.
    if (persist.debounce == Duration.zero) {
      flush();
    } else {
      _timer = Timer(persist.debounce, flush);
    }
  }

  /// Starts the pending save now.
  void flush() {
    _timer?.cancel();
    _timer = null;
    if (!_due) return;
    // Saving now would replace stored items not read yet; saved when the
    // store answers, also after [close].
    if ((restoring != null || unread != null) && persist.merge != null) return;
    if (_hasUpdates) return;
    _due = false;
    if (_writing) {
      _dirty = true;
      return;
    }
    _write();
  }

  void _write() {
    _writing = true;
    _saved = _savedNext;
    _savedNext = null;
    final value = _latest;
    final store = this.store;
    final previous = _previous;
    Future<void>.sync(() async {
      if (previous != null) await previous;
      if (persist.deleteWhenInitial &&
          store is DeletablePersistStore &&
          value == initial) {
        await store.delete(persist.key);
        return;
      }
      final text = await persist.encode(value);
      await store.write(persist.key, text);
    }).then(
      (_) => _written(),
      onError: (Object error, StackTrace stackTrace) {
        persist.report(
          PersistError(persist.key, error, saving: true),
          stackTrace,
        );
        // Still to save: the next change, hide or dispose tries again.
        _due = true;
        _written();
      },
    );
  }

  void _written() {
    _writing = false;
    _saved?.complete();
    _saved = null;
    if (_dirty) {
      _dirty = false;
      _write();
    }
    _endIfDone();
  }

  /// The node goes away: the pending save starts now, later changes are
  /// not saved.
  void close() {
    flush();
    _closed = true;
    if (unread != null && restoring == null) _readOnceMore();
    final isReading =
        restoring != null && (persist.merge != null || _hasUpdates);
    if (isReading || _writing) {
      final ended = _ended = Completer<void>();
      (_closing[store] ??= {})[persist.key] = ended.future;
    }
  }
}

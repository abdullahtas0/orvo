/// The container: where the values of definitions live.
library;

import 'dart:async';

import 'package:meta/meta.dart';

import '../core/errors.dart';
import '../core/graph.dart';
import '../core/lifecycle.dart';
import '../core/observer.dart';
import '../core/scheduler.dart';
import 'async_value.dart';
import 'defs.dart';
import 'persist.dart' show PersistStore;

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
  ///
  /// `retry` is the retry policy of queries that do not set their own
  /// (ADR-0023); `RetryPolicy.none` turns retries off, for example in
  /// tests.
  OrvoContainer({
    List<Override> overrides = const [],
    FlushScheduler scheduler = const SyncScheduler(),
    GraphObserver? observer,
    ValueDescriber describeValue = describeTypeOnly,
    DateTime Function()? clock,
    this._retry,
  }) : clock = clock ?? DateTime.now,
       graph = Graph(
         scheduler: scheduler,
         observer: observer,
         describeValue: describeValue,
       ),
       _overrides = {for (final o in overrides) ?o.def: o},
       _familyOverrides = {
         for (final o in overrides) ?o.family: o.familyReplacement!,
       } {
    graph
      ..onUnobserved = _onUnobserved
      ..onObserved = _onObserved;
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
    final existing = _nodes[def];
    if (existing != null) {
      // Async nodes are written by effects. If a change has scheduled one
      // that has not run yet (Flutter runs effects in a microtask), run it,
      // and what it depends on, first: reads are never deferred (ADR-0007),
      // also for nodes that depend on async nodes (ADR-0020).
      if (graph.hasStaleMaintainers) graph.catchUp();
      original
        ..cacheOwner = this
        ..cacheNode = existing;
      return existing;
    }
    if (_disposed) throw StateError('OrvoContainer used after dispose');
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
    } finally {
      _creating.remove(def);
    }
    _nodes[def] = node;
    final restoring = _restoring;
    _restoring = null;
    if (restoring != null && restoring.$2 != null) {
      final (persist, store!, pending) = restoring;
      final persister = _Persister(
        this,
        node as SourceNode<Object?>,
        persist,
        store,
        pending,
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
      _infoOf(node).member = member;
      // Released at the end of the turn unless something watches it.
      _scheduleRelease(member);
    }
    original
      ..cacheOwner = this
      ..cacheNode = node;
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
    final resolved = replacement == null
        ? def
        : buildMember(key.family, key.key, replacement);
    _members[key] = resolved;
    return resolved as NodeDef<T>;
  }

  NodeDef<T> _canonical<T>(NodeDef<T> def) {
    final member = memberOf(def);
    return member == null ? def : _resolve(def, member);
  }

  /// The container's bookkeeping for [node], created on first use.
  _NodeInfo _infoOf(Node<Object?> node) =>
      (node.owner ??= _NodeInfo()) as _NodeInfo;

  void _onUnobserved(Node<Object?> node) {
    final info = node.owner as _NodeInfo?;
    if (info == null) return;
    final query = info.query;
    if (query != null && !query.watched) _scheduleUnwatched(query);
    final key = info.member;
    if (key != null) _scheduleRelease(key);
  }

  void _onObserved(Node<Object?> node) {
    final info = node.owner as _NodeInfo?;
    if (info == null) return;
    if (info.member != null) {
      // Watched again within its cache time: keep it.
      // Leaving its bucket is enough: the bucket's timer skips it.
      info
        ..cacheBucket = null
        ..cacheExpired = false;
    }
    info.query?.onWatched();
  }

  void _registerQuery(_AsyncRunner<Object?> query) {
    _queries.add(query);
    _infoOf(query.state).query = query;
    _infoOf(query.future).query = query;
    _queriesVisible ??= lifecycle.on(
      LifecycleTransition.visible,
      () => batch(() {
        for (final q in List.of(_queries)) {
          if (q.options!.refetchOnVisible && q.watched && q.shouldRefetch) {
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

  /// Makes [target] stale: a query (async definition), a key of a family,
  /// or a whole family (ADR-0023).
  void _invalidate(Object target) {
    switch (target) {
      case AsyncDerivedDef<Object?>():
        final def = _canonical(target) as AsyncDerivedDef<Object?>;
        _asyncRunners[def]?.invalidate();
      case Family<Object?, NodeDef<Object?>>():
        // Together: what depends on several keys runs once.
        batch(() {
          for (final entry in List.of(_members.entries)) {
            if (identical(entry.key.family, target)) {
              _asyncRunners[entry.value]?.invalidate();
            }
          }
        });
      default:
        throw ArgumentError.value(
          target,
          'target',
          'invalidate takes an async definition (query) or a family',
        );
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
        // A keyed query is kept for its cache time first (ADR-0023).
        if (def case AsyncDerivedDef(queryOptions: final options?)
            when options.cacheTime > Duration.zero) {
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
  (Persist, PersistStore?, Future<Object?>?)? _restoring;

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
      final raw = store.read(persist.key);
      if (raw is Future<String?>) {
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
        return (restored: false, value: null, pending: decoded, store: store);
      }
      return (restored: true, value: decoded, pending: null, store: store);
    } on Object catch (error, stackTrace) {
      fail(error, stackTrace);
      return (restored: false, value: null, pending: null, store: store);
    }
  }

  Node<Object?> _create(NodeDef<Object?> def) =>
      def.accept(_NodeFactory(this, _overrides[def]));

  @override
  T watch<T>(NodeDef<T> def) => _node(def).value as T;

  @override
  T read<T>(NodeDef<T> def) {
    final node = _node(def);
    // Reading (not watching) a future: the caller may await it, and a read
    // leaves no trace to tell when it stops, so a keyed node is kept, and a
    // query's load is not cancelled, until this load ends (INV-34,
    // ADR-0023). A watcher is followed instead.
    if (def is AsyncFutureDef) {
      _asyncRunners[_canonical((def as AsyncFutureDef<Object?>).source)]
        ?..reloadIfFailed()
        ..markFutureRead();
    }
    return node.peek() as T;
  }

  @override
  void set(StateWrite<Object?> write) {
    // The value matches the node's type: StateDef.to checked it.
    final node = _node(write.def) as SourceNode<Object?>;
    node.value = write.value;
    (node.owner as _NodeInfo?)?.persister?.changed();
  }

  @override
  void update<T>(StateDef<T> def, T Function(T current) update) {
    final node = nodeOf(def) as SourceNode<T>;
    node.value = update(read(def));
    (node.owner as _NodeInfo?)?.persister?.changed();
  }

  /// Runs [def]'s asynchronous work again, even though nothing it watched
  /// changed (for example pull to refresh). Earlier data is kept while it
  /// runs.
  void refresh<T>(AsyncDerivedDef<T> def) {
    final resolved = _canonical(def) as AsyncDerivedDef<T>;
    nodeOf(resolved);
    _asyncRunners[resolved]!.refresh();
  }

  @override
  Future<T?> run<A, T>(ActionDef<A, T> action, A argument) {
    // Never throws (see Ref.run), also after dispose: a tap that lands while
    // the scope is going away must not crash (INV-20).
    if (_disposed) return Future<T?>.value();
    return _runnerOf(action).start(argument).then((outcome) => outcome.value);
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

  /// Whether [dispose] was called.
  @internal
  bool get isDisposed => _disposed;

  /// Stops every listener and releases every node. The container cannot be
  /// used afterwards.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final callback in _disposers) {
      callback();
    }
    _disposers.clear();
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
final class _NodeInfo {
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

/// Keyed queries whose cache time started in the same release pass, with
/// one timer for all of them.
final class _CacheBucket {
  _CacheBucket(this.timer);
  final Timer timer;
  final List<(_NodeInfo, _Key)> entries = [];
}

final class _AsyncRunner<T> {
  _AsyncRunner(this.container, AsyncDerivedDef<T> def, Override? override)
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
      options = def.queryOptions,
      paging = def.paging {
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
    } else if (paging != null) {
      // Only to hear when nothing watches it (a page load is cancelled).
      container._infoOf(state).query = this;
    }
  }

  /// The paging behavior (ADR-0026), or null.
  final Paging? paging;

  /// The cancel signal of the page load in progress, or null.
  CancelSignal? _moreSignal;

  /// Loads the next page, if the value is data with a next page and no page
  /// is loading (INV-39).
  Future<void> loadMore() {
    final paging = this.paging;
    if (paging == null || _disposed || _moreSignal != null) {
      return Future.value();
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

  /// Cancels the page load in progress, if any.
  void _cancelMore() {
    final signal = _moreSignal;
    if (signal == null) return;
    _moreSignal = null;
    signal.cancel();
  }

  /// The query behavior (ADR-0023), or null for a plain async definition.
  final QueryOptions? options;
  int _retryCount = 0;
  Object? _lastError;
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
    if (options == null) return; // paged without query options
    if (shouldRefetch) {
      refresh();
    } else {
      schedulePoll();
    }
  }

  /// A trigger (visible, online): reload if watched and stale.
  void refetchIfStale() {
    if (watched && shouldRefetch) refresh();
  }

  void invalidate() {
    _invalidated = true;
    if (watched) refresh();
  }

  void schedulePoll() {
    stopPolling();
    final interval = options?.refetchInterval;
    if (interval == null || _disposed || !watched) return;
    if (!container.lifecycle.state.peek().visible) return;
    _pollTimer = Timer(interval, () {
      _pollTimer = null;
      if (watched && container.lifecycle.state.peek().visible) refresh();
    });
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
    if (options == null) return;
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

  void _run() {
    _refreshToken.value; // Tracked: refresh() re-runs the work.
    final generation = ++_generation;
    _signal?.cancel();
    final signal = _signal = CancelSignal();
    _cancelMore();
    final previous = switch (_server) {
      AsyncData<T>(:final value, :final updatedAt) when paging != null =>
        AsyncData<T>(paging!.idle(value) as T, updatedAt: updatedAt),
      AsyncData<T>() && final data => data,
      AsyncLoading<T>(:final previous) => previous,
      AsyncError<T>(:final previous) => previous,
      AsyncIdle<T>() => null,
    };
    final isRetry = _isRetry;
    _isRetry = false;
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
        _invalidated = false;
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
        final delay = options == null
            ? null
            : (options!.retry ??
                      container._retry ??
                      const RetryPolicy.exponential())
                  .delayFor(_retryCount, error);
        if (delay != null) {
          // Retry (ADR-0023): stay loading, keep the period's future open.
          final next = _retryCount + 1;
          _lastError = error;
          _write(
            context,
            AsyncLoading<T>(
              previous: previous,
              lastError: error,
              retryCount: next,
            ),
          );
          _releaseRetained();
          _retryTimer = Timer(delay, () {
            _retryTimer = null;
            if (_disposed) return;
            _retryCount = next;
            _isRetry = true;
            refresh();
          });
          return;
        }
        _write(context, AsyncError<T>(error, stackTrace, previous: previous));
        _settle()?.completeError(error, stackTrace);
        _releaseRetained();
        if (options != null) schedulePoll();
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
      AsyncLoading<T>(:final previous?, :final lastError, :final retryCount) =>
        AsyncLoading<T>(
          previous: apply(previous),
          lastError: lastError,
          retryCount: retryCount,
        ),
      AsyncError<T>(:final error, :final stackTrace, :final previous?) =>
        AsyncError<T>(error, stackTrace, previous: apply(previous)),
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

  /// The request of [layer] failed: only its change is undone.
  void removeLayer(_Layer layer) {
    if (!_layers.remove(layer) || _disposed) return;
    state.value = _layered(_server);
  }

  /// The request of [layer] succeeded: the target reloads, and the layer
  /// goes when data from a load started after now arrives; at once if
  /// nothing watches the target (no reload).
  void settleLayer(_Layer layer) {
    if (_disposed || !_layers.contains(layer)) return;
    layer.settledAt = _generation;
    invalidate();
    if (!watched) removeLayer(layer);
  }

  void refresh() {
    if (_disposed) return;
    // The new loading period starts now, not when the work runs (the
    // scheduler may run it later): a `.future` read right after (for
    // example by [reloadIfFailed]) gets the new result, not the previous
    // one.
    if (_period == null) {
      final period = _period = _newPeriod();
      future.value = period.future;
    }
    _refreshToken.value = _refreshToken.peek() + 1;
  }

  /// Reading the future of a query that failed or was invalidated starts a
  /// new load: whoever awaits it gets an answer, not a known failure. Fresh
  /// and merely stale data is returned as it is (INV-36). Not inside a
  /// derived computation, which may not write.
  void reloadIfFailed() {
    if (options == null || _disposed) return;
    final value = _server;
    if (value is AsyncLoading<T>) return;
    if (value is! AsyncError<T> && !_invalidated) return;
    if (container.graph.computingDerivedLabel != null) return;
    refresh();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _signal?.cancel();
    _cancelMore();
    _layers.clear();
    _retryTimer?.cancel();
    stopPolling();
    _releaseRetained();
    if (options != null) container._unregisterQuery(this);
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
  _Layer(this.update);

  final Object? Function(Object? current) update;
  int? settledAt;
}

/// The ref of a later page's load (ADR-0026): [watch] reads without
/// depending. What the list restarts on is what its first page watched;
/// a later page depending on item data would send the list back to its
/// first page whenever one item reloads.
final class _PageRef implements AsyncRef {
  _PageRef(this._runner, this._generation, this.cancelSignal);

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
    var initial = _graph.untracked(
      () => override != null
          ? override.create!(container) as X
          : def.initial(container),
    );
    final persist = def.persist;
    if (override == null && persist != null) {
      // After the initial value: a persisted state created while computing
      // it has picked up its own restore already.
      final restore = container._restore(persist);
      if (restore.restored) initial = restore.value as X;
      container._restoring = (persist, restore.store, restore.pending);
    }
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
        ? (Ref ref) => override.create!(ref) as X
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

/// Invalidation for queries (ADR-0023); exported from `package:orvo/query.dart`.
extension QueryInvalidation on Ref {
  /// Makes [target] stale: an async definition (usually a `query`), one key
  /// of a family (`item(42)`), or a whole family (`item`). A watched query
  /// reloads at once; an unwatched one reloads when it is watched again.
  void invalidate(Object target) => container._invalidate(target);
}

/// Loads the next page of a `paged` definition in [container] (ADR-0026).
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
  Future<R> Function() request,
) {
  final resolved = container._canonical(target) as AsyncDerivedDef<T>;
  container.nodeOf(resolved);
  final runner = container._asyncRunners[resolved]!;
  final layer = runner.addLayer((current) => update(current as T));
  return Future<R>.sync(request).then(
    (result) {
      runner.settleLayer(layer);
      return result;
    },
    onError: (Object error, StackTrace stackTrace) {
      runner.removeLayer(layer);
      Error.throwWithStackTrace(error, stackTrace);
    },
  );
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
  ) : _latest = node.peek() {
    pending?.then(
      (value) {
        // A write in the meantime wins; restoring is not a change to save.
        if (_closed || _changed || identical(value, _absent)) return;
        node.value = value;
        _latest = value;
      },
      onError: (Object error, StackTrace stackTrace) {
        if (_closed) return;
        persist.report(
          PersistError(persist.key, error, saving: false),
          stackTrace,
        );
      },
    );
  }

  final OrvoContainer container;
  final SourceNode<Object?> node;
  final Persist persist;
  final PersistStore store;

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

  /// The node was written.
  void changed() {
    _changed = true;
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
    _due = false;
    if (_writing) {
      _dirty = true;
      return;
    }
    _write();
  }

  void _write() {
    _writing = true;
    final value = _latest;
    Future<void>.sync(() async {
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
    if (_dirty) {
      _dirty = false;
      _write();
    }
  }

  /// The node goes away: the pending save starts now, later changes are
  /// not saved.
  void close() {
    flush();
    _closed = true;
  }
}

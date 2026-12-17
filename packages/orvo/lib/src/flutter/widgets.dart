/// Flutter widgets: the scope that holds the container, and widgets that
/// rebuild when what they watched changes (Phase 0.x P2).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../api/container.dart';
import '../api/defs.dart';
import '../api/persist.dart' show restorationStore;
import '../core/errors.dart';
import '../core/graph.dart';
import '../core/observer.dart';
import '../devtools/bridge.dart';
import 'frame_scheduler.dart';
import 'lifecycle_binding.dart';
import 'restoration.dart';

/// Holds the app's [OrvoContainer]. Put one at the root:
///
/// ```dart
/// runApp(const OrvoScope(child: MyApp()));
/// ```
///
/// It creates the container with the frame-aware scheduler, so a write made
/// while building never rebuilds a widget during the build (INV-10), and
/// connects the app lifecycle (ADR-0012). The container is disposed with the
/// scope, unless it was passed in.
///
/// In debug builds the container is visible in the orvo DevTools extension
/// (dependency graph, values, event timeline with causes) under [name].
/// Containers passed to [OrvoScope.withContainer] are not.
///
/// An `OrvoScope` below another one is a subtree scope (ADR-0031): it
/// replaces [overrides] for the widgets below it and shares everything else
/// with the scope above.
///
/// ```dart
/// ListView.builder(
///   itemBuilder: (context, i) => OrvoScope(
///     overrides: [currentTodo.overrideWithValue(todos[i])],
///     child: const TodoTile(),
///   ),
/// );
/// ```
///
/// States that are not overridden are the outer scope's, and so are
/// computed values that do not depend on an override; values that do are
/// computed for the subtree. When the scope rebuilds with a new value in an
/// `overrideWithValue`, the subtree sees it (see
/// [OrvoContainer.updateOverrides]). [observer], [describeValue], [name],
/// [retry], [queryDefaults] and [restorationId] belong to the root scope: a nested scope
/// that sets one throws `NestedScopeError` (OV010).
class OrvoScope extends StatefulWidget {
  /// Creates a scope with its own container.
  const OrvoScope({
    required this.child,
    this.overrides = const [],
    this.observer,
    this.describeValue = describeTypeOnly,
    this.name,
    this.retry,
    this.queryDefaults,
    this.restorationId,
    this.onCreate,
    super.key,
  }) : container = null;

  /// Creates a scope around an existing [container]. The caller owns it and
  /// must dispose it; it should use [FrameAwareScheduler].
  const OrvoScope.withContainer({
    required OrvoContainer this.container,
    required this.child,
    this.restorationId,
    super.key,
  }) : overrides = const [],
       observer = null,
       describeValue = describeTypeOnly,
       name = null,
       retry = null,
       queryDefaults = null,
       onCreate = null;

  /// The widget below this scope.
  final Widget child;

  /// Definitions replaced in this scope's container, or for the subtree
  /// below a nested scope.
  final List<Override> overrides;

  /// Receives every graph event (DevTools, logging).
  final GraphObserver? observer;

  /// How values appear in observer events and DevTools. The default shows
  /// only the type; pass for example `(v) => '$v'` to show contents in
  /// debug builds. Nodes created with `sensitive: true` are always redacted
  /// (INV-51).
  final ValueDescriber describeValue;

  /// The name DevTools shows for this scope's container.
  final String? name;

  /// The retry policy of queries that do not set their own (ADR-0023);
  /// `RetryPolicy.none` turns retries off, for example in widget tests.
  final RetryPolicy? retry;

  /// Freshness, cache time and refetch triggers of queries that do not set
  /// their own (ADR-0044). Root only, like [retry].
  final QueryDefaults? queryDefaults;

  /// An externally owned container, or null to create one.
  final OrvoContainer? container;

  /// Called once with this scope's container, right after it is created
  /// and before anything below the scope builds (ADR-0038): start-up work
  /// such as restoring a session or binding lifecycle hooks.
  ///
  /// ```dart
  /// OrvoScope(
  ///   onCreate: (container) => container.trigger(restoreSession),
  ///   child: const App(),
  /// )
  /// ```
  ///
  /// A nested scope gets its subtree scope. Prefer this to
  /// [OrvoScope.withContainer] when the app only needs the container: the
  /// scope keeps owning it, and it stays visible in DevTools.
  final void Function(OrvoContainer container)? onCreate;

  /// Turns on state restoration for `restorable` states (ADR-0029): the
  /// scope keeps their values under this id in Flutter's restoration data,
  /// and restores them before the first frame after the OS restarted the
  /// app. Null: restorable states keep their initial values.
  ///
  /// Uses the restoration bucket of a [RestorationScope] above, or else
  /// loads the root bucket itself (and defers the first frame until it is
  /// there), like [RootRestorationScope]. Only Android and iOS restore
  /// apps; elsewhere the bucket is null and nothing is restored.
  final String? restorationId;

  /// The container of the closest [OrvoScope] above [context].
  static OrvoContainer containerOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_OrvoInherited>();
    if (scope == null) throw MissingScopeError(context.widget.toString());
    return scope.container;
  }

  @override
  State<OrvoScope> createState() => _OrvoScopeState();
}

class _OrvoScopeState extends State<OrvoScope> {
  late final OrvoContainer _container;
  late final bool _owned;

  /// A subtree scope of the container above (ADR-0031).
  bool _nested = false;
  FlutterLifecycleBinding? _lifecycle;
  DevToolsObserver? _devTools;

  // State restoration (ADR-0029).
  bool _waitingForRootBucket = false;
  bool _listeningToManager = false;
  RestorationBucket? _parentBucket;
  RestorationBucket? _bucket;
  BucketStore? _store;

  bool get _ready => widget.restorationId == null || !_waitingForRootBucket;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.restorationId == null) return;
    final ancestor = RestorationScope.maybeOf(context);
    if (ancestor != null) {
      _useParent(ancestor);
    } else if (_parentBucket == null && !_waitingForRootBucket) {
      _loadRootBucket();
    }
  }

  void _loadRootBucket() {
    _waitingForRootBucket = true;
    RendererBinding.instance.deferFirstFrame();
    final manager = ServicesBinding.instance.restorationManager;
    manager.rootBucket.then((bucket) {
      if (mounted) {
        if (bucket != null) _useParent(bucket);
        if (!_listeningToManager) {
          _listeningToManager = true;
          manager.addListener(_rootBucketReplaced);
        }
        setState(() => _waitingForRootBucket = false);
      }
      RendererBinding.instance.allowFirstFrame();
    });
  }

  /// Flutter replaced the root bucket (for example after restoring): later
  /// writes go to the new one. Values already read are not read again.
  void _rootBucketReplaced() {
    ServicesBinding.instance.restorationManager.rootBucket.then((bucket) {
      if (mounted && bucket != null) _useParent(bucket);
    });
  }

  void _useParent(RestorationBucket parent) {
    if (identical(parent, _parentBucket)) return;
    _parentBucket = parent;
    _releaseBucket();
    final bucket = _bucket = parent.claimChild(
      widget.restorationId!,
      debugOwner: this,
    );
    final store = _store = BucketStore(bucket);
    _container.set(restorationStore.to(store));
  }

  void _releaseBucket() {
    _store?.closed = true;
    _store = null;
    _bucket?.dispose();
    _bucket = null;
  }

  @override
  void initState() {
    super.initState();
    _owned = widget.container == null;
    // Below another scope: a subtree scope of its container (ADR-0031). An
    // explicit withContainer is an isolated container.
    final outer = _owned
        ? context.getElementForInheritedWidgetOfExactType<_OrvoInherited>()
        : null;
    if (outer != null) {
      if (widget.observer != null ||
          !identical(widget.describeValue, describeTypeOnly) ||
          widget.name != null ||
          widget.retry != null ||
          widget.queryDefaults != null ||
          widget.restorationId != null) {
        throw NestedScopeError(widget.toString());
      }
      _nested = true;
      _container = (outer.widget as _OrvoInherited).container.scope(
        overrides: widget.overrides,
      );
      widget.onCreate?.call(_container);
      return;
    }
    // In debug builds, own containers are visible in the orvo DevTools
    // extension. kDebugMode is const, so release and profile builds contain
    // none of this (profile measurements stay free of observer cost).
    final devTools = kDebugMode && _owned
        ? DevToolsBridge.instance.observer(next: widget.observer)
        : null;
    _devTools = devTools;
    _container =
        widget.container ??
        OrvoContainer(
          overrides: widget.overrides,
          scheduler: FrameAwareScheduler(),
          observer: devTools ?? widget.observer,
          describeValue: widget.describeValue,
          retry: widget.retry,
          queryDefaults: widget.queryDefaults ?? const QueryDefaults(),
        );
    if (devTools != null) {
      DevToolsBridge.instance.attach(devTools, _container, name: widget.name);
    }
    _lifecycle = FlutterLifecycleBinding(_container.lifecycle);
    widget.onCreate?.call(_container);
  }

  @override
  void didUpdateWidget(OrvoScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_nested && !identical(widget.overrides, oldWidget.overrides)) {
      _container.updateOverrides(widget.overrides);
    }
  }

  @override
  void dispose() {
    if (_listeningToManager) {
      ServicesBinding.instance.restorationManager.removeListener(
        _rootBucketReplaced,
      );
    }
    _releaseBucket();
    final devTools = _devTools;
    if (devTools != null) DevToolsBridge.instance.detach(devTools);
    _lifecycle?.dispose();
    if (_owned) _container.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _OrvoInherited(
    container: _container,
    // Children are built once restoration data is there, so their first
    // read of a restorable state gets the restored value (INV-46).
    child: _ready ? widget.child : const SizedBox.shrink(),
  );
}

class _OrvoInherited extends InheritedWidget {
  const _OrvoInherited({required this.container, required super.child});

  final OrvoContainer container;

  @override
  bool updateShouldNotify(_OrvoInherited old) => container != old.container;
}

/// A widget that rebuilds when a node it watched changes.
///
/// ```dart
/// class CounterText extends OrvoWidget {
///   const CounterText({super.key});
///
///   @override
///   Widget build(BuildContext context, Ref ref) =>
///       Text('${ref.watch(counter)}');
/// }
/// ```
///
/// Only this widget rebuilds, and at most once per frame. `ref.watch` tracks
/// during build, layout and paint (so it also works inside a `LayoutBuilder`
/// callback); in event handlers such as `onPressed` it just reads.
abstract class OrvoWidget extends StatefulWidget {
  /// Creates the widget.
  const OrvoWidget({super.key});

  /// Builds the widget. Values read with [Ref.watch] are tracked.
  Widget build(BuildContext context, Ref ref);

  @override
  State<OrvoWidget> createState() => _OrvoWidgetState();
}

/// An [OrvoWidget] defined by a [builder] function.
class OrvoBuilder extends OrvoWidget {
  /// Creates the widget.
  const OrvoBuilder({required this.builder, super.key});

  /// Builds the widget; values read with [Ref.watch] are tracked.
  final Widget Function(BuildContext context, Ref ref) builder;

  @override
  Widget build(BuildContext context, Ref ref) => builder(context, ref);
}

class _OrvoWidgetState extends State<OrvoWidget> {
  late final _WidgetRef _ref = _WidgetRef(this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ref.bind(OrvoScope.containerOf(context));
  }

  @override
  void activate() {
    super.activate();
    _ref.listenToTickerMode();
  }

  @override
  void dispose() {
    _ref.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _ref.track(() => widget.build(context, _ref));
}

/// A [StatefulWidget] whose [State] has a [Ref] (ADR-0038): for screens with
/// controllers, timers, or reactions to changes (navigate, show a snackbar).
///
/// ```dart
/// class SignInScreen extends OrvoStatefulWidget {
///   const SignInScreen({super.key});
///
///   @override
///   OrvoState<SignInScreen> createState() => _SignInScreenState();
/// }
///
/// class _SignInScreenState extends OrvoState<SignInScreen> {
///   final email = TextEditingController();
///
///   @override
///   void initState() {
///     super.initState();
///     ref.listen(session, (previous, next) {
///       if (next != null) Navigator.of(context).pop();
///     });
///   }
///
///   @override
///   void dispose() {
///     email.dispose();
///     super.dispose();
///   }
///
///   @override
///   Widget build(BuildContext context) {
///     final busy = ref.watch(signIn).isLoading;
///     return TextField(controller: email, enabled: !busy);
///   }
/// }
/// ```
abstract class OrvoStatefulWidget extends StatefulWidget {
  /// Creates the widget.
  const OrvoStatefulWidget({super.key});

  @override
  OrvoState<OrvoStatefulWidget> createState();

  @override
  StatefulElement createElement() => _OrvoStatefulElement(this);
}

class _OrvoStatefulElement extends StatefulElement {
  _OrvoStatefulElement(OrvoStatefulWidget super.widget);

  @override
  Widget build() {
    final state = this.state as OrvoState<OrvoStatefulWidget>;
    return state._ref.track(super.build);
  }
}

/// The [State] of an [OrvoStatefulWidget]: [ref] reads, watches, writes and
/// listens like the `ref` of an [OrvoWidget].
///
/// - `ref.watch` in [build] rebuilds this widget when the value changes,
///   once per frame at most.
/// - `ref.listen` in [initState] (or an event handler) keeps listening
///   until the widget is disposed. In [build] it listens while the widget
///   keeps calling it.
/// - [ref] is usable from [initState] on. After [dispose], work that
///   outlives the widget (an async teardown, a post-frame callback, a
///   handler that fires after the screen closed) can still use `ref.read`,
///   writes, `ref.run` and `ref.container`, as long as the scope's container
///   lives; `ref.watch` and `ref.listen` throw a [StateError].
abstract class OrvoState<T extends OrvoStatefulWidget> extends State<T> {
  late final _WidgetRef _ref = _WidgetRef(this);

  /// Reads, watches, writes and listens to definitions.
  Ref get ref {
    if (_ref._container == null) {
      // initState: the scope is looked up without depending on it;
      // didChangeDependencies depends on it right after.
      final scope = context
          .getElementForInheritedWidgetOfExactType<_OrvoInherited>();
      if (scope == null) throw MissingScopeError(widget.toString());
      _ref.bind((scope.widget as _OrvoInherited).container);
    }
    return _ref;
  }

  @override
  @mustCallSuper
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ref.bind(OrvoScope.containerOf(context));
  }

  @override
  @mustCallSuper
  void activate() {
    super.activate();
    _ref.listenToTickerMode();
  }

  @override
  @mustCallSuper
  void dispose() {
    _ref.dispose();
    super.dispose();
  }
}

/// A listener registered with `ref.listen` from a widget.
final class _WidgetListener {
  _WidgetListener(this.def, this.listener);

  final NodeDef<Object?> def;
  void Function(Object? previous, Object? next) listener;
  late final void Function() stop;
}

/// The [Ref] of a widget: tracks what its build watched, rebuilds it on a
/// change (not while its subtree is hidden), and owns its listeners.
final class _WidgetRef implements Ref, ListenHost, DisposeHost {
  _WidgetRef(this._state);

  final State _state;
  OrvoContainer? _container;
  WatcherNode? _watcher;
  ValueListenable<TickerModeData>? _tickerMode;
  bool _rebuildWhenUnmuted = false;
  bool _disposed = false;

  /// `ref.onDispose` callbacks (ADR-0039).
  List<void Function()>? _disposers;

  @override
  void addDisposeCallback(void Function() callback) {
    if (_disposed) {
      runDisposeCallbacks([callback]);
    } else {
      (_disposers ??= []).add(callback);
    }
  }

  /// Listeners made outside build: kept until dispose.
  List<_WidgetListener>? _kept;

  /// Listeners made by the last build, in call order; and those of the
  /// build in progress (null outside build).
  List<_WidgetListener> _built = const [];
  List<_WidgetListener>? _building;

  @override
  OrvoContainer get container => _container!;

  void bind(OrvoContainer container) {
    if (!identical(container, _container)) {
      _watcher?.dispose();
      _stopAll();
      _container = container;
      _watcher = container.graph.watcher(
        _onInvalidate,
        label: _state.widget.runtimeType.toString(),
      );
      _updatePaused();
    }
    listenToTickerMode();
  }

  void listenToTickerMode() {
    final notifier = TickerMode.getValuesNotifier(_state.context);
    if (identical(notifier, _tickerMode)) return;
    _tickerMode?.removeListener(_onTickerModeChanged);
    _tickerMode = notifier..addListener(_onTickerModeChanged);
    _updatePaused();
  }

  /// A widget in a hidden subtree does not make a trigger load what it
  /// watches (ADR-0045, INV-66). Pausing is immediate; resuming waits for
  /// a microtask, so the loads it starts do not write during a build.
  void _updatePaused() {
    final watcher = _watcher;
    if (watcher == null || _disposed) return;
    if (_tickerMode?.value.enabled == false) {
      watcher.paused = true;
    } else if (watcher.paused) {
      scheduleMicrotask(() {
        if (!_disposed &&
            identical(watcher, _watcher) &&
            _tickerMode?.value.enabled != false) {
          watcher.paused = false;
        }
      });
    }
  }

  void _rebuild() => (_state.context as Element).markNeedsBuild();

  void _onInvalidate() {
    if (!_state.mounted) return;
    if (_tickerMode?.value.enabled == false) {
      // Hidden subtree (for example a route below the top one): rebuild when
      // it becomes visible again, not now.
      _rebuildWhenUnmuted = true;
      return;
    }
    if (_building != null) {
      // Changed during this widget's own build (watching a stale value
      // starts its load, ADR-0046): the element is dirty now, so
      // markNeedsBuild would be dropped. Rebuild once this build is over.
      scheduleMicrotask(() {
        if (!_disposed && _state.mounted) _rebuild();
      });
      return;
    }
    _rebuild();
  }

  void _onTickerModeChanged() {
    _updatePaused();
    if (_rebuildWhenUnmuted && _tickerMode!.value.enabled && _state.mounted) {
      _rebuildWhenUnmuted = false;
      _rebuild();
    }
  }

  Widget track(Widget Function() build) {
    final building = _building = [];
    try {
      return _watcher!.track(build);
    } finally {
      _building = null;
      // Listeners the build did not make again stop.
      for (var i = building.length; i < _built.length; i++) {
        _built[i].stop();
      }
      _built = building;
    }
  }

  @override
  void Function() listenFrom<T>(
    NodeDef<T> def,
    void Function(T? previous, T next) listener, {
    required bool fireImmediately,
  }) {
    _checkNotDisposed('listen');
    void call(Object? previous, Object? next) =>
        listener(previous as T?, next as T);
    final building = _building;
    if (building != null) {
      // In build: the same call in the same place keeps its subscription
      // and gets the latest callback.
      final index = building.length;
      final previous = index < _built.length ? _built[index] : null;
      if (previous != null && identical(previous.def, def)) {
        previous.listener = call;
        building.add(previous);
        return previous.stop;
      }
      previous?.stop();
      final entry = _subscribe(def, call, fireImmediately);
      building.add(entry);
      return entry.stop;
    }
    final entry = _subscribe(def, call, fireImmediately);
    (_kept ??= []).add(entry);
    return entry.stop;
  }

  _WidgetListener _subscribe<T>(
    NodeDef<T> def,
    void Function(Object? previous, Object? next) listener,
    bool fireImmediately,
  ) {
    final entry = _WidgetListener(def, listener);
    final cancel = container.listen<T>(
      def,
      (previous, next) => entry.listener(previous, next),
      fireImmediately: fireImmediately,
    );
    entry.stop = () {
      cancel();
      _kept?.remove(entry);
    };
    return entry;
  }

  void _stopAll() {
    for (final entry in [...?_kept, ..._built]) {
      entry.stop();
    }
    _kept = null;
    _built = const [];
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _tickerMode?.removeListener(_onTickerModeChanged);
    _stopAll();
    _watcher?.dispose();
    final callbacks = _disposers;
    _disposers = null;
    if (callbacks != null) runDisposeCallbacks(callbacks);
  }

  /// `watch` and `listen` belong to a live widget: after dispose nothing
  /// would rebuild, and a listener would never be cancelled (INV-65).
  void _checkNotDisposed(String method) {
    if (_disposed) {
      throw StateError(
        'ref.$method after ${_state.widget.runtimeType} was disposed. '
        'ref.read, writes, ref.run and ref.container still work; to listen '
        'past the widget, use ref.container.listen and cancel it yourself.',
      );
    }
  }

  @override
  T watch<T>(NodeDef<T> def) {
    _checkNotDisposed('watch');
    // No wakeBeforeWatch here: running the load inside build would write a
    // node this widget may already watch, during its own build. A stale
    // value starts its load from onWatched or onResumed instead (ADR-0046).
    final node = container.nodeOf(def);
    final watcher = _watcher!;
    if (container.hasStaleAsync) {
      // A paused widget may keep this value live, so this watch is no
      // first observation: wake it after the build.
      final scope = container;
      scheduleMicrotask(() {
        if (!_disposed && identical(watcher, _watcher) && !watcher.paused) {
          scope.wakeBeforeWatch(def);
        }
      });
    }
    if (!watcher.isTracking &&
        SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks) {
      // Read after build returned but within the frame (for example in a
      // LayoutBuilder callback): still a dependency of this widget.
      watcher.extend(node);
      return node.peek();
    }
    return node.value;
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

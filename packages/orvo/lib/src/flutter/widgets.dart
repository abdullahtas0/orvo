/// Flutter widgets: the scope that holds the container, and widgets that
/// rebuild when what they watched changes (Phase 0.x P2).
library;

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
/// [retry] and [restorationId] belong to the root scope: a nested scope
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
    this.restorationId,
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
       retry = null;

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

  /// An externally owned container, or null to create one.
  final OrvoContainer? container;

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
          widget.restorationId != null) {
        throw NestedScopeError(widget.toString());
      }
      _nested = true;
      _container = (outer.widget as _OrvoInherited).container.scope(
        overrides: widget.overrides,
      );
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
        );
    if (devTools != null) {
      DevToolsBridge.instance.attach(devTools, _container, name: widget.name);
    }
    _lifecycle = FlutterLifecycleBinding(_container.lifecycle);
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

class _OrvoWidgetState extends State<OrvoWidget> implements Ref {
  OrvoContainer? _container;
  WatcherNode? _watcher;
  ValueListenable<TickerModeData>? _tickerMode;
  bool _rebuildWhenUnmuted = false;

  @override
  OrvoContainer get container => _container!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final container = OrvoScope.containerOf(context);
    if (!identical(container, _container)) {
      _watcher?.dispose();
      _container = container;
      _watcher = container.graph.watcher(
        _onInvalidate,
        label: widget.runtimeType.toString(),
      );
    }
    _listenToTickerMode();
  }

  @override
  void activate() {
    super.activate();
    // Moved in the tree: the TickerMode ancestor may have changed.
    _listenToTickerMode();
  }

  void _listenToTickerMode() {
    final notifier = TickerMode.getValuesNotifier(context);
    if (identical(notifier, _tickerMode)) return;
    _tickerMode?.removeListener(_onTickerModeChanged);
    _tickerMode = notifier..addListener(_onTickerModeChanged);
  }

  void _onInvalidate() {
    if (!mounted) return;
    if (_tickerMode?.value.enabled == false) {
      // Hidden subtree (for example a route below the top one): rebuild when
      // it becomes visible again, not now.
      _rebuildWhenUnmuted = true;
      return;
    }
    setState(() {});
  }

  void _onTickerModeChanged() {
    if (_rebuildWhenUnmuted && _tickerMode!.value.enabled && mounted) {
      _rebuildWhenUnmuted = false;
      setState(() {});
    }
  }

  @override
  void dispose() {
    _tickerMode?.removeListener(_onTickerModeChanged);
    _watcher?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _watcher!.track(() => widget.build(context, this));

  @override
  T watch<T>(NodeDef<T> def) {
    final node = container.nodeOf(def);
    final watcher = _watcher!;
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

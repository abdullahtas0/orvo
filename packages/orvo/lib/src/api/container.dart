/// The container: where the values of definitions live.
library;

import '../core/graph.dart';
import '../core/lifecycle.dart';
import '../core/observer.dart';
import '../core/scheduler.dart';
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
  }) : graph = Graph(
         scheduler: scheduler,
         observer: observer,
         describeValue: describeValue,
       ),
       _overrides = {for (final o in overrides) o.def: o};

  /// The graph holding this container's nodes.
  final Graph graph;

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
    final node = _create(def);
    _nodes[def] = node;
    return node;
  }

  Node<T> _create<T>(NodeDef<T> def) {
    final override = _overrides[def];
    final label = def.name;
    switch (def) {
      case StateDef<T>():
        final T initial = graph.untracked(
          () =>
              override != null ? override.create(this) as T : def.initial(this),
        );
        return graph.source<T>(
          initial,
          equals: def.equals,
          label: label,
          sensitive: def.sensitive,
        );
      case DerivedDef<T>():
        final compute = override != null
            ? (Ref ref) => override.create(ref) as T
            : def.compute;
        return graph.derived<T>(
          () => compute(this),
          equals: def.equals,
          label: label,
          sensitive: def.sensitive,
        );
    }
  }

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
    for (final node in _nodes.values) {
      node.dispose();
    }
    _nodes.clear();
  }
}

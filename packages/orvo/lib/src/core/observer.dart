/// Observation of a [Graph]: every creation, write, change, computation,
/// effect run, error and disposal, with the cause of each (ADR-0015).
///
/// DevTools and logging are built on this API. Values are summarized, not
/// exposed, unless the graph is configured otherwise (INV-51). Without an
/// observer the graph only pays a null check per hook (INV-50).
///
/// This library must not import Flutter (ADR-0004, INV-40).
library;

import 'graph.dart';

/// Receives every event of a graph. Calls are synchronous, in the order the
/// events happen. An observer must not read or write the graph.
abstract interface class GraphObserver {
  /// Called for every event.
  void onEvent(GraphEvent event);
}

/// Turns a node's value into the text carried by events.
typedef ValueDescriber = String Function(Object? value);

/// The default [ValueDescriber]: the value's type only, never its content
/// (INV-51).
String describeTypeOnly(Object? value) => '<${value.runtimeType}>';

/// Text used for values of nodes created with `sensitive: true`.
const String redactedValue = '<redacted>';

/// Identifies a node or effect in events without keeping it alive.
final class NodeRef {
  /// Creates a reference.
  const NodeRef(this.id, this.label, this.kind, {this.sensitive = false});

  /// Graph-unique id.
  final int id;

  /// The node's label.
  final String label;

  /// `source`, `derived`, `effect` or `watcher`.
  final String kind;

  /// Whether the node was created with `sensitive: true`. Observers must
  /// not reveal anything about its value, including error messages
  /// (INV-51).
  final bool sensitive;

  @override
  bool operator ==(Object other) => other is NodeRef && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => label;
}

/// Why a computation ran.
final class Cause {
  /// Creates a cause.
  const Cause({this.writeId, this.changedDependency});

  /// The write (see [SourceWritten.writeId]) whose propagation scheduled this
  /// computation, or null for a first computation.
  final int? writeId;

  /// The dependency whose change made this computation run, or null for a
  /// first computation.
  final NodeRef? changedDependency;

  /// A first computation, not caused by any change.
  static const Cause initial = Cause();

  @override
  String toString() => changedDependency == null
      ? 'initial'
      : '$changedDependency changed (write #$writeId)';
}

/// An event of a graph.
sealed class GraphEvent {
  const GraphEvent(this.node);

  /// The node or effect the event is about. Null for flush events.
  final NodeRef? node;
}

/// A node or effect was created.
final class NodeCreated extends GraphEvent {
  /// Creates the event.
  const NodeCreated(NodeRef super.node);
}

/// A source was written. The write may still be undone before anyone reads
/// it (ADR-0018); [NodeChanged] reports a committed change.
final class SourceWritten extends GraphEvent {
  /// Creates the event.
  const SourceWritten(
    NodeRef super.node,
    this.writeId,
    this.value, {
    this.causedBy,
    this.writer,
  });

  /// Increases with every write in the graph.
  final int writeId;

  /// Summary of the written value.
  final String value;

  /// The write that led to this one, or null: set when an effect makes this
  /// write, during its run or later in async work the run started. It is the
  /// write that scheduled that run ([EffectRan.cause]); null for a first run.
  final int? causedBy;

  /// The effect that made this write, or null for a write made directly.
  final NodeRef? writer;
}

/// A node's value changed and its version increased.
final class NodeChanged extends GraphEvent {
  /// Creates the event.
  const NodeChanged(NodeRef super.node, this.version, this.value, this.cause);

  /// The node's new version.
  final int version;

  /// Summary of the new value.
  final String value;

  /// Why the node changed.
  final Cause cause;
}

/// A derived node recomputed.
final class NodeComputed extends GraphEvent {
  /// Creates the event.
  const NodeComputed(
    NodeRef super.node,
    this.cause,
    this.changed,
    this.elapsed,
  );

  /// Why it recomputed.
  final Cause cause;

  /// Whether the result differed from the previous value.
  final bool changed;

  /// How long the computation took.
  final Duration elapsed;
}

/// An effect ran.
final class EffectRan extends GraphEvent {
  /// Creates the event.
  const EffectRan(NodeRef super.node, this.cause, this.elapsed);

  /// Why it ran.
  final Cause cause;

  /// How long the run took.
  final Duration elapsed;
}

/// What failed in a [ComputationFailed] event (ADR-0047).
enum FailureSource {
  /// A derived computation, an effect or a widget build threw.
  computation,

  /// A load of an async value failed: a `query`, an `asyncDerived`, a
  /// `stream`, or the first page of a `paged` list.
  load,

  /// Loading the next page of a `paged` list failed (`loadMore`).
  page,

  /// An action's body threw, and the error was returned to its caller.
  action,
}

/// A computation, an effect, an async load or an action failed.
///
/// For async work ([source] other than [FailureSource.computation]) the
/// node is the definition's value node. Runs that were cancelled or
/// replaced by a newer run are not reported (ADR-0047, INV-68).
///
/// ```dart
/// // Report every failure that will not be retried.
/// final class CrashReporter implements GraphObserver {
///   @override
///   void onEvent(GraphEvent event) {
///     if (event case ComputationFailed(:final error, :final stackTrace,
///         willRetry: false)) {
///       report(error, stackTrace);
///     }
///   }
/// }
/// ```
final class ComputationFailed extends GraphEvent {
  /// Creates the event.
  const ComputationFailed(
    NodeRef super.node,
    this.error,
    this.stackTrace, {
    this.source = FailureSource.computation,
    this.willRetry = false,
    this.retryCount = 0,
  });

  /// The thrown error.
  final Object error;

  /// Where it was thrown.
  final StackTrace stackTrace;

  /// What failed.
  final FailureSource source;

  /// Whether the failed load will be retried (a `query` or a `paged` list
  /// with a retry policy). The last attempt has false.
  final bool willRetry;

  /// How many retries ran before this attempt: 0 for the first attempt.
  final int retryCount;
}

/// A node or effect was disposed.
final class NodeDisposed extends GraphEvent {
  /// Creates the event.
  const NodeDisposed(NodeRef super.node);
}

/// A flush of pending effects started.
final class FlushStarted extends GraphEvent {
  /// Creates the event.
  const FlushStarted(this.pendingEffects) : super(null);

  /// Number of effects queued when the flush started.
  final int pendingEffects;
}

/// A flush of pending effects finished.
final class FlushFinished extends GraphEvent {
  /// Creates the event.
  const FlushFinished(this.effectsRun, this.passes) : super(null);

  /// Number of effect runs during the flush.
  final int effectsRun;

  /// Number of passes over the queue.
  final int passes;
}

/// A node or effect as seen by [GraphSnapshot]: its identity, freshness,
/// summarized value and edges. Taking a snapshot has no side effects: no
/// computation runs and no pending write is committed.
final class NodeSnapshot {
  /// Creates a snapshot entry.
  const NodeSnapshot({
    required this.node,
    required this.version,
    required this.state,
    required this.value,
    required this.dependencies,
    required this.dependents,
    this.error,
    this.runs = 0,
  });

  /// The node or effect.
  final NodeRef node;

  /// Committed version (0 for effects and watchers).
  final int version;

  /// `clean`, `check` (an indirect dependency changed), `dirty` (must
  /// recompute), `pending` (a source write not yet read) or `disposed`.
  final String state;

  /// Summary of the last known value, described like event values (INV-51).
  /// Null when the node has no value yet, and for effects and watchers.
  final String? value;

  /// Summary of the error of the last computation, if it failed.
  final String? error;

  /// The nodes this one read in its last run, in read order.
  final List<NodeRef> dependencies;

  /// The derived nodes, effects and watchers that currently depend on this
  /// node.
  final List<NodeRef> dependents;

  /// How many times it ran: computations of a derived node, runs of an
  /// effect, builds of a widget watcher. 0 for sources.
  final int runs;
}

/// The part of a graph reachable from some roots, with all edges.
final class GraphSnapshot {
  /// Creates a snapshot.
  const GraphSnapshot(this.nodes);

  /// Every reachable node and effect, ordered by id.
  final List<NodeSnapshot> nodes;
}

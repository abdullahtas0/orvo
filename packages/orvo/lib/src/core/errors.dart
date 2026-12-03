/// Errors raised by the orvo core.
///
/// Every runtime error carries a stable code (`OV0xx`) so it can be looked up
/// in the documentation (VISION.md principle 6).
library;

/// Base class for errors raised by orvo.
abstract base class OrvoError extends Error {
  /// Creates an error with a stable [code] and a human-readable [message].
  OrvoError(this.code, this.message);

  /// Stable error code, for example `OV001`.
  final String code;

  /// What went wrong and how to fix it.
  final String message;

  @override
  String toString() => '$code: $message';
}

/// A node depends on itself, directly or through other nodes (INV-04).
final class CycleError extends OrvoError {
  /// Creates a cycle error for the given [path] of node labels.
  CycleError(this.path)
    : super(
        'OV001',
        'Dependency cycle detected: ${path.join(' -> ')}. '
            'A derived node cannot read itself, directly or indirectly.',
      );

  /// Labels of the nodes forming the cycle; the first and last are the same.
  final List<String> path;
}

/// A disposed node was read or written (INV-20).
final class DisposedNodeError extends OrvoError {
  /// Creates an error for the node with the given [label].
  DisposedNodeError(this.label)
    : super('OV002', 'Node "$label" was used after it was disposed.');

  /// Label of the disposed node.
  final String label;
}

/// A source was written while a derived node was computing.
///
/// Derived computations must be pure; writing from inside one would make the
/// result depend on evaluation order.
final class WriteDuringComputeError extends OrvoError {
  /// Creates an error for writing [source] while [computing] was running.
  WriteDuringComputeError(this.source, this.computing)
    : super(
        'OV003',
        'Source "$source" was written while derived node "$computing" was '
            'computing. Derived computations must not write state; move the '
            'write to an effect or an action.',
      );

  /// Label of the source that was written.
  final String source;

  /// Label of the derived node that was computing.
  final String computing;
}

/// Effects kept triggering each other and the flush did not settle.
final class EffectLoopError extends OrvoError {
  /// Creates an error after [passes] flush passes.
  EffectLoopError(this.passes)
    : super(
        'OV004',
        'Effects did not settle after $passes passes. An effect is probably '
            'writing a value that triggers itself again.',
      );

  /// Number of flush passes performed before giving up.
  final int passes;
}

/// More than one effect failed in the same flush. Every error is kept
/// (INV-31).
final class EffectErrors extends OrvoError {
  /// Creates an aggregate of [errors], in the order the effects ran.
  EffectErrors(this.errors)
    : super(
        'OV005',
        '${errors.length} effects failed in the same flush:\n'
            '${[for (final (error, _) in errors) '  - $error'].join('\n')}',
      );

  /// Each error with its stack trace.
  final List<(Object, StackTrace)> errors;
}

/// A widget used orvo without an `OrvoScope` above it.
final class MissingScopeError extends OrvoError {
  /// Creates the error for the widget described by [widget].
  MissingScopeError(this.widget)
    : super(
        'OV007',
        'No OrvoScope found above $widget. Wrap your app in an OrvoScope:\n'
            '  runApp(const OrvoScope(child: MyApp()));',
      );

  /// Description of the widget that needed a scope.
  final String widget;
}

/// A nested `OrvoScope` set an option that belongs to the root scope.
///
/// A nested scope is a subtree scope of the one above (ADR-0031): it shares
/// the root's graph, observer and lifecycle, and only takes overrides. For a
/// separate, isolated container inside a scope, use
/// `OrvoScope.withContainer`.
final class NestedScopeError extends OrvoError {
  /// Creates the error for the scope described by [scope].
  NestedScopeError(this.scope)
    : super(
        'OV010',
        'A nested OrvoScope ($scope) sets an option of the root scope '
            '(observer, describeValue, name, retry or restorationId). A '
            'nested scope only takes overrides; set these on the root '
            'OrvoScope. For an isolated container in a subtree, use '
            'OrvoScope.withContainer.',
      );

  /// Description of the inner scope.
  final String scope;
}

/// Why an action call did not produce a result.
enum ActionCancelReason {
  /// Dropped: a run was already in progress (`Concurrency.drop`).
  dropped,

  /// Superseded by a newer call (`Concurrency.restart`).
  superseded,

  /// Replaced by a later call within the quiet period
  /// (`Concurrency.debounce`).
  debounced,

  /// The container was disposed.
  disposed,
}

/// An action call that did not run to a result; thrown by `runOrThrow`
/// only (`run` completes with null instead).
final class ActionCancelled extends OrvoError {
  /// Creates the error for [action] with [reason].
  ActionCancelled(this.action, this.reason)
    : super('OV008', 'Action "$action" did not complete: ${reason.name}.');

  /// The action's name.
  final String action;

  /// Why it did not complete.
  final ActionCancelReason reason;
}

/// An action was run inside a derived computation. Derived computations
/// must be pure; run actions from event handlers, effects or other actions.
final class ActionDuringComputeError extends OrvoError {
  /// Creates the error for running [action] while [computing] was running.
  ActionDuringComputeError(this.action, this.computing)
    : super(
        'OV009',
        'Action "$action" was run while derived node "$computing" was '
            'computing. Derived computations must not have side effects.',
      );

  /// The action's name.
  final String action;

  /// The derived node that was computing.
  final String computing;
}

/// A `persisted` state was used, but no store was given (ADR-0028).
final class MissingPersistStoreError extends OrvoError {
  /// Creates the error for the persisted state [key].
  MissingPersistStoreError(this.key)
    : super(
        'OV011',
        'The persisted state "$key" needs a store. Override persistStore '
            'when you create the container, for example:\n'
            '  OrvoScope(overrides: [persistStore.overrideWithValue(myStore)], '
            'child: MyApp())\n'
            'In tests, use MemoryPersistStore().',
      );

  /// The storage key of the persisted state.
  final String key;
}

/// A `persisted` state could not be restored or saved (ADR-0028). The
/// state keeps its initial (or current) value; stored data is not
/// overwritten until the value changes.
final class PersistError extends OrvoError {
  /// Creates the error for [key], caused by [cause].
  PersistError(this.key, this.cause, {required this.saving})
    : super(
        'OV012',
        'Could not ${saving ? 'save' : 'restore'} the persisted state '
            '"$key": $cause',
      );

  /// The storage key.
  final String key;

  /// What failed: the store, the codec or a migration.
  final Object cause;

  /// Whether saving failed (else restoring).
  final bool saving;
}

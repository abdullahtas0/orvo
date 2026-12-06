/// The outcome of `ref.attempt` (ADR-0037).
library;

import '../core/errors.dart' show ActionCancelReason;

/// How one call of an action ended, from `ref.attempt`:
///
/// ```dart
/// switch (await ref.attempt(endSession, id)) {
///   case ActionDone():
///     showSnack('Ended');
///   case ActionFailed(:final error):
///     showSnack('Failed: $error');
///   case ActionSkipped():
///     break; // a dropped double tap, a superseded or debounced call
/// }
/// ```
///
/// A skipped call did not run. If the UI changed before the call (an
/// optimistic switch), roll it back on [ActionSkipped] as on
/// [ActionFailed]: `case ActionFailed() || ActionSkipped():`.
sealed class ActionResult<T> {
  const ActionResult();
}

/// The call ran and completed with [value].
final class ActionDone<T> extends ActionResult<T> {
  /// Creates the result.
  const ActionDone(this.value);

  /// What the action returned.
  final T value;

  @override
  bool operator ==(Object other) =>
      other is ActionDone<T> && other.value == value;

  @override
  int get hashCode => Object.hash(ActionDone<T>, value);

  @override
  String toString() => 'ActionDone<$T>($value)';
}

/// The call ran and failed with [error]. The error is in the action's state
/// too.
final class ActionFailed<T> extends ActionResult<T> {
  /// Creates the result.
  const ActionFailed(this.error, this.stackTrace);

  /// What the action threw.
  final Object error;

  /// Where it was thrown.
  final StackTrace stackTrace;

  @override
  String toString() => 'ActionFailed<$T>($error)';
}

/// The call did not run, or its result was dropped: see [reason].
final class ActionSkipped<T> extends ActionResult<T> {
  /// Creates the result.
  const ActionSkipped(this.reason);

  /// Why: dropped (`Concurrency.drop`), superseded (`Concurrency.restart`),
  /// debounced, or the container was disposed.
  final ActionCancelReason reason;

  @override
  bool operator ==(Object other) =>
      other is ActionSkipped<T> && other.reason == reason;

  @override
  int get hashCode => Object.hash(ActionSkipped<T>, reason);

  @override
  String toString() => 'ActionSkipped<$T>(${reason.name})';
}

/// App lifecycle, normalized across platforms (ADR-0012, ADR-0017).
///
/// Flutter reports five raw states whose meaning differs per platform:
/// `paused` and `detached` never arrive on desktop, and on the web only when
/// the last view of a multi-view app is removed (docs/PLATFORMS.md §1). This
/// library reduces them to three facts that hold on every platform:
/// visible or hidden, focused or not, suspended or not.
///
/// The current state is a node in the graph, so derived nodes and effects can
/// depend on it. Hooks run synchronously, in registration order, on each
/// transition (INV-23); hidden hooks are where data is saved, because hiding
/// is the last reliable signal on every platform (INV-24).
///
/// This library must not import Flutter (ADR-0004, INV-40). The Flutter
/// binding lives in `lib/src/flutter/lifecycle_binding.dart`.
library;

import 'package:meta/meta.dart';

import 'errors.dart';
import 'graph.dart';

/// The raw lifecycle states, mirroring Flutter's `AppLifecycleState` without
/// depending on Flutter.
enum RawLifecycleState {
  /// Running without a view (initial state, or all views removed).
  detached,

  /// Visible and focused.
  resumed,

  /// Visible, without input focus.
  inactive,

  /// Not visible.
  hidden,

  /// Not visible and not responding; only on Android and iOS, or after the
  /// last web view is removed.
  paused,
}

/// The normalized lifecycle state.
final class AppLifecycle {
  /// Creates a state.
  const AppLifecycle({
    required this.visible,
    required this.focused,
    required this.suspended,
    this.detached = false,
  });

  /// Maps a raw state to the normalized one.
  factory AppLifecycle.fromRaw(RawLifecycleState raw) => switch (raw) {
    RawLifecycleState.resumed => running,
    RawLifecycleState.inactive => const AppLifecycle(
      visible: true,
      focused: false,
      suspended: false,
    ),
    RawLifecycleState.hidden => const AppLifecycle(
      visible: false,
      focused: false,
      suspended: false,
    ),
    RawLifecycleState.paused => const AppLifecycle(
      visible: false,
      focused: false,
      suspended: true,
    ),
    RawLifecycleState.detached => const AppLifecycle(
      visible: false,
      focused: false,
      suspended: true,
      detached: true,
    ),
  };

  /// Visible and focused.
  static const AppLifecycle running = AppLifecycle(
    visible: true,
    focused: true,
    suspended: false,
  );

  /// At least one view is visible.
  final bool visible;

  /// The app has input focus.
  final bool focused;

  /// The app is not running user-visible work and may be killed at any time.
  final bool suspended;

  /// The app has no view at all.
  final bool detached;

  @override
  bool operator ==(Object other) =>
      other is AppLifecycle &&
      other.visible == visible &&
      other.focused == focused &&
      other.suspended == suspended &&
      other.detached == detached;

  @override
  int get hashCode => Object.hash(visible, focused, suspended, detached);

  @override
  String toString() =>
      'AppLifecycle(visible: $visible, focused: $focused, '
      'suspended: $suspended${detached ? ', detached' : ''})';
}

/// A transition a hook can be registered for.
enum LifecycleTransition {
  /// Visible to hidden. Save data here (INV-24).
  hidden,

  /// Hidden to visible.
  visible,

  /// Not suspended to suspended.
  suspended,

  /// Suspended to not suspended.
  resumedFromSuspension,
}

/// A registered hook; call [cancel] to remove it.
final class LifecycleHook {
  LifecycleHook._(this._controller, this.transition, this._callback);

  final LifecycleController _controller;

  /// The transition this hook runs on.
  final LifecycleTransition transition;
  final void Function() _callback;

  /// Removes the hook. It will not run again.
  void cancel() => _controller._hooks.remove(this);
}

/// Several lifecycle hooks failed during one transition. All of them ran;
/// every error is kept (INV-31).
final class LifecycleHookErrors extends OrvoError {
  /// Creates the aggregate.
  LifecycleHookErrors(this.transitions, this.errors)
    : super(
        'OV006',
        '${errors.length} lifecycle hooks failed on '
            '${transitions.map((t) => t.name).join(', ')}:\n'
            '${[for (final (error, _) in errors) '  - $error'].join('\n')}',
      );

  /// The transitions being handled.
  final List<LifecycleTransition> transitions;

  /// Each error with its stack trace.
  final List<(Object, StackTrace)> errors;
}

/// Holds the normalized lifecycle state as a graph node and runs hooks on
/// transitions.
final class LifecycleController {
  /// Creates a controller whose state starts at [initial]. Internal: every
  /// container has one (`OrvoContainer.lifecycle`).
  @internal
  LifecycleController(
    Graph graph, {
    AppLifecycle initial = AppLifecycle.running,
  }) : state = graph.source(initial, label: 'appLifecycle');

  /// The current state as a graph node. Internal: watch `appLifecycle`
  /// instead.
  @internal
  final SourceNode<AppLifecycle> state;

  final List<LifecycleHook> _hooks = [];

  /// Registers [callback] to run synchronously on [transition]. Hooks run in
  /// registration order (INV-23).
  LifecycleHook on(LifecycleTransition transition, void Function() callback) {
    final hook = LifecycleHook._(this, transition, callback);
    _hooks.add(hook);
    return hook;
  }

  /// Handles a raw state reported by the platform.
  void handle(RawLifecycleState raw) => apply(AppLifecycle.fromRaw(raw));

  /// Moves to [next]: updates [state], then runs the hooks of every
  /// transition between the previous state and [next].
  ///
  /// The order of transitions is fixed: suspension changes are reported
  /// around visibility changes the way they happen (hide, then suspend;
  /// resume, then show).
  void apply(AppLifecycle next) {
    final previous = state.peek();
    if (previous == next) return;
    state.value = next;

    final transitions = <LifecycleTransition>[
      if (previous.visible && !next.visible) LifecycleTransition.hidden,
      if (!previous.suspended && next.suspended) LifecycleTransition.suspended,
      if (previous.suspended && !next.suspended)
        LifecycleTransition.resumedFromSuspension,
      if (!previous.visible && next.visible) LifecycleTransition.visible,
    ];
    // Every hook of every transition runs, even if an earlier one failed;
    // errors are thrown afterwards (INV-31).
    final errors = <(Object, StackTrace)>[];
    for (final transition in transitions) {
      _run(transition, errors);
    }
    if (errors.length == 1) {
      Error.throwWithStackTrace(errors.single.$1, errors.single.$2);
    }
    if (errors.isNotEmpty) throw LifecycleHookErrors(transitions, errors);
  }

  void _run(LifecycleTransition transition, List<(Object, StackTrace)> errors) {
    for (final hook in List<LifecycleHook>.of(_hooks)) {
      if (hook.transition != transition || !_hooks.contains(hook)) continue;
      // One failing hook (for example one store that cannot save) must not
      // stop the others from saving.
      try {
        hook._callback();
      } on Object catch (error, stack) {
        errors.add((error, stack));
      }
    }
  }
}

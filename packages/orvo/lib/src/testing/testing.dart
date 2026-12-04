/// Test helpers for code that uses orvo (Phase 0.x P5).
///
/// No test framework dependency: works with package:test, flutter_test or
/// anything else, on the VM and on the web (dart2js, dart2wasm). This is
/// deliberate: flutter_riverpod depends on flutter_test at runtime and loses
/// web support because of it.
library;

import 'dart:async';

import '../api/container.dart';
import '../api/defs.dart';
import '../core/lifecycle.dart';
import '../core/observer.dart';
import '../core/scheduler.dart';

/// A clock you move by hand. Pass [now] as an [OrvoContainer] clock.
final class FakeClock {
  /// Starts at [start] (2000-01-01 UTC by default).
  FakeClock([DateTime? start]) : _now = start ?? DateTime.utc(2000);

  DateTime _now;

  /// The current fake time.
  DateTime now() => _now;

  /// Moves the clock forward by [duration].
  void advance(Duration duration) => _now = _now.add(duration);
}

/// Creates a container for tests: synchronous effects (results are visible
/// right after a write), an optional [clock], [overrides], [observer] and
/// [retry] policy for queries (`RetryPolicy.none` to fail at once).
OrvoContainer testContainer({
  List<Override> overrides = const [],
  FakeClock? clock,
  GraphObserver? observer,
  FlushScheduler scheduler = const SyncScheduler(),
  RetryPolicy? retry,
  QueryDefaults queryDefaults = const QueryDefaults(),
}) => OrvoContainer(
  overrides: overrides,
  clock: clock?.now,
  observer: observer,
  scheduler: scheduler,
  retry: retry,
  queryDefaults: queryDefaults,
);

/// Lets pending microtasks and zero-delay timers run, [rounds] times. Use it
/// after starting async work (asyncDerived, actions) to let it finish when
/// it only awaits other already-completing futures.
Future<void> settle({int rounds = 10}) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Records every value [def] takes in [container], starting with the
/// current one. Call [ValueRecording.stop] when done.
ValueRecording<T> record<T>(OrvoContainer container, NodeDef<T> def) {
  final values = <T>[];
  final stop = container.listen<T>(
    def,
    (_, next) => values.add(next),
    fireImmediately: true,
  );
  return ValueRecording<T>._(values, stop);
}

/// The values recorded by [record].
final class ValueRecording<T> {
  ValueRecording._(this._values, this._stop);

  final List<T> _values;
  final void Function() _stop;

  /// Every value so far, oldest first.
  List<T> get values => List.unmodifiable(_values);

  /// Stops recording.
  void stop() => _stop();
}

/// Records graph events, for assertions on causes (why something ran).
final class EventRecorder implements GraphObserver {
  /// Every event so far.
  final List<GraphEvent> events = [];

  @override
  void onEvent(GraphEvent event) => events.add(event);

  /// Events of type [E].
  List<E> of<E extends GraphEvent>() => events.whereType<E>().toList();

  /// Forgets the events recorded so far.
  void clear() => events.clear();
}

/// The lifecycle event sequences each platform delivers, after Flutter
/// synthesizes intermediate states (docs/PLATFORMS.md §1). Feed them to
/// [simulateLifecycle] to test platform behavior without a device.
abstract final class LifecycleScript {
  /// Android or iOS: the app goes to the background.
  static const List<RawLifecycleState> mobileToBackground = [
    RawLifecycleState.inactive,
    RawLifecycleState.hidden,
    RawLifecycleState.paused,
  ];

  /// Android or iOS: the app comes back from the background.
  static const List<RawLifecycleState> mobileToForeground = [
    RawLifecycleState.hidden,
    RawLifecycleState.inactive,
    RawLifecycleState.resumed,
  ];

  /// Web: the tab is hidden (also what happens before a tab is closed).
  static const List<RawLifecycleState> webTabHidden = [
    RawLifecycleState.inactive,
    RawLifecycleState.hidden,
  ];

  /// Web: the tab is shown again.
  static const List<RawLifecycleState> webTabShown = [
    RawLifecycleState.inactive,
    RawLifecycleState.resumed,
  ];

  /// macOS, Windows or Linux: the window is minimized.
  static const List<RawLifecycleState> desktopMinimized = [
    RawLifecycleState.inactive,
    RawLifecycleState.hidden,
  ];

  /// macOS, Windows or Linux: the window is restored.
  static const List<RawLifecycleState> desktopRestored = [
    RawLifecycleState.inactive,
    RawLifecycleState.resumed,
  ];
}

/// Delivers [states] to [container]'s lifecycle in order, as the platform
/// would.
void simulateLifecycle(
  OrvoContainer container,
  List<RawLifecycleState> states,
) {
  for (final state in states) {
    container.lifecycle.handle(state);
  }
}

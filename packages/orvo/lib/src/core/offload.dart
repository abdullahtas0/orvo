/// Running heavy, pure computations away from the UI thread (ADR-0016).
///
/// This library must not import Flutter or dart:isolate (INV-40, INV-41).
/// The implementations live in `lib/src/platform/` and are chosen by
/// conditional import: an isolate on native platforms, the main thread on
/// the web (JS and Wasm), where isolates do not exist.
library;

import 'dart:async';

/// Runs computations off the main thread where the platform allows it.
abstract interface class Offloader {
  /// Whether [run] really executes in parallel (native) or on the main
  /// thread (web).
  bool get isParallel;

  /// Runs [computation] and returns its result.
  ///
  /// [computation] must be a top-level or static function, or a closure that
  /// only captures values that can be sent between isolates; capturing
  /// anything else fails on native platforms. State is never shared: the
  /// graph stays on the main isolate (ADR-0016).
  Future<R> run<R>(FutureOr<R> Function() computation, {String? debugLabel});
}

/// Called when a computation that was meant to be offloaded ran on the main
/// thread (on the web), with how long it blocked it.
typedef MainThreadFallbackCallback = void Function(
  String? debugLabel,
  Duration elapsed,
);

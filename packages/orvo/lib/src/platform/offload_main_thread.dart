/// The web [Offloader]: runs on the main thread, because dart2js and
/// dart2wasm have no isolates (docs/PLATFORMS.md §3).
library;

import 'dart:async';

import '../core/offload.dart';

/// Creates the platform's offloader.
Offloader createOffloader({MainThreadFallbackCallback? onMainThreadFallback}) =>
    MainThreadOffloader(onMainThreadFallback: onMainThreadFallback);

/// Runs computations on the main thread and reports how long they took, so
/// heavy work on the web is visible (ADR-0016).
final class MainThreadOffloader implements Offloader {
  /// Creates the offloader.
  MainThreadOffloader({this.onMainThreadFallback});

  /// Receives the duration of every computation.
  final MainThreadFallbackCallback? onMainThreadFallback;

  @override
  bool get isParallel => false;

  @override
  Future<R> run<R>(
    FutureOr<R> Function() computation, {
    String? debugLabel,
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      return await computation();
    } finally {
      onMainThreadFallback?.call(debugLabel, stopwatch.elapsed);
    }
  }
}

/// The native [Offloader]: runs computations in a short-lived isolate.
library;

import 'dart:async';
import 'dart:isolate';

import '../core/offload.dart';

/// Creates the platform's offloader.
Offloader createOffloader({MainThreadFallbackCallback? onMainThreadFallback}) =>
    const IsolateOffloader();

/// Runs each computation with `Isolate.run`.
final class IsolateOffloader implements Offloader {
  /// Creates the offloader.
  const IsolateOffloader();

  @override
  bool get isParallel => true;

  @override
  Future<R> run<R>(FutureOr<R> Function() computation, {String? debugLabel}) =>
      Isolate.run(computation, debugName: debugLabel);
}

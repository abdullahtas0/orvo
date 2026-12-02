/// When a [Graph]'s pending effects run.
///
/// Reads are never deferred: reading a node always returns its current value
/// (pull). A scheduler only decides when effects run after writes (ADR-0007).
///
/// This library must not import Flutter (ADR-0004, INV-40). The Flutter,
/// frame-aware implementation lives in `lib/src/flutter/`.
library;

import 'dart:async';

import 'graph.dart' show Graph;

/// Decides when a graph runs its pending effects.
abstract interface class FlushScheduler {
  /// Arranges for [flush] to be called. The graph calls this at most once
  /// until [flush] has started, so implementations do not need to dedupe.
  void schedule(void Function() flush);
}

/// Runs effects immediately, at the end of the write or batch that triggered
/// them. Errors from effects are thrown to the writer. The default; useful in
/// tests and in pure Dart code.
final class SyncScheduler implements FlushScheduler {
  /// Creates a synchronous scheduler.
  const SyncScheduler();

  @override
  void schedule(void Function() flush) => flush();
}

/// Runs effects in a microtask, so all writes made in the same synchronous
/// turn are flushed together (INV-11). Errors from effects go to the current
/// zone.
final class MicrotaskScheduler implements FlushScheduler {
  /// Creates a microtask scheduler.
  const MicrotaskScheduler();

  @override
  void schedule(void Function() flush) => scheduleMicrotask(flush);
}

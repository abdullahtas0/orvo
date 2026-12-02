/// A [FlushScheduler] that respects Flutter's frame phases (ADR-0007).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../core/scheduler.dart';

/// Runs a graph's effects at a point in the frame where they may safely
/// change widget state.
///
/// - During build, layout or paint (`SchedulerPhase.persistentCallbacks`),
///   effects are deferred to a post-frame callback. A write made while
///   building therefore never calls `setState` during the build (INV-10);
///   it takes effect in the next frame.
/// - In every other phase, effects run in a microtask, so all writes of one
///   synchronous turn are flushed together (INV-11).
///
/// Errors thrown by effects are reported through [FlutterError.reportError]
/// instead of escaping into the zone, and never stop later flushes (INV-12,
/// INV-13).
final class FrameAwareScheduler implements FlushScheduler {
  /// Creates a scheduler bound to `binding`, or to
  /// [SchedulerBinding.instance] when omitted.
  FrameAwareScheduler({this._binding});

  final SchedulerBinding? _binding;

  SchedulerBinding get _scheduler => _binding ?? SchedulerBinding.instance;

  @override
  void schedule(void Function() flush) {
    final scheduler = _scheduler;
    if (scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      scheduler.addPostFrameCallback(
        (_) => _run(flush),
        debugLabel: 'orvo.flush',
      );
    } else {
      scheduleMicrotask(() => _run(flush));
    }
  }

  static void _run(void Function() flush) {
    try {
      flush();
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'orvo',
          context: ErrorDescription('while running orvo effects'),
        ),
      );
    }
  }
}

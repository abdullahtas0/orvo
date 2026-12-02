/// Optimistic updates of server data (ADR-0027).
library;

import 'container.dart';
import 'defs.dart';

/// Shows a change to server data before the server confirms it (ADR-0027).
extension OptimisticUpdate on Ref {
  /// Shows [update] applied to [target]'s data at once, and runs
  /// [request].
  ///
  /// ```dart
  /// final complete = action((ref, int id) => ref.optimistic(
  ///   todos,
  ///   (list) => [for (final t in list) t.id == id ? t.done() : t],
  ///   () => ref.read(todoApi).complete(id),
  /// ));
  /// ```
  ///
  /// - The change is a layer on top of the data from the server: data that
  ///   arrives while the request runs is shown with the change on top, and
  ///   other optimistic changes keep theirs.
  /// - If [request] fails, only this change is undone, and the returned
  ///   future fails with the error (in an action, the error lands in the
  ///   action's state).
  /// - If it succeeds, [target] is invalidated and reloads if it is
  ///   watched. The change stays until that reload's data arrives, so the
  ///   old value never flashes back. Nothing watching: it goes at once.
  /// - While [target] has no data yet, the change waits and applies when
  ///   data arrives.
  Future<R> optimistic<T, R>(
    AsyncDerivedDef<T> target,
    T Function(T current) update,
    Future<R> Function() request,
  ) => optimisticOf(container, target, update, request);
}

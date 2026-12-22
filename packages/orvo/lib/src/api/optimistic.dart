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
  /// - With [reload] false, a success makes the change part of the data
  ///   instead, and nothing reloads (ADR-0048): for a request that answers
  ///   with the changed object, or a `paged` list whose reload would drop
  ///   its loaded pages. A load in flight then shows the change too. Put
  ///   the server's answer in with [QueryData.setData].
  /// - While [target] has no data yet, the change waits and applies when
  ///   data arrives.
  Future<R> optimistic<T, R>(
    AsyncDerivedDef<T> target,
    T Function(T current) update,
    Future<R> Function() request, {
    bool reload = true,
  }) => optimisticOf(container, target, update, request, reload: reload);

  /// Like [optimistic], for several targets at once (ADR-0034): one
  /// request, every change shown at once, undone together if it fails and
  /// settled together if it succeeds.
  ///
  /// ```dart
  /// final like = action((ref, int id) => ref.optimisticAll(
  ///   [
  ///     story(id).change((s) => s.liked()),
  ///     feed.change((page) => page.withItems(
  ///       (items) => [for (final s in items) s.id == id ? s.liked() : s],
  ///     )),
  ///     likeCount.change((n) => n + 1),
  ///   ],
  ///   () => ref.read(api).like(id),
  /// ));
  /// ```
  ///
  /// `family.changeEach(update)` changes every member of a family that has
  /// a node when the transaction starts (each key's data, wherever it is
  /// shown). Each change follows the rules of [optimistic], including that
  /// it may be applied twice.
  ///
  /// [reload] works as in [optimistic], for every target.
  Future<R> optimisticAll<R>(
    List<OptimisticChange<Object?>> changes,
    Future<R> Function() request, {
    bool reload = true,
  }) => optimisticAllOf(container, changes, request, reload: reload);
}

/// Writes data a request already returned into an async definition, without
/// loading it again (ADR-0048).
extension QueryData on Ref {
  /// Replaces [def]'s data with [update] applied to it, without a load.
  /// Returns whether it applied.
  ///
  /// ```dart
  /// final markRead = action((ref, int id) async {
  ///   final row = await ref.read(api).markRead(id);
  ///   ref.setData(inbox, (list) => list.withItems(
  ///     (rows) => [for (final r in rows) r.id == id ? row : r],
  ///   ));
  /// });
  /// ```
  ///
  /// - With data, the new data counts as just loaded: a `query` is fresh
  ///   for its `staleTime` again. Nothing reloads, so a `paged` list keeps
  ///   its loaded pages.
  /// - While a load (or a page load) is in flight, its result may predate
  ///   the write: the change is applied on top of that result too, and
  ///   goes when data from a load started after this call arrives.
  /// - After an error, the kept data is updated and the value stays an
  ///   `AsyncError`.
  /// - Without data (the first load, a first-load error), or when [def]
  ///   has never been read, nothing happens and it returns false; nothing
  ///   is created.
  /// - Like any write, it throws in a `derived` computation.
  bool setData<T>(AsyncDerivedDef<T> def, T Function(T current) update) =>
      setDataOf(container, def, update);
}

/// Changes for [OptimisticUpdate.optimisticAll] (ADR-0034).
extension OptimisticTarget<T> on AsyncDerivedDef<T> {
  /// [update] applied to this definition's data in a transaction.
  OptimisticChange<T> change(T Function(T current) update) =>
      OptimisticChange.of(this, update);
}

/// Changes to every member of a family, for
/// [OptimisticUpdate.optimisticAll] (ADR-0034).
extension OptimisticFamily<K, T> on Family<K, AsyncDerivedDef<T>> {
  /// [update] applied to the data of every member that has a node.
  OptimisticChange<T> changeEach(T Function(T current) update) =>
      OptimisticChange.each(
        this as Family<Object?, AsyncDerivedDef<T>>,
        update,
      );
}

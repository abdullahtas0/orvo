/// The state of an asynchronous value (ADR-0008).
library;

import 'dart:async';

/// The state of an asynchronous value: idle, loading, data or error.
///
/// Loading and error keep the last data, so a refresh never blanks the UI
/// (INV-30). Use pattern matching:
///
/// ```dart
/// switch (ref.watch(user)) {
///   AsyncData(:final value) => Text(value.name),
///   AsyncError(:final error) => Text('$error'),
///   AsyncLoading() || AsyncIdle() => const Spinner(),
/// }
/// ```
sealed class AsyncValue<T> {
  const AsyncValue();

  /// The latest data: this value's own data, or the data kept by a loading
  /// or error state; null if there never was any.
  T? get valueOrNull;

  /// Whether some data is available ([valueOrNull] is meaningful).
  bool get hasValue;

  /// The latest data, as [valueOrNull], when [hasValue]; throws a
  /// [StateError] otherwise. Unlike `valueOrNull!`, it is right for a
  /// nullable [T], and in a pattern after `hasValue: true` it never throws:
  /// `AsyncValue(hasValue: true, :final requireValue)` matches data, and
  /// loading or an error that kept data. Match `AsyncError()` before it
  /// if a failed reload should show its error rather than the old data.
  T get requireValue {
    if (!hasValue) {
      throw StateError('$runtimeType has no value');
    }
    return valueOrNull as T;
  }

  /// Whether work is in progress.
  bool get isLoading => this is AsyncLoading<T>;

  /// Whether work is in progress while earlier data is still available.
  bool get isRefreshing => this is AsyncLoading<T> && hasValue;

  /// The error, if this is an error state.
  Object? get error => null;
}

/// Not started yet (for work that runs on demand).
final class AsyncIdle<T> extends AsyncValue<T> {
  /// Creates the idle state.
  const AsyncIdle();

  @override
  T? get valueOrNull => null;

  @override
  bool get hasValue => false;

  @override
  bool operator ==(Object other) => other is AsyncIdle<T>;

  @override
  int get hashCode => (AsyncIdle<T>).hashCode;

  @override
  String toString() => 'AsyncIdle<$T>()';
}

/// Work in progress; [previous] is the last data, if any.
///
/// To keep showing data while it reloads (a background refetch when the
/// app comes back), match "has a value" before loading. An error that kept
/// data has a value too: match `AsyncError` first if a failed reload should
/// show its error.
///
/// ```dart
/// switch (ref.watch(bookings)) {
///   AsyncError(:final error) => ErrorPanel(error),
///   AsyncValue(hasValue: true, :final requireValue) => BookingList(requireValue),
///   _ => const Spinner(),
/// }
/// ```
///
/// [refetch] tells a reload of the same inputs (keep the old data on
/// screen) from a load for new inputs (the old data belongs to something
/// else, for example another filter).
final class AsyncLoading<T> extends AsyncValue<T> {
  /// Creates a loading state.
  const AsyncLoading({
    this.previous,
    this.lastError,
    this.retryCount = 0,
    this.refetch = false,
  });

  /// The last data, kept while loading (INV-30).
  final AsyncData<T>? previous;

  /// Whether this load reloads the same inputs (ADR-0041): started by a
  /// refresh, an invalidation, a refetch trigger (visible, reconnect,
  /// watched again), polling or a retry, with earlier data. False for the
  /// first load and when something the work watched changed: then
  /// [previous] is data for the old inputs.
  final bool refetch;

  /// While a `query` is retrying: the error of the last failed attempt.
  final Object? lastError;

  /// While a `query` is retrying: how many retries have been scheduled.
  final int retryCount;

  @override
  T? get valueOrNull => previous?.value;

  @override
  bool get hasValue => previous != null;

  @override
  bool operator ==(Object other) =>
      other is AsyncLoading<T> &&
      other.previous == previous &&
      other.lastError == lastError &&
      other.retryCount == retryCount &&
      other.refetch == refetch;

  @override
  int get hashCode =>
      Object.hash(AsyncLoading<T>, previous, lastError, retryCount, refetch);

  @override
  String toString() => retryCount == 0
      ? 'AsyncLoading<$T>(previous: $previous${refetch ? ', refetch' : ''})'
      : 'AsyncLoading<$T>(previous: $previous, retry $retryCount after '
            '$lastError)';
}

/// Data is available.
final class AsyncData<T> extends AsyncValue<T> {
  /// Creates a data state.
  const AsyncData(this.value, {required this.updatedAt});

  /// The data.
  final T value;

  /// When the data arrived. Not part of equality.
  final DateTime updatedAt;

  @override
  T get valueOrNull => value;

  @override
  bool get hasValue => true;

  @override
  bool operator ==(Object other) =>
      other is AsyncData<T> && other.value == value;

  @override
  int get hashCode => Object.hash(AsyncData<T>, value);

  @override
  String toString() => 'AsyncData<$T>($value)';
}

/// The work failed; [previous] is the last data, if any.
final class AsyncError<T> extends AsyncValue<T> {
  /// Creates an error state.
  const AsyncError(
    this.error,
    this.stackTrace, {
    this.previous,
    this.refetch = false,
  });

  @override
  final Object error;

  /// Where the error was thrown. Not part of equality.
  final StackTrace stackTrace;

  /// The last data, kept after the error (INV-30), unless the definition
  /// was made with `keepPrevious: false` and what it watched changed
  /// (ADR-0049).
  final AsyncData<T>? previous;

  /// Whether the failed run reloaded the same inputs: a refresh, an
  /// invalidation, a refetch trigger. False when it failed after something
  /// it watched changed, so [previous] may belong to other inputs (another
  /// account, another id). See `AsyncLoading.refetch` (ADR-0049).
  final bool refetch;

  @override
  T? get valueOrNull => previous?.value;

  @override
  bool get hasValue => previous != null;

  @override
  bool operator ==(Object other) =>
      other is AsyncError<T> &&
      other.error == error &&
      other.previous == previous &&
      other.refetch == refetch;

  @override
  int get hashCode => Object.hash(AsyncError<T>, error, previous, refetch);

  @override
  String toString() =>
      'AsyncError<$T>($error, previous: $previous'
      '${refetch ? ', refetch' : ''})';
}

/// Tells running work that its result is no longer wanted (ADR-0010).
///
/// Dart futures cannot be stopped from outside. Results of superseded runs
/// are always ignored (INV-22); a [CancelSignal] lets work that supports it
/// (an HTTP request with an abort hook, a loop that checks
/// [isCancelled]) actually stop.
final class CancelSignal {
  final Completer<void> _cancelled = Completer<void>();
  final List<void Function()> _callbacks = [];

  /// Whether cancellation has been requested.
  bool get isCancelled => _cancelled.isCompleted;

  /// Completes when cancellation is requested.
  Future<void> get whenCancelled => _cancelled.future;

  /// Calls [callback] when cancellation is requested (now, if it already
  /// was).
  void onCancel(void Function() callback) {
    if (isCancelled) {
      callback();
    } else {
      _callbacks.add(callback);
    }
  }

  /// Requests cancellation. Further calls do nothing.
  void cancel() {
    if (isCancelled) return;
    _cancelled.complete();
    final callbacks = List.of(_callbacks);
    _callbacks.clear();
    for (final callback in callbacks) {
      callback();
    }
  }
}

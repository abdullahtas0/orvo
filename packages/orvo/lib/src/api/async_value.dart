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
final class AsyncLoading<T> extends AsyncValue<T> {
  /// Creates a loading state.
  const AsyncLoading({this.previous, this.lastError, this.retryCount = 0});

  /// The last data, kept while loading (INV-30).
  final AsyncData<T>? previous;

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
      other.retryCount == retryCount;

  @override
  int get hashCode =>
      Object.hash(AsyncLoading<T>, previous, lastError, retryCount);

  @override
  String toString() => retryCount == 0
      ? 'AsyncLoading<$T>(previous: $previous)'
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
  const AsyncError(this.error, this.stackTrace, {this.previous});

  @override
  final Object error;

  /// Where the error was thrown. Not part of equality.
  final StackTrace stackTrace;

  /// The last data, kept after the error (INV-30).
  final AsyncData<T>? previous;

  @override
  T? get valueOrNull => previous?.value;

  @override
  bool get hasValue => previous != null;

  @override
  bool operator ==(Object other) =>
      other is AsyncError<T> &&
      other.error == error &&
      other.previous == previous;

  @override
  int get hashCode => Object.hash(AsyncError<T>, error, previous);

  @override
  String toString() => 'AsyncError<$T>($error, previous: $previous)';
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

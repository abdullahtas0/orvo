/// Server data for orvo (ADR-0023): `query` with freshness, cache time,
/// refetch on watch, on app visible and on reconnect, polling, retry, and
/// invalidation.
///
/// ```dart
/// import 'package:orvo/orvo.dart';
/// import 'package:orvo/query.dart';
///
/// final todos = query(
///   (ref) => api.todos(cancel: ref.cancelSignal),
///   staleTime: const Duration(minutes: 1),
/// );
/// ```
library;

export 'src/api/container.dart' show OptimisticChange, QueryInvalidation;
export 'src/api/defs.dart' show QueryDefaults, RetryPolicy, online, query;
export 'src/api/optimistic.dart'
    show OptimisticFamily, OptimisticTarget, OptimisticUpdate, QueryData;

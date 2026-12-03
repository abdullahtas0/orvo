/// The restoration bucket as a store for restorable states (ADR-0029).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../api/persist.dart';

/// Android advises keeping saved instance state under 50 KB.
const int restorationBudgetBytes = 50 * 1024;

/// A [PersistStore] over a [RestorationBucket]. Writes go to the bucket at
/// once; Flutter sends the bucket to the engine at the end of the frame.
final class BucketStore implements PersistStore {
  /// A store writing to [bucket].
  BucketStore(this.bucket);

  /// The scope's child bucket.
  final RestorationBucket bucket;

  /// Set when the scope lets go of [bucket]: later writes are dropped.
  bool closed = false;

  @override
  String? read(String key) => closed ? null : bucket.read<String>(key);

  @override
  Future<void> write(String key, String value) {
    if (closed) return Future.value();
    if (kDebugMode && value.length > restorationBudgetBytes) {
      debugPrint(
        'orvo: the restorable state "$key" stores ${value.length} characters '
        '(over 50 KB). Android may drop restoration data that large: '
        'restore an id or a page, and keep the data in persisted '
        '(ADR-0029).',
      );
    }
    bucket.write<String>(key, value);
    return Future.value();
  }
}

/// Persisted state: `persisted`, codecs, stores, schema versions and
/// migrations (ADR-0028), and the offline queue (ADR-0030).
///
/// ```dart
/// import 'package:orvo/persist.dart';
/// ```
library;

export 'src/api/offline.dart'
    show
        OfflineQueue,
        OfflineQueueing,
        PendingCall,
        QueueStatus,
        QueueableAction,
        QueuedAction,
        offlineQueue;
export 'src/api/persist.dart'
    show
        DeletablePersistStore,
        MemoryPersistStore,
        PersistCodec,
        PersistStore,
        PreloadedPersistStore,
        persistStore,
        persisted;
export 'src/core/errors.dart' show MissingPersistStoreError, PersistError;

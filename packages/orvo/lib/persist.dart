/// Persisted state: `persisted`, codecs, stores, schema versions and
/// migrations (ADR-0028).
///
/// ```dart
/// import 'package:orvo/persist.dart';
/// ```
library;

export 'src/api/persist.dart'
    show
        MemoryPersistStore,
        PersistCodec,
        PersistStore,
        persistStore,
        persisted;
export 'src/core/errors.dart' show MissingPersistStoreError, PersistError;

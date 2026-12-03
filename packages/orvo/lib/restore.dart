/// State restoration: `restorable` states come back after Android or iOS
/// killed the app in the background (ADR-0029). Turn it on with
/// `OrvoScope(restorationId: ...)`.
///
/// ```dart
/// import 'package:orvo/restore.dart';
/// ```
library;

export 'src/api/persist.dart' show PersistCodec, restorable, restorationStore;
export 'src/core/errors.dart' show PersistError;

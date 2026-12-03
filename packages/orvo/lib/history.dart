/// Undo and redo for states (ADR-0032).
///
/// ```dart
/// import 'package:orvo/history.dart';
///
/// final editor = history([title, body]);
/// ref.undo(editor);
/// ```
library;

export 'src/api/history.dart' show History, HistoryRef, history;

// ignore_for_file: directives_ordering
// Snippets used in README.md and doc/guide/13-history.md (see counter.dart).
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
// #region history_import
import 'package:orvo/history.dart';

// #endregion history_import

// #region history_editor
final title = state((ref) => '', name: 'title');
final body = state((ref) => '', name: 'body');
final editor = history([title, body], limit: 100);

class EditorToolbar extends OrvoWidget {
  const EditorToolbar({super.key});

  @override
  Widget build(BuildContext context, Ref ref) => Row(
    children: [
      IconButton(
        onPressed: ref.watch(editor.canUndo) ? () => ref.undo(editor) : null,
        icon: const Icon(Icons.undo),
      ),
      IconButton(
        onPressed: ref.watch(editor.canRedo) ? () => ref.redo(editor) : null,
        icon: const Icon(Icons.redo),
      ),
    ],
  );
}
// #endregion history_editor

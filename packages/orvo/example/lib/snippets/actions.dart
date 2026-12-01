// Snippets used in README.md and skills/ (see counter.dart).
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';

// #region actions
class Note {
  const Note(this.text);
  final String text;
}

class NotesApi {
  Future<Note> save(Note note, {required CancelSignal cancel}) async => note;
}

final notesApi = state((ref) => NotesApi(), name: 'notesApi');

final saveNote = action(
  (ref, Note note) => ref.read(notesApi).save(note, cancel: ref.cancelSignal),
  concurrency: Concurrency.restart,
  name: 'saveNote',
);

class SaveButton extends OrvoWidget {
  const SaveButton({required this.note, super.key});

  final Note note;

  @override
  Widget build(BuildContext context, Ref ref) {
    final saving = ref.watch(saveNote).isLoading;
    return ElevatedButton(
      onPressed: saving ? null : () => ref.run(saveNote, note),
      child: Text(saving ? 'Saving…' : 'Save'),
    );
  }
}
// #endregion actions

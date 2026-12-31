---
name: orvo-actions
description: >-
  Use when the user is working with orvo actions: action(), ref.run,
  runOrThrow, concurrency policies (concurrent, drop, restart, queue,
  debounce), ActionCancelled and button loading states.
---

# orvo actions

## Guidelines

- Put every side effect (save, submit, delete, navigate after a write) in an `action((ref, Arg arg) => ...)`. Run it with `ref.run(def, arg)` from a callback.
- Choose a concurrency policy for what a second call should do while the first is running:
  - `Concurrency.concurrent` (default): run both.
  - `Concurrency.drop`: ignore the new call (double taps on submit).
  - `Concurrency.restart`: cancel the old run, start the new one (search, save latest).
  - `Concurrency.queue`: run one after another (ordered writes).
  - `Concurrency.debounce(duration)`: run only after calls stop for `duration` (typing).
- The policy applies to all calls together. For the same button on many items (like, buy, save a row) add `concurrencyKey: (Item item) => item.id` (write the parameter type): items run at the same time, calls for one item follow the policy.
- Pass `ref.cancelSignal` to I/O so a restarted or disposed run stops its request. Use `ref.cancelSignal.onCancel(...)` to abort immediately, `isCancelled` to check after an `await`.
- `ref.watch(actionDef)` gives the latest run as an `AsyncValue`; use `.isLoading` to disable a button while saving.
- `ref.run` never throws, so it is safe in `onPressed` without `await`. It returns the result, or `null` when the run failed (the error is in the action's state) or did not run (dropped, superseded, debounced, disposed). When you need the outcome, use `ref.attempt(action, arg)` and switch on `ActionDone` / `ActionFailed` / `ActionSkipped` (a dropped double tap is skipped, not failed). If the UI changed optimistically before the call, roll back on `ActionFailed() || ActionSkipped()`: a skipped call did not save. `ref.runOrThrow` gives the same outcome as an exception (`ActionCancelled`, OV008, when it did not run).
- An action without an argument: `task((ref) async {...})`, run with `ref.trigger(def)`; `ref.attemptTrigger(def)` for the outcome, as `ref.attempt` gives for an action. Do not write `action<Object?, void>((ref, _) ...)`.
- An action's state is shared and outlives the screen: call `ref.reset(action)` when a screen that shows its outcome opens.
- Helpers called from actions take an `ActionRef` (not `Ref`) so they can pass `ref.cancelSignal` on.
- An action needs no `BuildContext`. A UI step in the middle (3-D Secure, a dialog) is a callback in the argument; reactions to the outcome use `ref.listen` in the widget.
- An action may read and write any state with `ref.read`, `ref.set` and `ref.update`, and run other actions.
- Never run an action inside a `derived` computation: it throws `ActionDuringComputeError` (OV009).

## Examples

A save button that restarts on a new save and shows progress:

```dart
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
```

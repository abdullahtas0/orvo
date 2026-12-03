# Undo and redo with `history`

Editors, forms and drawing apps need undo. `history` records changes to a set of states and steps back and forth through them ([ADR-0032](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0032-zamanda-gezinme-ve-history.md)).

{{history_import}}

{{history_editor}}

## What a step is

- **States that change in the same event are one step.** An action that writes the title and the body is undone at once.
- **A change undone within its event is no step:** writing a value and then the old value again records nothing.
- **Undo and redo are not steps.** A new change after an undo drops what could be redone.
- At most `limit` steps are kept; the oldest go first.

## When recording starts

The first time the history is used: watching `canUndo` or `canRedo`, or calling `ref.undo`, `ref.redo` or `ref.clearHistory`. A toolbar that shows the undo button starts it when it appears.

## What it guarantees

After any sequence of changes, undos and redos, the states have exactly the values a model undo stack gives. A property test runs random sequences, with the synchronous and the deferred scheduler, against that model ([INV-52](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)).

## Compared with replay_bloc

replay_bloc gives a `Bloc` or `Cubit` undo and redo. `history` works on any `state`, several at once, without changing how the state is defined. While debugging, the DevTools **History** tab travels through every state write of the app ([DevTools](07-devtools.md#time-travel)).

Next: [Testing](06-testing.md).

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
- Pass `ref.cancelSignal` to I/O so a restarted or disposed run stops its request. Use `ref.cancelSignal.onCancel(...)` to abort immediately, `isCancelled` to check after an `await`.
- `ref.watch(actionDef)` gives the latest run as an `AsyncValue`; use `.isLoading` to disable a button while saving.
- `ref.run` never throws, so it is safe in `onPressed` without `await`. It returns the result, or `null` when the run failed (the error is in the action's state) or did not run (dropped, superseded, debounced, disposed). Use `ref.runOrThrow` when you need to know: it rethrows the error, or throws `ActionCancelled` (OV008) with a `reason`.
- An action may read and write any state with `ref.read`, `ref.set` and `ref.update`, and run other actions.
- Never run an action inside a `derived` computation: it throws `ActionDuringComputeError` (OV009).

## Examples

A save button that restarts on a new save and shows progress:

{{actions}}

## Unreleased

- `orvo_action_without_policy` also reports an action that a method of the same file starts, when the method is the event handler (`onPressed: _pay`) or is called by one (`onPressed: () => _pay(ref)`). It no longer reports a handler that checks right before the start that the action is not running, such as `if (ref.read(pay).isLoading) return;` (orvo issue #106).
- README: when the plugin does not run although it is set up (orvo issue #105).

## 1.5.0

- `orvo_action_without_policy`: an `action` or `task` with asynchronous work that an event handler (`onPressed`, `onTap`, ...) starts, and whose definition names no `concurrency:` policy. A double tap runs it twice. The quick fix adds `Concurrency.drop` where the action is defined, also in another file, or `Concurrency.restart` for `onChanged`. If running twice is fine, write `Concurrency.concurrent`. It is a hint, on by default (orvo issue #98).
- README: a rule is turned off on a line with `// ignore: orvo_lint/<rule>`; without `orvo_lint/` the comment has no effect (orvo issue #108).

## 1.4.2

- **Fix:** `orvo_watch_field_in_load` no longer reports a method call on a field whose own type has no `==`, such as `ref.watch(api).todos.list()` on a generated API client: selecting the field reruns the load just as often (orvo issue #84). Reading data (`ref.watch(me)?.id`) is still reported.

## 1.4.1

- `orvo_side_effect_in_derived` also reports `ref.setData` (orvo 1.12) in a `derived` computation: like any write, it throws there (OV003).

## 1.4.0

- `orvo_side_effect_in_derived`: `ref.set`, `ref.update`, `ref.run` (and `trigger`, `attempt`, `runOrThrow`, `triggerOrThrow`, `attemptTrigger`) or `ref.listen` in a `derived` computation. These throw at runtime (OV003 for a write, OV009 for an action, a `StateError` for `listen`); the rule reports them while you type.
- `orvo_watch_field_in_load`: a `query`, `asyncDerived`, `stream` or `paged` load that reads one field of a watched value whose type has no `==`, such as `ref.watch(me)?.id`. Every new value reruns the load and its request, even when the field is the same (orvo issue #48). Watch `def.select(pick)` instead.
- Every rule recognizes orvo's functions called through an import prefix (`import 'package:orvo/orvo.dart' as orvo;` then `orvo.derived(...)`).

## 1.3.1

- README: the `analysis_options.yaml` example now uses `version: ^1.3.0`.

## 1.3.0

- `orvo_inline_select`: a function literal passed to `select` in a computation or in `build`, which makes a new selection on every rerun (orvo issue #55).
- `orvo_refresh_without_wait`: an `onRefresh` that only calls `ref.invalidate` and so completes before the reload starts, with a quick fix to `() => ref.refresh(def)` (#57).
- `orvo_missing_cancel_signal` suggests a one-expression Dio token, `cancelTokenFor(ref.cancelSignal)`, that also fits inside an expression (#57).
- `orvo_async_data_only_switch` says where the error arm goes: `hasValue: true` also matches an error that kept data (#56).

## 1.2.0

- `stream` (orvo 1.8) is recognized as a definition and as cancellable work.

## 1.1.0

- `orvo_missing_cancel_signal` also reports calls that take Dio's `CancelToken` or package:http's `abortTrigger` without one made from the ref's cancel signal; the quick fix passes `ref.cancelSignal.whenCancelled` to `abortTrigger`.
- `orvo_async_data_only_switch`: a `switch` over an `AsyncValue` that shows data only for `AsyncData`, so a reload flashes the loading case.
- `task` (orvo 1.7) is recognized as a definition and as cancellable work.

## 1.0.0

- `orvo_watch_in_event_handler`, with a quick fix to `ref.read`.
- `orvo_definition_in_build`.
- `orvo_missing_cancel_signal`, with a quick fix that passes `ref.cancelSignal`.
- Assist: convert a `StatelessWidget` or riverpod `ConsumerWidget` to an `OrvoWidget`.

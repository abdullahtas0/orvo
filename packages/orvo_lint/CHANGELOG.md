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

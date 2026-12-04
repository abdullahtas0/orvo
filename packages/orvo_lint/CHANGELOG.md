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

## Unreleased

- Reactive core: `state`, `derived`, glitch-free push-pull updates, cycle
  detection (OV001), lazy derived values, batched writes.
- Async data: `asyncDerived` with `AsyncValue` (idle, loading, data, error),
  cancellation of stale loads, `refresh` that keeps previous data.
- Actions with concurrency policies: concurrent, drop, restart, queue,
  debounce; `run` and `runOrThrow`.
- Flutter integration: `OrvoScope`, `OrvoWidget`, `OrvoBuilder`, frame-aware
  scheduling, `TickerMode` muting.
- App lifecycle normalized across Android, iOS, web, macOS, Windows and
  Linux; save on `hidden`.
- Observer API with causes and value privacy.
- `package:orvo/testing.dart`: `testContainer`, `record`, `FakeClock`,
  `settle`, lifecycle scripts.
- Docs: README, error reference, migration guide and agent skills, all
  checked against compiled code by `test/docs_snippets_test.dart`.

## 0.0.1-dev

- Repository skeleton (Phase 0, F0.1). No public API yet.

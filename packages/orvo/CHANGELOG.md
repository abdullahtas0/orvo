## Unreleased

- `appLifecycle`: the normalized app lifecycle as a definition to watch
  (`ref.watch(appLifecycle).visible`).
- An `OrvoScope` inside another `OrvoScope` now throws `NestedScopeError`
  (OV010) instead of silently creating an unrelated container; use
  `OrvoScope.withContainer` for an isolated container (ADR-0022).
- `OrvoContainer.graph`, `OrvoContainer.nodeOf`, the `LifecycleController`
  constructor and `LifecycleController.state` are internal.
- Fix: `run` on a disposed container threw a `StateError` although `run`
  never throws; it now completes with null, and `runOrThrow` with
  `ActionCancelled(disposed)` (found by a property test of INV-20).
- `family((K key) => definition)`: one node per key (ADR-0021). `story(42)`
  is an ordinary definition (watch, set, refresh, `.future`, overrides with
  `family.overrideWith`). A keyed node that nothing watches is released
  after the current event and its async work is cancelled; a keyed future
  that was read (not watched) is kept until its load ends.
- `AsyncFutureDef` is exported (the type of `asyncDef.future`).
- `Override.def` and `Override.create` are now internal.
- `asyncDef.future` awaits an async node from other async work or a
  callback: `await ref.watch(storyIds.future)` (ADR-0020). It completes with
  the first result after loading started, even if runs in between were
  superseded; disposing the container completes it with `DisposedNodeError`.
- Fix: reading an async node right after `refresh` or a dependency change
  returned the previous result while Flutter's scheduler had not yet run the
  update. Reads through a container now start the scheduled async runs
  first, upstream before downstream, including through derived values.
- The schedulers are public: `FlushScheduler`, `SyncScheduler` and
  `MicrotaskScheduler` from `package:orvo/core.dart`, and
  `FrameAwareScheduler` from `package:orvo/orvo.dart`, so a container
  passed to `OrvoScope.withContainer` can be set up as documented.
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
- Causes across `await`: a write made by an effect, or by async work it
  started, records the write that caused the run (`SourceWritten.causedBy`,
  `SourceWritten.writer`). DevTools follows it back to the original change.
- Core performance (F0.8): synchronous write+read is level with
  preact_signals on the diamond and chain benchmarks; about 370 bytes per
  node. Method and numbers in `benchmark/RESULTS.md`.
- `package:orvo/testing.dart`: `testContainer`, `record`, `FakeClock`,
  `settle`, lifecycle scripts.
- **Breaking:** writes are `ref.set(counter.to(5))`. The value is checked
  against the state's type at compile time; `ref.set(counter, 5)` let
  `ref.set(intState, 1.5)` compile and made `ref.set(listState, const [])`
  fail at runtime (ADR-0019).
- DevTools extension: live dependency graph with widget watchers, node
  values and freshness, event timeline with cause chains. Debug builds only;
  values are type-only unless `OrvoScope(describeValue:)` is given;
  sensitive nodes are redacted.
- `OrvoContainer.inspect()`: a side-effect-free graph snapshot.
- Observer types (`GraphObserver`, events, `NodeRef`) are exported from
  `package:orvo/orvo.dart`, not only from `testing.dart`.
- Docs: README, error reference, migration guide and agent skills, all
  checked against compiled code by `test/docs_snippets_test.dart`.

## 0.0.1-dev

- Repository skeleton (Phase 0, F0.1). No public API yet.

# Roadmap

orvo's public API only grows within 1.x: nothing is removed or changes meaning ([what is frozen](adr/0022-1.0-api-dondurma.md)). Every addition is an optional import path, comes with its own design record, invariants and tests, and is measured before it is claimed.

## Released

| Version | What it adds |
|---|---|
| 1.0 | The core: `state`, `derived`, `asyncDerived`, `.future`, `family`, `action` with concurrency policies, the app lifecycle, `OrvoScope`, `OrvoWidget`, DevTools graph and timeline |
| 1.1 | `query`: freshness, cache time, refetch on return and on reconnect, retry, polling, invalidation |
| 1.2 | `paged` lists, `ref.optimistic`, `persisted` with versions and migrations |
| 1.3 | `restorable` (state after the OS killed the app), `offlineQueue` |
| 1.4 | Subtree scopes: a nested `OrvoScope` overrides definitions for its subtree, with no dependency lists |
| 1.5 | DevTools time travel, query inspector with fault injection, "why it rebuilt" and a performance view; `history` (undo/redo); `ref.optimisticAll`; `ref.listenable` |
| 1.6 | [`orvo_lint`](../packages/orvo_lint): warnings for `watch` in event handlers, definitions in `build` and a missing `cancelSignal`, with quick fixes, and an assist that converts a `StatelessWidget` or `ConsumerWidget` to an `OrvoWidget`. A whole real-app feature compared with riverpod and bloc |
| 1.7 | What a 25-screen app needed: `OrvoStatefulWidget`, `ref.listen` in widgets, `OrvoScope(onCreate:)`, `ref.onDispose`; `attempt`, `task` and `reset` for actions; `ref.refresh`; a typed `invalidate`; queries released after `cacheTime` when unwatched (`keepAlive` to opt out); `AsyncLoading.refetch`; preloaded and deletable persistence |
| 1.8 | `stream` (an async value fed by a `Stream`, subscribed while watched) and `select` (watch one part of a value); container-wide `QueryDefaults` |
| 1.9 | `ref.attemptTrigger`; `ref.watch` and `ref.listen` throw after an `OrvoState` is disposed; `orvo_lint` 1.3 flags a function literal passed to `select` and an `onRefresh` that does not wait for the reload |
| 1.10 | A query that only hidden widgets watch (a tab behind another, a route under the top one) keeps its data but is not reloaded until one of them is shown |
| 1.11 | An async value nothing watches is stale until it is read or watched: a change or `invalidate` does not run it, and the next read gets the new load |
| 1.12 | Failed loads, pages and actions reach a `GraphObserver`; `ref.setData` and `optimistic(reload: false)` without a reload; `keepPrevious: false` for data that belongs to an account; `paged` retries and is released after its cache time; a migration section on riverpod mappings that behave differently |
| 1.13 | `query(refetchIntervalFor:)`: polling that depends on the data and stops when the result is final; `keepPrevious: false` drops the old data also when nothing on screen watches the value |

Details: [CHANGELOG](../packages/orvo/CHANGELOG.md).

## Next

- More `orvo_lint` rules, as real projects show which mistakes are common.
- Correct behavior made visible: the behavior comparison on the public benchmark page (#97), a README that leads with it (#96).
- A lint for an action started from a tap without a concurrency policy (#98).
- Measuring whether coding agents write correct code with orvo (#99).
- Frame costs on a real phone (#100).
- `orvo_lint` published from GitHub Actions, like `orvo` (#101).

## Staying current with Flutter and Dart

- Every pull request runs on the latest stable Flutter.
- Every week the whole repository runs on Flutter's stable and beta channels; a failure on beta shows a change in the next release before it ships.
- When a new stable Flutter is released, every check runs on it the same day and a pull request records the version.
- Dependencies, including the rival packages the benchmarks measure, are updated weekly.

## Not planned in 1.x

- Code generation or reflection ([ADR-0003](adr/0003-codegen-yok.md)).
- Runtime bridges to other state libraries: orvo runs next to them, and the [migration guide](migration.md) maps every concept ([ADR-0014](adr/0014-interop-yalnizca-dokuman.md)).

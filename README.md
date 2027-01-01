# orvo, bloc and riverpod: behavior, code and frame cost

The same features, written with each library, then tested and measured on GitHub's machine. This page is written by the [`benchmark` workflow](https://github.com/abdullahtas0/orvo/actions/workflows/benchmark.yml), not by hand.

- **Measured:** 2027-01-01, 10 runs, [this run](https://github.com/abdullahtas0/orvo/actions/runs/53115195748), commit [`6ff755e`](https://github.com/abdullahtas0/orvo/tree/6ff755e29217cf529ca46b1567f00f20f7fd9821)
- **Versions:** orvo 1.14.0, flutter_riverpod 3.5.0, flutter_bloc 9.1.4, Flutter 3.50.4; without Flutter, riverpod 3.5.0 and bloc 9.2.3
- **Machine:** AMD EPYC 9V74 80-Core Processor (4 cores), Linux desktop, profile mode

## One feature, three libraries

A story feed with search, infinite scroll, likes, offline use and restoration, written with each library and checked by the same test.

| Library | Scenarios passed | Lines | Types written | Extra packages |
| --- | --- | --- | --- | --- |
| orvo | 8 of 8 | 50 | 0 | none |
| riverpod | 8 of 8 | 181 | 7 | none |
| bloc | 8 of 8 | 223 | 12 | 3 (`bloc_concurrency`, `hydrated_bloc`, `stream_transform`) |

| Scenario | orvo | riverpod | bloc |
| --- | --- | --- | --- |
| Search is debounced: one request for the final text | ✅ | ✅ by hand: a delay, then a check for a newer query | ✅ |
| A newer query aborts the one in flight; its result never shows | ✅ | ✅ by hand: an abort signal completed in `onDispose` | ✅ by hand: an abort signal per query |
| Infinite scroll: pages, no double load, the end is known | ✅ | ✅ by hand: the pages, and the guard against a double load | ✅ by hand: the pages |
| A new query starts again from the first page | ✅ | ✅ | ✅ |
| A like shows at once in the detail and the list row | ✅ | ✅ by hand: an update of both notifiers | ✅ by hand: a stream that updates both blocs |
| A refused like goes back in both places, with the error | ✅ | ✅ by hand: the rollback | ✅ by hand: the rollback |
| Offline: the like shows, waits, survives a restart, then is sent | ✅ | ✅ by hand: the queue, and showing the waiting like | ✅ by hand: the queue, and showing the waiting like |
| After process death: the same query and the same open story | ✅ | ✅ by hand: notifiers saved with the experimental `persist` | ✅ by hand: JSON of each bloc, saved with `hydrated_bloc` |

**By hand** is not a failure: the feature works, but this implementation contains the code for it instead of calling the library or a package.

## The reactive core

What the libraries do in the hard cases, in a release build. A second line shows a debug build that behaves differently. bloc is not here: it has no derived values to check.

| Check | orvo (sync) | orvo (microtask) | preact_signals 7.0.0 | alien_signals 2.5.2 | riverpod 3.5.0 | mobx 2.8.1 |
| --- | --- | --- | --- | --- | --- | --- |
| Glitch-free diamond | ✅ 1 join per write | ✅ 1 join per write | ✅ 1 join per write | ✅ 1 join per write | ✅ 1 join per write | ✅ 1 join per write |
| No notification for an unchanged result | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| A → B → A is not a change | ✅ in a batch | ✅ in a batch | ✅ in a batch | ✅ in a batch | ❌ 2 notifications same turn (no batch API) | ✅ in a batch |
| Throwing listener isolated (#4808) | ✅ error reported, others and later updates delivered | ✅ error reported, others and later updates delivered | ✅ error reported, others and later updates delivered | ❌ seen=[2], errors=1 | ✅ error reported, others and later updates delivered | ❌ seen=[1, 2], errors=0 |
| Cycle detected, recovers | ✅ CycleError, recovers | ✅ CycleError, recovers | ✅ SignalEffectException, recovers | ❌ no error | ❌ crashed: Stack Overflow<br>debug: ✅ ProviderException, recovers | ✅ MobXCaughtException, recovers |
| Listener writes mid-update (#4808 scenario) | ✅ later updates delivered, values consistent | ✅ later updates delivered, values consistent | ✅ later updates delivered, values consistent | ✅ later updates delivered, values consistent | ✅ later updates delivered, values consistent<br>debug: ❌ unrelated listener ran 0× (expected 1), read threw ProviderException | ✅ later updates delivered, values consistent |

## Frame cost

1000 cells each show their own value. The time is what one frame costs on the UI thread: the writes, then the frame build, until the picture goes to the raster thread. Lower is better, and the fastest is first.

### 100 separate writes per frame

| Library | Frame | Fastest and slowest run | Slow frames (p90) | Added to Flutter | Against orvo |
|---|---|---|---|---|---|
| Flutter alone (a `ValueNotifier` per cell) | 5.87 ms | 5.42 to 6.12 ms | 7.32 ms | – | no clear difference (faster in 7 of 10) |
| orvo (a `state` per cell) | 5.90 ms | 5.68 to 6.23 ms | 7.37 ms | +0.10 ms | 1× |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 6.12 ms | 5.76 to 6.82 ms | 7.88 ms | +0.40 ms | no clear difference (slower in 8 of 10) |
| riverpod (a `Notifier` per cell) | 6.40 ms | 6.28 to 6.62 ms | 8.42 ms | +0.58 ms | 1.09× (slower in 10 of 10) |
| bloc (one `Cubit` with the list, `BlocSelector`) | 80.12 ms | 77.12 to 84.16 ms | 104.07 ms | +74.22 ms | 13.46× (slower in 10 of 10) |

### One cell written per frame

| Library | Frame | Fastest and slowest run | Slow frames (p90) | Added to Flutter | Against orvo |
|---|---|---|---|---|---|
| orvo (a `state` per cell) | 3.43 ms | 3.23 to 3.63 ms | 4.03 ms | -0.01 ms | 1× |
| Flutter alone (a `ValueNotifier` per cell) | 3.43 ms | 3.21 to 3.68 ms | 4.03 ms | – | no clear difference (slower in 5 of 10) |
| riverpod (a `Notifier` per cell) | 3.48 ms | 3.28 to 3.69 ms | 4.07 ms | +0.08 ms | no clear difference (slower in 6 of 10) |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 3.48 ms | 3.37 to 3.81 ms | 4.28 ms | +0.12 ms | no clear difference (slower in 7 of 10) |
| bloc (one `Cubit` with the list, `BlocSelector`) | 5.14 ms | 5.00 to 5.65 ms | 5.98 ms | +1.74 ms | 1.51× (slower in 10 of 10) |

### Every cell written per frame

| Library | Frame | Fastest and slowest run | Slow frames (p90) | Added to Flutter | Against orvo |
|---|---|---|---|---|---|
| Flutter alone (a `ValueNotifier` per cell) | 18.86 ms | 17.79 to 19.71 ms | 22.23 ms | – | no clear difference (faster in 8 of 10) |
| orvo (a `state` per cell) | 19.43 ms | 18.55 to 20.17 ms | 22.67 ms | +0.42 ms | 1× |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 19.89 ms | 19.08 to 21.11 ms | 24.20 ms | +1.17 ms | no clear difference (slower in 8 of 10) |
| bloc (one `Cubit` with the list, `BlocSelector`) | 20.58 ms | 20.05 to 21.51 ms | 24.41 ms | +1.88 ms | 1.06× (slower in 10 of 10) |
| riverpod (a `Notifier` per cell) | 23.71 ms | 22.71 to 24.92 ms | 28.16 ms | +5.24 ms | 1.22× (slower in 10 of 10) |

## How to read it

- **Frame:** the mean of 120 frames, then the median of the runs. **Slow frames:** the time that one frame in ten of a run exceeds (p90), then the median of the runs.
- **Added to Flutter:** the time on top of the same app without a package. This is what the library itself costs.
- **Against orvo:** "2×" means twice the time of orvo. A ratio is given only if the same library was faster in every run, and in at least 8 runs. Otherwise there is no clear difference.
- Every run is a new process. Over 10 runs each library takes every place in the order twice, and follows every other one twice.
- bloc is measured in two ways. One `Cubit` with the whole list copies it on every change and runs every `BlocSelector`; a `Cubit` per cell does not.
- After each measurement the test checks that the screen shows the right values.

## Limits

- The features and the benchmark are written by orvo's author. That is why the code, the raw results and the workflow are public.
- It measures many small updates on one screen. In most apps the layout and the network cost far more than the state library.
- It runs on a shared Linux machine, not a phone. Compare the libraries within one table, not the milliseconds with your device or with another date.

## Run it yourself

Fork the repository, open **Actions**, choose **benchmark** and press **Run workflow**. The result appears in the `benchmark-results` branch of your fork.

- [The app](https://github.com/abdullahtas0/orvo/blob/6ff755e29217cf529ca46b1567f00f20f7fd9821/packages/orvo_flutter_benchmarks/lib/main.dart). If a library can be written better, a pull request is welcome.
- [The story feed](https://github.com/abdullahtas0/orvo/tree/6ff755e29217cf529ca46b1567f00f20f7fd9821/packages/orvo_benchmarks/lib/torture), [its test](https://github.com/abdullahtas0/orvo/blob/6ff755e29217cf529ca46b1567f00f20f7fd9821/packages/orvo_benchmarks/test/torture_test.dart) and [the checks of the reactive core](https://github.com/abdullahtas0/orvo/blob/6ff755e29217cf529ca46b1567f00f20f7fd9821/packages/orvo_benchmarks/bin/correctness.dart).
- The method is the one in [Flutter's documentation](https://docs.flutter.dev/cookbook/testing/integration/profiling): an integration test with `traceAction`, in profile mode.
- [`latest.json`](latest.json) has every run of this measurement, and [`runs/`](runs) the earlier ones.

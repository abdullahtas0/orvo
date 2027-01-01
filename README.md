# orvo, bloc and riverpod: behavior, code and frame cost

The same features, written with each library, then tested and measured on GitHub's machine. This page is written by the [`benchmark` workflow](https://github.com/abdullahtas0/orvo/actions/workflows/benchmark.yml), not by hand.

- **Measured:** 2027-01-01, 10 runs, [this run](https://github.com/abdullahtas0/orvo/actions/runs/53063062664), commit [`c1f9882`](https://github.com/abdullahtas0/orvo/tree/c1f988299766f7d6914b60db315400aaa1deb2ce)
- **Versions:** orvo 1.13.0, flutter_riverpod 3.5.0, flutter_bloc 9.1.4, Flutter 3.50.4; without Flutter, riverpod 3.5.0 and bloc 9.2.3
- **Machine:** Intel(R) Xeon(R) Platinum 8370C CPU @ 2.80GHz (4 cores), Linux desktop, profile mode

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
| orvo (a `state` per cell) | 7.57 ms | 7.34 to 7.84 ms | 9.05 ms | +0.02 ms | 1× |
| Flutter alone (a `ValueNotifier` per cell) | 7.60 ms | 7.23 to 8.21 ms | 9.06 ms | – | no clear difference (slower in 5 of 10) |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 7.71 ms | 7.44 to 8.03 ms | 9.41 ms | +0.05 ms | no clear difference (slower in 8 of 10) |
| riverpod (a `Notifier` per cell) | 8.10 ms | 7.70 to 8.38 ms | 10.64 ms | +0.54 ms | 1.08× (slower in 10 of 10) |
| bloc (one `Cubit` with the list, `BlocSelector`) | 92.26 ms | 89.06 to 98.40 ms | 115.60 ms | +84.70 ms | 12.17× (slower in 10 of 10) |

### One cell written per frame

| Library | Frame | Fastest and slowest run | Slow frames (p90) | Added to Flutter | Against orvo |
|---|---|---|---|---|---|
| bloc (a `Cubit` per cell, `BlocBuilder`) | 4.22 ms | 4.13 to 4.36 ms | 5.74 ms | -0.06 ms | no clear difference (faster in 7 of 10) |
| orvo (a `state` per cell) | 4.23 ms | 4.08 to 4.41 ms | 5.73 ms | -0.02 ms | 1× |
| riverpod (a `Notifier` per cell) | 4.28 ms | 4.19 to 4.35 ms | 5.76 ms | +0.02 ms | no clear difference (slower in 6 of 10) |
| Flutter alone (a `ValueNotifier` per cell) | 4.28 ms | 4.11 to 4.42 ms | 5.70 ms | – | no clear difference (slower in 6 of 10) |
| bloc (one `Cubit` with the list, `BlocSelector`) | 5.62 ms | 5.38 to 5.84 ms | 6.84 ms | +1.29 ms | 1.33× (slower in 10 of 10) |

### Every cell written per frame

| Library | Frame | Fastest and slowest run | Slow frames (p90) | Added to Flutter | Against orvo |
|---|---|---|---|---|---|
| Flutter alone (a `ValueNotifier` per cell) | 22.42 ms | 21.74 to 24.34 ms | 26.24 ms | – | no clear difference (faster in 9 of 10) |
| orvo (a `state` per cell) | 22.97 ms | 22.41 to 24.35 ms | 26.44 ms | +0.48 ms | 1× |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 23.46 ms | 22.68 to 24.58 ms | 27.87 ms | +0.88 ms | no clear difference (slower in 8 of 10) |
| bloc (one `Cubit` with the list, `BlocSelector`) | 24.29 ms | 23.53 to 26.29 ms | 28.47 ms | +1.89 ms | 1.07× (slower in 10 of 10) |
| riverpod (a `Notifier` per cell) | 27.20 ms | 26.82 to 28.30 ms | 32.39 ms | +4.64 ms | 1.19× (slower in 10 of 10) |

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

- [The app](https://github.com/abdullahtas0/orvo/blob/c1f988299766f7d6914b60db315400aaa1deb2ce/packages/orvo_flutter_benchmarks/lib/main.dart). If a library can be written better, a pull request is welcome.
- [The story feed](https://github.com/abdullahtas0/orvo/tree/c1f988299766f7d6914b60db315400aaa1deb2ce/packages/orvo_benchmarks/lib/torture), [its test](https://github.com/abdullahtas0/orvo/blob/c1f988299766f7d6914b60db315400aaa1deb2ce/packages/orvo_benchmarks/test/torture_test.dart) and [the checks of the reactive core](https://github.com/abdullahtas0/orvo/blob/c1f988299766f7d6914b60db315400aaa1deb2ce/packages/orvo_benchmarks/bin/correctness.dart).
- The method is the one in [Flutter's documentation](https://docs.flutter.dev/cookbook/testing/integration/profiling): an integration test with `traceAction`, in profile mode.
- [`latest.json`](latest.json) has every run of this measurement, and [`runs/`](runs) the earlier ones.

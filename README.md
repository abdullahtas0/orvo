# orvo, bloc and riverpod: frame cost

The same Flutter app, written with each library and measured on GitHub's machine. This page is written by the [`benchmark` workflow](https://github.com/abdullahtas0/orvo/actions/workflows/benchmark.yml), not by hand.

- **Measured:** 2026-12-31, 10 runs, [this run](https://github.com/abdullahtas0/orvo/actions/runs/52947156957), commit [`21a378e`](https://github.com/abdullahtas0/orvo/tree/21a378e832b82248b704b27ce3175df390c7a6da)
- **Versions:** orvo 1.13.0, flutter_riverpod 3.5.0, flutter_bloc 9.1.4, Flutter 3.50.4
- **Machine:** AMD EPYC 9V74 80-Core Processor (4 cores), Linux desktop, profile mode

1000 cells each show their own value. The time is what one frame costs on the UI thread: the writes, then the frame build. Lower is better, and the fastest is first.

## 100 separate writes per frame

| Library | Frame | Fastest and slowest run | Slow frames (p90) | Added to Flutter | Against orvo |
|---|---|---|---|---|---|
| Flutter alone (a `ValueNotifier` per cell) | 6.07 ms | 5.87 to 6.60 ms | 7.59 ms | – | no clear difference (faster in 8 of 10) |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 6.18 ms | 5.91 to 6.45 ms | 7.55 ms | +0.14 ms | no clear difference (slower in 6 of 10) |
| orvo (a `state` per cell) | 6.22 ms | 6.03 to 6.67 ms | 7.70 ms | +0.17 ms | 1× |
| riverpod (a `Notifier` per cell) | 6.64 ms | 6.27 to 7.04 ms | 8.32 ms | +0.54 ms | no clear difference (slower in 9 of 10) |
| bloc (one `Cubit` with the list, `BlocSelector`) | 16.54 ms | 15.45 to 17.87 ms | 32.16 ms | +10.28 ms | 2.64× (slower in 10 of 10) |

## One cell written per frame

| Library | Frame | Fastest and slowest run | Slow frames (p90) | Added to Flutter | Against orvo |
|---|---|---|---|---|---|
| bloc (a `Cubit` per cell, `BlocBuilder`) | 3.55 ms | 3.41 to 3.72 ms | 4.17 ms | -0.08 ms | no clear difference (faster in 7 of 10) |
| orvo (a `state` per cell) | 3.63 ms | 3.43 to 4.04 ms | 4.19 ms | -0.01 ms | 1× |
| Flutter alone (a `ValueNotifier` per cell) | 3.64 ms | 3.39 to 4.08 ms | 4.26 ms | – | no clear difference (slower in 5 of 10) |
| riverpod (a `Notifier` per cell) | 3.66 ms | 3.44 to 4.15 ms | 4.25 ms | +0.04 ms | no clear difference (faster in 6 of 10) |
| bloc (one `Cubit` with the list, `BlocSelector`) | 5.35 ms | 5.06 to 5.72 ms | 6.17 ms | +1.77 ms | 1.49× (slower in 10 of 10) |

## Every cell written per frame

| Library | Frame | Fastest and slowest run | Slow frames (p90) | Added to Flutter | Against orvo |
|---|---|---|---|---|---|
| Flutter alone (a `ValueNotifier` per cell) | 19.82 ms | 18.80 to 20.94 ms | 23.12 ms | – | 0.95× (faster in 10 of 10) |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 20.88 ms | 19.79 to 22.21 ms | 24.23 ms | +1.26 ms | no clear difference (slower in 5 of 10) |
| orvo (a `state` per cell) | 20.89 ms | 19.89 to 22.30 ms | 23.89 ms | +1.00 ms | 1× |
| bloc (one `Cubit` with the list, `BlocSelector`) | 22.77 ms | 21.50 to 24.49 ms | 26.83 ms | +2.73 ms | 1.09× (slower in 10 of 10) |
| riverpod (a `Notifier` per cell) | 25.36 ms | 23.86 to 27.22 ms | 30.06 ms | +5.66 ms | 1.23× (slower in 10 of 10) |

## How to read it

- **Frame:** the mean of 120 frames, then the median of the runs. **Slow frames:** the time that one frame in ten of a run exceeds (p90), then the median of the runs.
- **Added to Flutter:** the time on top of the same app without a package. This is what the library itself costs.
- **Against orvo:** "2×" means twice the time of orvo. A ratio is given only if the same library was faster in every run, and in at least 8 runs. Otherwise there is no clear difference.
- Every run is a new process. Over 10 runs each library takes every place in the order twice, and follows every other one twice.
- bloc is measured in two ways. One `Cubit` with the whole list copies it on every change and runs every `BlocSelector`; a `Cubit` per cell does not.
- After each measurement the test checks that the screen shows the right values.

## Limits

- The benchmark is written by orvo's author. That is why the code, the raw results and the workflow are public.
- It runs on a shared Linux machine, not a phone. Compare the libraries within one table, not the milliseconds with your device or with another date.
- It measures many small updates on one screen. In most apps the layout and the network cost far more than the state library.

## Run it yourself

Fork the repository, open **Actions**, choose **benchmark** and press **Run workflow**. The result appears in the `benchmark-results` branch of your fork.

- [The app](https://github.com/abdullahtas0/orvo/blob/21a378e832b82248b704b27ce3175df390c7a6da/packages/orvo_flutter_benchmarks/lib/main.dart). If a library can be written better, a pull request is welcome.
- The method is the one in [Flutter's documentation](https://docs.flutter.dev/cookbook/testing/integration/profiling): an integration test with `traceAction`, in profile mode.
- [`latest.json`](latest.json) has every run of this measurement, and [`runs/`](runs) the earlier ones.

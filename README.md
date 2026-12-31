# orvo, bloc and riverpod: frame cost

The same Flutter app, written with each library and measured on GitHub's machine. This page is written by the [`benchmark` workflow](https://github.com/abdullahtas0/orvo/actions/workflows/benchmark.yml), not by hand.

- **Measured:** 2026-12-31, 5 runs, [this run](https://github.com/abdullahtas0/orvo/actions/runs/52943928732), commit [`456e69b`](https://github.com/abdullahtas0/orvo/tree/456e69b00eff19c185c55ca0b571e19c5f503eaf)
- **Versions:** orvo 1.13.0, flutter_riverpod 3.5.0, flutter_bloc 9.1.4, Flutter 3.50.4
- **Machine:** AMD EPYC 9V74 80-Core Processor (4 cores), Linux desktop, profile mode

1000 cells each show their own value. The time is what one frame costs on the UI thread: the writes, then the frame build. Lower is better, and the fastest is first.

## 100 separate writes per frame

| Library | Median | Slowest and fastest run | Against orvo |
|---|---|---|---|
| orvo (a `state` per cell) | 8.04 ms | 8.35 and 7.40 ms | 1× |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 8.25 ms | 8.71 and 7.75 ms | no clear difference |
| riverpod (a `Notifier` per cell) | 8.38 ms | 8.79 and 8.14 ms | no clear difference |
| bloc (one `Cubit` with the list, `BlocSelector`) | 18.29 ms | 18.86 and 16.30 ms | 2.28× |

## One cell written per frame

| Library | Median | Slowest and fastest run | Against orvo |
|---|---|---|---|
| riverpod (a `Notifier` per cell) | 4.46 ms | 4.64 and 4.40 ms | no clear difference |
| orvo (a `state` per cell) | 4.68 ms | 4.86 and 4.33 ms | 1× |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 4.74 ms | 5.11 and 4.44 ms | no clear difference |
| bloc (one `Cubit` with the list, `BlocSelector`) | 6.26 ms | 6.37 and 6.04 ms | 1.34× |

## Every cell written per frame

| Library | Median | Slowest and fastest run | Against orvo |
|---|---|---|---|
| orvo (a `state` per cell) | 28.84 ms | 29.62 and 28.37 ms | 1× |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 29.21 ms | 30.30 and 28.10 ms | no clear difference |
| bloc (one `Cubit` with the list, `BlocSelector`) | 31.49 ms | 32.57 and 30.38 ms | 1.09× |
| riverpod (a `Notifier` per cell) | 32.59 ms | 34.44 and 32.31 ms | 1.13× |

## How to read it

- "2×" means twice the time of orvo. "No clear difference" means that the runs of the two overlap.
- Every run is a new process, and the order of the libraries changes from run to run.
- bloc is measured in two ways. One `Cubit` with the whole list copies it on every change and runs every `BlocSelector`; a `Cubit` per cell does not.
- After each measurement the test checks that the screen shows the right values.

## Limits

- The benchmark is written by orvo's author. That is why the code, the raw results and the workflow are public.
- It runs on a shared Linux machine, not a phone. Compare the libraries within one table, not the milliseconds with your device or with another date.
- It measures many small updates on one screen. In most apps the layout and the network cost far more than the state library.

## Run it yourself

Fork the repository, open **Actions**, choose **benchmark** and press **Run workflow**. The result appears in the `benchmark-results` branch of your fork.

- [The app](https://github.com/abdullahtas0/orvo/blob/456e69b00eff19c185c55ca0b571e19c5f503eaf/packages/orvo_flutter_benchmarks/lib/main.dart). If a library can be written better, a pull request is welcome.
- The method is the one in [Flutter's documentation](https://docs.flutter.dev/cookbook/testing/integration/profiling): an integration test with `traceAction`, in profile mode.
- [`latest.json`](latest.json) has every run of this measurement, and [`runs/`](runs) the earlier ones.

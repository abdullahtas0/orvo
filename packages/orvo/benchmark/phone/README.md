# orvo, bloc and riverpod: frame cost on a phone

The same Flutter app, written with each library and measured on one phone by hand, with `packages/orvo_flutter_benchmarks/tool/phone.py`.

- **Measured:** 2026-12-31, 10 runs, commit [`58b8650`](https://github.com/abdullahtas0/orvo/tree/58b8650e60fc08f4e8bf0d7e9778901a82c97427)
- **Versions:** orvo 1.13.0, flutter_riverpod 3.5.0, flutter_bloc 9.1.4, Flutter 3.50.4
- **Machine:** Huawei P40 Pro (Kirin 990), Android 10, profile mode

> **Known error:** with 100 separate writes, bloc with one list is shown faster than it is, and the clock of the phone was not the same for every library ([round 18](../RESULTS.md#round-18-2027-01-01-all-writes-timed-and-the-clock-of-the-phone)). Do not use that table. With every cell written, the fastest CPU was at about 2.8 GHz for all libraries.

## Frame cost

1000 cells each show their own value. The time is what one frame costs on the UI thread: the writes, then the frame build, until the picture goes to the raster thread. Lower is better, and the fastest is first.

### 100 separate writes per frame

| Library | Frame | Fastest and slowest run | Slow frames (p90) | Added to Flutter | Against orvo |
|---|---|---|---|---|---|
| orvo (a `state` per cell) | 13.20 ms | 10.89 to 14.62 ms | 15.18 ms | -0.06 ms | 1× |
| Flutter alone (a `ValueNotifier` per cell) | 13.65 ms | 12.39 to 14.57 ms | 15.37 ms | – | no clear difference (slower in 5 of 10) |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 13.75 ms | 11.17 to 14.05 ms | 15.40 ms | +0.16 ms | no clear difference (slower in 8 of 10) |
| riverpod (a `Notifier` per cell) | 14.07 ms | 13.59 to 15.05 ms | 16.15 ms | +0.50 ms | no clear difference (slower in 9 of 10) |
| bloc (one `Cubit` with the list, `BlocSelector`) | 17.44 ms | 11.90 to 21.47 ms | 29.92 ms | +3.99 ms | no clear difference (slower in 8 of 10) |

### One cell written per frame

| Library | Frame | Fastest and slowest run | Slow frames (p90) | Added to Flutter | Against orvo |
|---|---|---|---|---|---|
| bloc (a `Cubit` per cell, `BlocBuilder`) | 7.50 ms | 7.20 to 7.75 ms | 7.84 ms | -0.10 ms | no clear difference (faster in 6 of 10) |
| Flutter alone (a `ValueNotifier` per cell) | 7.60 ms | 7.23 to 8.20 ms | 7.88 ms | – | no clear difference (faster in 6 of 10) |
| riverpod (a `Notifier` per cell) | 7.62 ms | 7.40 to 7.83 ms | 8.03 ms | +0.13 ms | no clear difference (faster in 7 of 10) |
| orvo (a `state` per cell) | 7.67 ms | 7.25 to 8.11 ms | 7.93 ms | +0.14 ms | 1× |
| bloc (one `Cubit` with the list, `BlocSelector`) | 8.82 ms | 8.39 to 9.61 ms | 8.97 ms | +1.27 ms | 1.15× (slower in 10 of 10) |

### Every cell written per frame

| Library | Frame | Fastest and slowest run | Slow frames (p90) | Added to Flutter | Against orvo |
|---|---|---|---|---|---|
| Flutter alone (a `ValueNotifier` per cell) | 37.84 ms | 37.19 to 38.47 ms | 44.04 ms | – | no clear difference (faster in 9 of 10) |
| orvo (a `state` per cell) | 38.44 ms | 38.05 to 38.91 ms | 44.84 ms | +0.53 ms | 1× |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 39.04 ms | 38.64 to 40.02 ms | 46.05 ms | +1.14 ms | no clear difference (slower in 9 of 10) |
| bloc (one `Cubit` with the list, `BlocSelector`) | 41.09 ms | 40.48 to 41.95 ms | 48.59 ms | +3.07 ms | 1.06× (slower in 10 of 10) |
| riverpod (a `Notifier` per cell) | 43.18 ms | 42.15 to 43.77 ms | 49.88 ms | +5.07 ms | 1.12× (slower in 10 of 10) |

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
- It is one phone. Compare the libraries within one table, not the milliseconds with another device.

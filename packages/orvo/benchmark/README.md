# Benchmarks

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-dark.png">
  <img alt="Benchmark overview: orvo next to preact_signals, MobX and riverpod" src="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-light.png" width="100%">
</picture>

- **Write + read against preact_signals**: diamond 1.24× faster, chain of 1000 level (1.00× its time); 3.1–4.1× faster than MobX, 28–30× faster than riverpod.
- **Keyed data**: releasing 10k watched keys takes 3.83 ms, 47× less than riverpod; a chain of three async values that wait for each other updates 2.2× faster.

Apple M1 (8 cores), Version 27.0.1 (Build 26A434), Dart 3.14.0, AOT, median of 7 rounds after a warm-up, 2026-12-04. Each cell shows the median and, in small type, the spread of the rounds, (max − min) / median: a large spread marks a noisy measurement.

## Core: write, read, create

| Workload | orvo | orvo (microtask) | preact_signals | MobX | riverpod |
|---|---|---|---|---|---|
| Diamond (10 middles), 100k write+read | **49.5 ms <sub>±19%</sub>** | **45.6 ms <sub>±5%</sub>** | 61.3 ms <sub>±3%</sub> | 201.9 ms <sub>±26%</sub> | 1487.1 ms <sub>±31%</sub> |
| Chain of 1000, 2k write+read | **114.9 ms <sub>±20%</sub>** | **109.3 ms <sub>±7%</sub>** | 115.3 ms <sub>±35%</sub> | 353.9 ms <sub>±9%</sub> | 3195.1 ms <sub>±20%</sub> |
| Create + read 10k sources and 10k derived | **1.10 ms <sub>±69%</sub>** | **1.19 ms <sub>±234%</sub>** | 1.09 ms <sub>±66%</sub> | 6.24 ms <sub>±148%</sub> | 67.6 ms <sub>±85%</sub> |
| 10k writes in one turn, 100 listeners | 27.4 ms <sub>±14%</sub><br><sub>1,000,000 listener calls</sub> | 119 µs <sub>±3%</sub><br><sub>100 listener calls</sub> | 36.9 ms <sub>±6%</sub><br><sub>1,000,000 listener calls</sub> | 655.4 ms <sub>±16%</sub><br><sub>1,000,000 listener calls</sub> | 6.20 ms <sub>±8%</sub><br><sub>100 listener calls</sub> |
| 10k writes in a batch, 100 listeners | 125 µs <sub>±9%</sub><br><sub>100 listener calls</sub> | 125 µs <sub>±3%</sub><br><sub>100 listener calls</sub> | 232 µs <sub>±2%</sub><br><sub>100 listener calls</sub> | 1.37 ms <sub>±20%</sub><br><sub>100 listener calls</sub> | n/a |

riverpod has no batch API (n/a). `orvo (microtask)` delivers effects in a microtask, as the frame-aware scheduler of `OrvoScope` does in apps; that is why it makes 100 listener calls in a write storm where the libraries that notify synchronously make 1,000,000.

## Memory

| Library | Bytes per node |
|---|---|
| orvo | **372** |
| preact_signals | 306 |
| MobX | 757 |
| riverpod | 3749 |

Peak resident memory of a process that builds and reads 10k sources and 10k derived nodes, minus a baseline process, divided by 20k.

## Keyed data and async chains

| Workload | orvo | riverpod |
|---|---|---|
| Watch 10k keys | **11.8 ms <sub>±62%</sub>** | 24.1 ms <sub>±80%</sub> |
| Write their input, 10k keys update | **1.67 ms <sub>±240%</sub>** | 362.5 ms <sub>±28%</sub> |
| Stop watching 10k keys, until released | **3.83 ms <sub>±116%</sub>** | 178.2 ms <sub>±14%</sub> |
| Async chain of 3, 2000 updates awaited | **5.61 ms <sub>±12%</sub>** | 12.4 ms <sub>±8%</sub> |

Through each library's public API: orvo's `family` and `def.future`, riverpod's `Provider.autoDispose.family` and `FutureProvider` with `ref.watch(provider.future)`. preact_signals and MobX have no equivalent of either. riverpod recomputes lazily, so its update step also reads every key.

## In a Flutter app: bloc and riverpod

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/flutter-dark.png">
  <img alt="Time per frame: Flutter alone, orvo, bloc written in two ways, and riverpod" src="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/flutter-light.png" width="100%">
</picture>

| Time per frame | 100 separate writes per frame | One cell written per frame | Every cell written per frame |
|---|---|---|---|
| Flutter alone (a `ValueNotifier` per cell) | 7.60 ms | 4.28 ms | 22.42 ms |
| orvo (a `state` per cell) | 7.57 ms<br><sub>+0.02 ms</sub> | 4.23 ms<br><sub>-0.02 ms</sub> | 22.97 ms<br><sub>+0.48 ms</sub> |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 7.71 ms<br><sub>+0.05 ms</sub> | 4.22 ms<br><sub>-0.06 ms</sub> | 23.46 ms<br><sub>+0.88 ms</sub> |
| riverpod (a `Notifier` per cell) | 8.10 ms<br><sub>+0.54 ms</sub> | 4.28 ms<br><sub>+0.02 ms</sub> | 27.20 ms<br><sub>+4.64 ms</sub> |
| bloc (one `Cubit` with the list, `BlocSelector`) | 92.26 ms<br><sub>+84.70 ms</sub> | 5.62 ms<br><sub>+1.29 ms</sub> | 24.29 ms<br><sub>+1.89 ms</sub> |

<sub>Small: the time added to Flutter alone, compared within each run, then the median. It can differ from the difference of the two medians shown. Intel(R) Xeon(R) Platinum 8370C CPU @ 2.80GHz (4 cores), Linux desktop, profile mode, Flutter 3.50.4, orvo 1.13.0, flutter_bloc 9.1.4, flutter_riverpod 3.5.0, median of 10 runs, 2027-01-01 ([run](https://github.com/abdullahtas0/orvo/actions/runs/53063062664)).</sub>

1000 cells each show their own value. bloc is written in two ways: one `Cubit` with the whole list, which copies it on every change and runs every `BlocSelector`, and a `Cubit` per cell. Time per frame: the writes, then the frame build on the UI thread. The [public benchmark](https://github.com/abdullahtas0/orvo/tree/benchmark-results) measures this again every week. With 100 writes to one list, all 1000 selectors run 100 times per frame. Method: [RESULTS.md, round 16](RESULTS.md#round-16-2026-12-31-orvo-bloc-and-riverpod-on-githubs-machine); analysis: [round 18](RESULTS.md#round-18-2027-01-01-all-writes-timed-and-the-clock-of-the-phone); provider and signals: [round 8](RESULTS.md#round-8-2026-12-03-flutter-widgets-with-bloc-and-provider); code: `packages/orvo_flutter_benchmarks`; chart: `tool/frame_chart.py`.

## Fairness

- Each library uses its idiomatic API; the adapters are checked to compute the same values before any number is trusted ([adapters_test.dart](../../orvo_benchmarks/test/adapters_test.dart)).
- MobX computed values use `keepAlive: true`: by default MobX does not cache a computed value nothing observes, while the others cache it.
- One machine, AOT builds, a warm-up round, then 7 rounds; every round builds fresh instances.
- CI runs the same benchmarks on every pull request that changes orvo, and fails if orvo falls far behind preact_signals (time 1.6×, memory 2×) or riverpod (keyed release and async chain) measured on the same machine. Absolute CI times are noisy and only reported.

## Reproduce

```sh
cd packages/orvo_benchmarks
dart run tool/ci_bench.dart --out=/tmp/orvo_bench   # all of the above, with the guards
python3 tool/bench_page.py /tmp/orvo_bench          # this page and the charts
```

The history of every measurement round, with profiling notes and the regressions found along the way, is in [RESULTS.md](RESULTS.md).

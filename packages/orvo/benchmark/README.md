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

## In a Flutter app: bloc and provider

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/flutter-dark.png">
  <img alt="Flutter benchmark: orvo next to riverpod, bloc, provider and signals" src="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/flutter-light.png" width="100%">
</picture>

| Workload | orvo | riverpod | bloc | provider | signals |
|---|---|---|---|---|---|
| 100 separate writes per frame | 6.40 ms<br><sub>writes 0.05 · build 6.36</sub> | 7.47 ms<br><sub>writes 0.29 · build 7.18</sub> | 14.33 ms<br><sub>writes 6.18 · build 8.13</sub> | 7.79 ms<br><sub>writes 0.03 · build 7.76</sub> | 6.72 ms<br><sub>writes 0.06 · build 6.65</sub> |
| Every cell written per frame | 32.23 ms<br><sub>writes 0.31 · build 31.90</sub> | 37.40 ms<br><sub>writes 2.09 · build 35.26</sub> | 34.70 ms<br><sub>writes 0.52 · build 34.07</sub> | 33.06 ms<br><sub>writes 0.05 · build 33.00</sub> | 32.59 ms<br><sub>writes 0.34 · build 32.25</sub> |
| One cell written per frame | 4.28 ms<br><sub>writes 0.03 · build 4.25</sub> | 4.19 ms<br><sub>writes 0.03 · build 4.16</sub> | 4.82 ms<br><sub>writes 0.69 · build 4.11</sub> | 4.59 ms<br><sub>writes 0.02 · build 4.57</sub> | 4.21 ms<br><sub>writes 0.02 · build 4.19</sub> |

1000 cells, each library written the way its docs model a list: orvo, riverpod and signals give each cell its own state; bloc keeps one `Cubit<List<int>>` with a `BlocSelector` per cell, provider one `ChangeNotifier` with a `Selector` per cell. Writes: the update call and the microtasks it queued, before each frame. Build: the frame build on the UI thread. Apple M1, macOS, profile mode, median of 3 runs, 2026-12-03. Method and analysis: [RESULTS.md, round 8](RESULTS.md#round-8-2026-12-03-flutter-widgets-with-bloc-and-provider); code: `packages/orvo_flutter_benchmarks`; chart: `tool/frame_chart.py`.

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

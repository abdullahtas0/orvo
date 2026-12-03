# Benchmarks

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-dark.png">
  <img alt="Benchmark overview: orvo next to preact_signals, MobX and riverpod" src="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-light.png" width="100%">
</picture>

- **Write + read against preact_signals**: diamond 1.34× faster, chain of 1000 level (0.96× its time); 3.9–5.2× faster than MobX, 34× faster than riverpod.
- **Keyed data**: releasing 10k watched keys takes 4.11 ms, 48× less than riverpod; a chain of three async values that wait for each other updates 2.1× faster.

Apple M1 (8 cores), Version 27.0.1 (Build 26A434), Dart 3.14.0, AOT, median of 7 rounds after a warm-up, 2026-12-03. Each cell shows the median and, in small type, the spread of the rounds, (max − min) / median: a large spread marks a noisy measurement.

## Core: write, read, create

| Workload | orvo | orvo (microtask) | preact_signals | MobX | riverpod |
|---|---|---|---|---|---|
| Diamond (10 middles), 100k write+read | **45.7 ms <sub>±9%</sub>** | **47.1 ms <sub>±64%</sub>** | 61.3 ms <sub>±6%</sub> | 179.4 ms <sub>±13%</sub> | 1536.3 ms <sub>±8%</sub> |
| Chain of 1000, 2k write+read | **108.8 ms <sub>±19%</sub>** | **109.3 ms <sub>±20%</sub>** | 113.4 ms <sub>±20%</sub> | 564.8 ms <sub>±28%</sub> | 3706.2 ms <sub>±58%</sub> |
| Create + read 10k sources and 10k derived | **2.52 ms <sub>±118%</sub>** | **2.22 ms <sub>±63%</sub>** | 1.75 ms <sub>±39%</sub> | 14.1 ms <sub>±70%</sub> | 129.4 ms <sub>±62%</sub> |
| 10k writes in one turn, 100 listeners | 78.5 ms <sub>±29%</sub><br><sub>1,000,000 listener calls</sub> | 314 µs <sub>±17%</sub><br><sub>100 listener calls</sub> | 59.1 ms <sub>±56%</sub><br><sub>1,000,000 listener calls</sub> | 805.4 ms <sub>±78%</sub><br><sub>1,000,000 listener calls</sub> | 10.3 ms <sub>±15%</sub><br><sub>100 listener calls</sub> |
| 10k writes in a batch, 100 listeners | 134 µs <sub>±4%</sub><br><sub>100 listener calls</sub> | 134 µs <sub>±4%</sub><br><sub>100 listener calls</sub> | 248 µs <sub>±0%</sub><br><sub>100 listener calls</sub> | 1.46 ms <sub>±15%</sub><br><sub>100 listener calls</sub> | n/a |

riverpod has no batch API (n/a). `orvo (microtask)` delivers effects in a microtask, as the frame-aware scheduler of `OrvoScope` does in apps; that is why it makes 100 listener calls in a write storm where the libraries that notify synchronously make 1,000,000.

## Memory

| Library | Bytes per node |
|---|---|
| orvo | **374** |
| preact_signals | 307 |
| MobX | 755 |
| riverpod | 3784 |

Peak resident memory of a process that builds and reads 10k sources and 10k derived nodes, minus a baseline process, divided by 20k.

## Keyed data and async chains

| Workload | orvo | riverpod |
|---|---|---|
| Watch 10k keys | **11.6 ms <sub>±54%</sub>** | 25.1 ms <sub>±75%</sub> |
| Write their input, 10k keys update | **1.56 ms <sub>±319%</sub>** | 419.1 ms <sub>±11%</sub> |
| Stop watching 10k keys, until released | **4.11 ms <sub>±72%</sub>** | 197.7 ms <sub>±18%</sub> |
| Async chain of 3, 2000 updates awaited | **6.67 ms <sub>±24%</sub>** | 13.7 ms <sub>±9%</sub> |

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
- CI runs the same benchmarks on every pull request and fails if orvo falls far behind preact_signals (time 1.6×, memory 2×) or riverpod (keyed release and async chain) measured on the same machine. Absolute CI times are noisy and only reported.

## Reproduce

```sh
cd packages/orvo_benchmarks
dart run tool/ci_bench.dart --out=/tmp/orvo_bench   # all of the above, with the guards
python3 tool/bench_page.py /tmp/orvo_bench          # this page and the charts
```

The history of every measurement round, with profiling notes and the regressions found along the way, is in [RESULTS.md](RESULTS.md).

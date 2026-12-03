# Benchmarks

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-dark.png">
  <img alt="Benchmark overview: orvo next to preact_signals, MobX and riverpod" src="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-light.png" width="100%">
</picture>

- **Write + read against preact_signals**: diamond 1.37× faster, chain of 1000 level (1.02× its time); 3.2–3.8× faster than MobX, 24–31× faster than riverpod.
- **Keyed data**: releasing 10k watched keys takes 3.12 ms, 51× less than riverpod; a chain of three async values that wait for each other updates 2.1× faster.

Apple M1 (8 cores), Version 27.0.1 (Build 26A434), Dart 3.14.0, AOT, median of 7 rounds after a warm-up, 2026-12-03. Each cell shows the median and, in small type, the spread of the rounds, (max − min) / median: a large spread marks a noisy measurement.

## Core: write, read, create

| Workload | orvo | orvo (microtask) | preact_signals | MobX | riverpod |
|---|---|---|---|---|---|
| Diamond (10 middles), 100k write+read | **42.2 ms <sub>±2%</sub>** | **42.3 ms <sub>±3%</sub>** | 58.0 ms <sub>±8%</sub> | 159.6 ms <sub>±2%</sub> | 1297.6 ms <sub>±4%</sub> |
| Chain of 1000, 2k write+read | **108.5 ms <sub>±15%</sub>** | **105.0 ms <sub>±14%</sub>** | 106.4 ms <sub>±3%</sub> | 343.4 ms <sub>±22%</sub> | 2588.4 ms <sub>±11%</sub> |
| Create + read 10k sources and 10k derived | **1.15 ms <sub>±65%</sub>** | **1.11 ms <sub>±82%</sub>** | 1.01 ms <sub>±31%</sub> | 7.16 ms <sub>±212%</sub> | 64.4 ms <sub>±36%</sub> |
| 10k writes in one turn, 100 listeners | 27.7 ms <sub>±245%</sub><br><sub>1,000,000 listener calls</sub> | 108 µs <sub>±6%</sub><br><sub>100 listener calls</sub> | 34.1 ms <sub>±7%</sub><br><sub>1,000,000 listener calls</sub> | 631.0 ms <sub>±12%</sub><br><sub>1,000,000 listener calls</sub> | 7.23 ms <sub>±12%</sub><br><sub>100 listener calls</sub> |
| 10k writes in a batch, 100 listeners | 121 µs <sub>±76%</sub><br><sub>100 listener calls</sub> | 133 µs <sub>±100%</sub><br><sub>100 listener calls</sub> | 209 µs <sub>±12%</sub><br><sub>100 listener calls</sub> | 1.22 ms <sub>±13%</sub><br><sub>100 listener calls</sub> | n/a |

riverpod has no batch API (n/a). `orvo (microtask)` delivers effects in a microtask, as the frame-aware scheduler of `OrvoScope` does in apps; that is why it makes 100 listener calls in a write storm where the libraries that notify synchronously make 1,000,000.

## Memory

| Library | Bytes per node |
|---|---|
| orvo | **373** |
| preact_signals | 306 |
| MobX | 756 |
| riverpod | 3779 |

Peak resident memory of a process that builds and reads 10k sources and 10k derived nodes, minus a baseline process, divided by 20k.

## Keyed data and async chains

| Workload | orvo | riverpod |
|---|---|---|
| Watch 10k keys | **10.6 ms <sub>±59%</sub>** | 22.6 ms <sub>±68%</sub> |
| Write their input, 10k keys update | **1.40 ms <sub>±176%</sub>** | 313.2 ms <sub>±8%</sub> |
| Stop watching 10k keys, until released | **3.12 ms <sub>±61%</sub>** | 158.0 ms <sub>±10%</sub> |
| Async chain of 3, 2000 updates awaited | **5.35 ms <sub>±4%</sub>** | 11.5 ms <sub>±1%</sub> |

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

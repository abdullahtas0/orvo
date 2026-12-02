# Benchmarks

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-dark.png">
  <img alt="Benchmark overview: orvo next to preact_signals, MobX and riverpod" src="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-light.png" width="100%">
</picture>

- **Write + read against preact_signals**: diamond 1.29× faster, chain of 1000 1.21× its time; 2.8–3.9× faster than MobX, 23–35× faster than riverpod.
- **Keyed data**: releasing 10k watched keys takes 5.37 ms, 34× less than riverpod; a chain of three async values that wait for each other updates 2.2× faster.
- **Where orvo is behind**: chain (1.21× preact_signals' time), creating nodes (1.59× preact_signals' time) and memory (481 against 309 bytes per node).

Apple M1 (8 cores), Version 27.0.1 (Build 26A434), Dart 3.14.0, AOT, median of 7 rounds after a warm-up, 2026-12-02. Each cell shows the median and, in small type, the spread of the rounds, (max − min) / median: a large spread marks a noisy measurement.

## Core: write, read, create

| Workload | orvo | orvo (microtask) | preact_signals | MobX | riverpod |
|---|---|---|---|---|---|
| Diamond (10 middles), 100k write+read | **45.4 ms <sub>±2%</sub>** | **45.6 ms <sub>±4%</sub>** | 58.5 ms <sub>±7%</sub> | 176.7 ms <sub>±73%</sub> | 1592.3 ms <sub>±20%</sub> |
| Chain of 1000, 2k write+read | **130.8 ms <sub>±16%</sub>** | **133.4 ms <sub>±10%</sub>** | 108.1 ms <sub>±3%</sub> | 371.8 ms <sub>±20%</sub> | 3040.6 ms <sub>±12%</sub> |
| Create + read 10k sources and 10k derived | **1.53 ms <sub>±158%</sub>** | **1.55 ms <sub>±106%</sub>** | 963 µs <sub>±75%</sub> | 6.42 ms <sub>±153%</sub> | 55.7 ms <sub>±11%</sub> |
| 10k writes in one turn, 100 listeners | 33.9 ms <sub>±8%</sub><br><sub>1,000,000 listener calls</sub> | 116 µs <sub>±1%</sub><br><sub>100 listener calls</sub> | 35.6 ms <sub>±9%</sub><br><sub>1,000,000 listener calls</sub> | 650.0 ms <sub>±13%</sub><br><sub>1,000,000 listener calls</sub> | 6.17 ms <sub>±17%</sub><br><sub>100 listener calls</sub> |
| 10k writes in a batch, 100 listeners | 128 µs <sub>±3%</sub><br><sub>100 listener calls</sub> | 129 µs <sub>±9%</sub><br><sub>100 listener calls</sub> | 210 µs <sub>±1%</sub><br><sub>100 listener calls</sub> | 1.30 ms <sub>±41%</sub><br><sub>100 listener calls</sub> | n/a |

riverpod has no batch API (n/a). `orvo (microtask)` delivers effects in a microtask, as the frame-aware scheduler of `OrvoScope` does in apps; that is why it makes 100 listener calls in a write storm where the libraries that notify synchronously make 1,000,000.

## Memory

| Library | Bytes per node |
|---|---|
| orvo | **481** |
| preact_signals | 309 |
| MobX | 751 |
| riverpod | 3746 |

Peak resident memory of a process that builds and reads 10k sources and 10k derived nodes, minus a baseline process, divided by 20k.

## Keyed data and async chains

| Workload | orvo | riverpod |
|---|---|---|
| Watch 10k keys | **14.5 ms <sub>±59%</sub>** | 22.3 ms <sub>±71%</sub> |
| Write their input, 10k keys update | **1.17 ms <sub>±342%</sub>** | 363.2 ms <sub>±11%</sub> |
| Stop watching 10k keys, until released | **5.37 ms <sub>±193%</sub>** | 180.0 ms <sub>±14%</sub> |
| Async chain of 3, 2000 updates awaited | **5.53 ms <sub>±9%</sub>** | 12.2 ms <sub>±4%</sub> |

Through each library's public API: orvo's `family` and `def.future`, riverpod's `Provider.autoDispose.family` and `FutureProvider` with `ref.watch(provider.future)`. preact_signals and MobX have no equivalent of either. riverpod recomputes lazily, so its update step also reads every key.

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

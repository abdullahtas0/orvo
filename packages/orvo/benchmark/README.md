# Benchmarks

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-dark.png">
  <img alt="Benchmark overview: orvo next to preact_signals, MobX and riverpod" src="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-light.png" width="100%">
</picture>

- **Write + read against preact_signals**: diamond 1.35× faster, chain of 1000 level (0.97× its time); 3.4–3.8× faster than MobX, 26–32× faster than riverpod.
- **Keyed data**: releasing 10k watched keys takes 3.54 ms, 46× less than riverpod; a chain of three async values that wait for each other updates 2.1× faster.
- **Where orvo is behind**: creating nodes (1.15× preact_signals' time) and memory (375 against 309 bytes per node).

Apple M1 (8 cores), Version 27.0.1 (Build 26A434), Dart 3.14.0, AOT, median of 7 rounds after a warm-up, 2026-12-03. Each cell shows the median and, in small type, the spread of the rounds, (max − min) / median: a large spread marks a noisy measurement.

## Core: write, read, create

| Workload | orvo | orvo (microtask) | preact_signals | MobX | riverpod |
|---|---|---|---|---|---|
| Diamond (10 middles), 100k write+read | **42.9 ms <sub>±1%</sub>** | **43.0 ms <sub>±1%</sub>** | 58.0 ms <sub>±1%</sub> | 161.4 ms <sub>±2%</sub> | 1366.7 ms <sub>±20%</sub> |
| Chain of 1000, 2k write+read | **105.8 ms <sub>±26%</sub>** | **105.1 ms <sub>±14%</sub>** | 108.9 ms <sub>±53%</sub> | 354.7 ms <sub>±4%</sub> | 2708.1 ms <sub>±17%</sub> |
| Create + read 10k sources and 10k derived | **1.12 ms <sub>±227%</sub>** | **1.11 ms <sub>±70%</sub>** | 978 µs <sub>±29%</sub> | 5.75 ms <sub>±127%</sub> | 59.0 ms <sub>±38%</sub> |
| 10k writes in one turn, 100 listeners | 25.8 ms <sub>±4%</sub><br><sub>1,000,000 listener calls</sub> | 107 µs <sub>±3%</sub><br><sub>100 listener calls</sub> | 35.0 ms <sub>±11%</sub><br><sub>1,000,000 listener calls</sub> | 602.3 ms <sub>±12%</sub><br><sub>1,000,000 listener calls</sub> | 6.20 ms <sub>±12%</sub><br><sub>100 listener calls</sub> |
| 10k writes in a batch, 100 listeners | 113 µs <sub>±4%</sub><br><sub>100 listener calls</sub> | 112 µs <sub>±3%</sub><br><sub>100 listener calls</sub> | 202 µs <sub>±1%</sub><br><sub>100 listener calls</sub> | 1.21 ms <sub>±10%</sub><br><sub>100 listener calls</sub> | n/a |

riverpod has no batch API (n/a). `orvo (microtask)` delivers effects in a microtask, as the frame-aware scheduler of `OrvoScope` does in apps; that is why it makes 100 listener calls in a write storm where the libraries that notify synchronously make 1,000,000.

## Memory

| Library | Bytes per node |
|---|---|
| orvo | **375** |
| preact_signals | 309 |
| MobX | 755 |
| riverpod | 3752 |

Peak resident memory of a process that builds and reads 10k sources and 10k derived nodes, minus a baseline process, divided by 20k.

## Keyed data and async chains

| Workload | orvo | riverpod |
|---|---|---|
| Watch 10k keys | **10.2 ms <sub>±66%</sub>** | 21.0 ms <sub>±77%</sub> |
| Write their input, 10k keys update | **1.36 ms <sub>±289%</sub>** | 313.1 ms <sub>±12%</sub> |
| Stop watching 10k keys, until released | **3.54 ms <sub>±106%</sub>** | 163.8 ms <sub>±15%</sub> |
| Async chain of 3, 2000 updates awaited | **5.46 ms <sub>±14%</sub>** | 11.6 ms <sub>±3%</sub> |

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

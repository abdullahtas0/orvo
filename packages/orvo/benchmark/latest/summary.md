<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-dark.png">
  <img alt="Benchmark overview: orvo next to preact_signals, MobX and riverpod" src="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-light.png" width="100%">
</picture>

- **Write + read against preact_signals**: diamond 1.35× faster, chain of 1000 level (0.97× its time); 3.4–3.8× faster than MobX, 26–32× faster than riverpod.
- **Keyed data**: releasing 10k watched keys takes 3.54 ms, 46× less than riverpod; a chain of three async values that wait for each other updates 2.1× faster.
- **Where orvo is behind**: creating nodes (1.15× preact_signals' time) and memory (375 against 309 bytes per node).

<sub>Apple M1 (8 cores), Version 27.0.1 (Build 26A434), Dart 3.14.0, AOT, median of 7 rounds after a warm-up, 2026-12-03. All tables, the method and how to reproduce them: [benchmark page](https://github.com/abdullahtas0/orvo/tree/main/packages/orvo/benchmark).</sub>

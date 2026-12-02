<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-dark.png">
  <img alt="Benchmark overview: orvo next to preact_signals, MobX and riverpod" src="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/overview-light.png" width="100%">
</picture>

- **Write + read**: level with preact_signals (diamond 1.00×, chain 0.99× its time), 2.8–3.2× faster than MobX, 23–25× faster than riverpod.
- **Keyed data**: releasing 10k watched keys takes 5.83 ms, 27× less than riverpod; a chain of three async values that wait for each other updates 2.0× faster.
- **Where orvo is behind**: creating nodes (1.35× preact_signals' time) and memory (370 against 308 bytes per node).

<sub>Apple M1 (8 cores), Version 27.0.1 (Build 26A434), Dart 3.14.0, AOT, median of 7 rounds after a warm-up, 2026-12-02. All tables, the method and how to reproduce them: [benchmark page](https://github.com/abdullahtas0/orvo/tree/main/packages/orvo/benchmark).</sub>

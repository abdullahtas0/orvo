# Benchmark results

Every number here is reproducible with the command next to it. Environment is recorded with each result (ADR-0013). Claims about competitors are added in F0.7, measured with the same workloads.

## Observer hook overhead (INV-50), 2026-12-01

**Question:** do the observer hooks (F0.5) cost anything when no observer is attached?

**Workload** (`graph_workload.dart`): 1000 sources, 1000 derived nodes (each sums two sources), 100 effects (each reads 10 derived nodes), 200,000 writes with synchronous flushing. Median of 7 rounds after a warm-up round.

**Binaries** (AOT, `dart compile exe`):
- F0.4: the same workload compiled against commit `5c98efa`, before the hooks existed.
- Current: `graph_workload_observer.dart`, which picks the observer at run time from a command-line argument. Otherwise the compiler could prove the observer is always null and remove the hooks entirely, which would not represent an app.

**Environment:** Apple M1, macOS 27.0.1, Dart 3.14.0 (stable). The three binaries were run interleaved, three times.

| Binary | Run 1 | Run 2 | Run 3 |
|---|---|---|---|
| F0.4, no hooks | 4172 ns/write | 3982 ns/write | 3984 ns/write |
| Current, hooks, no observer | 4030 ns/write | 3987 ns/write | 4005 ns/write |
| Current, no-op observer (14.6M events) | 5361 ns/write | 5344 ns/write | 5335 ns/write |

**Result:** without an observer, the hooks are within run-to-run noise (about ±0.5%) of the code without hooks. An observer that ignores every event adds about 34%, all of it from creating event objects; it is only paid while DevTools or logging is attached.

**Reproduce:**

```
cd packages/orvo
dart compile exe benchmark/graph_workload_observer.dart -o /tmp/w
/tmp/w none
/tmp/w noop
# Baseline: check out 5c98efa, copy graph_workload.dart into
# packages/orvo/benchmark/ there, then compile and run it.
```

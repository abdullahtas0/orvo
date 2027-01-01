# Benchmark results

Every number here is reproducible with the command next to it. Environment is recorded with each result (ADR-0013). Claims about competitors are added in F0.7, measured with the same workloads.

## Observer hook overhead (INV-50), 2026-12-01

**Question:** do the observer hooks (F0.5) cost anything when no observer is attached?

**Workload** (`graph_workload.dart`): 1000 sources, 1000 derived nodes (each sums two sources), 100 effects (each reads 10 derived nodes), 200,000 writes with synchronous flushing. Median of 7 rounds after a warm-up round.

**Binaries** (AOT, `dart compile exe`):
- F0.4: the same workload compiled against commit `8d62169`, before the hooks existed.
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
# Baseline: check out 8d62169, copy graph_workload.dart into
# packages/orvo/benchmark/ there, then compile and run it.
```

## Comparison with riverpod and preact_signals (F0.7), 2026-12-01

**Code:** `packages/orvo_benchmarks/`. One adapter per library using its idiomatic API (`lib/libs.dart`); adapters are checked for identical results first (`test/adapters_test.dart`).

**Environment:** Apple M1 (8 cores), macOS 27.0.1, Dart 3.14.0, AOT (`dart compile exe`). Median of 5 rounds after a warm-up round; two full runs.

### Performance

| Workload | orvo (sync) | orvo (microtask) | preact_signals 7.0.0 | riverpod 3.5.0 |
|---|---|---|---|---|
| Diamond (10 middles), 100k write+read | 108.7 / 111.5 ms | 108.9 / 111.7 ms | **58.3 / 58.7 ms** | 1322 / 1330 ms |
| Chain of 1000, 2k write+read | 195.2 / 199.8 ms | 196.5 / 198.8 ms | **108.1 / 107.0 ms** | 2711 / 2737 ms |
| Create + read 10k sources and 10k derived (noisy, see below) | 8.6 / 6.0 ms | 4.0 / 3.5 ms | **1.9 / 1.2 ms** | 53.8 / 55.1 ms |
| 10k writes in one turn, 100 listeners | 99.8 ms, 1M calls | **0.18 ms, 100 calls** | 33.4 ms, 1M calls | 6.3 ms, 100 calls |
| 10k writes in a batch, 100 listeners | 0.18 ms, 100 calls | 0.18 ms, 100 calls | 0.20 ms, 100 calls | n/a (no batch API) |

**What this shows:**
- **riverpod:** orvo is 7–14× faster on synchronous write+read and creation.
- **preact_signals:** it is about 1.8× faster than orvo on synchronous write+read. We do not claim to be faster; closing this gap is work package F0.8.
- **Write bursts:** with the microtask scheduler, orvo coalesces 10,000 writes into one notification per listener and is the fastest. With synchronous delivery, both orvo and signals notify on every write.
- **The 10k creation row is noisy:** it varies about 2× between runs, and the two orvo configurations run identical code there. Do not draw conclusions from it.
- **Optimization history:** an earlier orvo version allocated a set and lists on every computation and recompared subscriptions; it measured 195 ms (diamond) and 277 ms (chain). Matching dependencies position by position (ADR-0018 follow-up) brought that to 109 ms and 195 ms.

### Behavior (`bin/correctness.dart`), rechecked 2026-12-02

Each library and scenario runs in its own isolate with a 10-second limit. A library that crashes or never settles is reported in its cell, so the table always finishes. Libraries behave differently in debug and release builds, so the table is run twice:
- **Debug:** `dart run`, JIT. riverpod's `kDebugMode` is true here, as in a Flutter debug build.
- **Release:** `dart compile exe`, AOT, `kDebugMode` false.

| Check | orvo (sync) | orvo (microtask) | preact_signals 7.0.0 | riverpod 3.5.0, debug | riverpod 3.5.0, release |
|---|---|---|---|---|---|
| Glitch-free diamond | ✅ 1 join per write | ✅ | ✅ | ✅ | ✅ |
| No notification for an unchanged result | ✅ | ✅ | ✅ | ✅ | ✅ |
| A → B → A is not a change | ✅ in a batch | ✅ | ✅ in a batch | ❌ 2 notifications (no batch API) | ❌ same |
| Throwing listener isolated | ✅ | ✅ | ✅ | ✅ | ✅ |
| Cycle detected, recovers | ✅ `CycleError` (OV001) | ✅ | ✅ `SignalEffectException` | ✅ `ProviderException` | ❌ **crashes: stack overflow** |
| Listener writes mid-update (riverpod #4808 scenario) | ✅ | ✅ | ✅ | ❌ later updates never delivered, reads throw; then spins at 100% CPU | ✅ |

orvo and preact_signals give the same results in both builds.

**About the #4808 scenario:** a listener of a derived node synchronously writes state that an already-updated node depends on.
- **riverpod 3.5.0 fails it in debug builds only,** with or without `--enable-asserts`. An unrelated listener is never notified again, and reads throw `ProviderException`. Afterwards the process spins at 100% CPU and timers never fire.
- **Release (AOT) builds are not affected.** The failure path is gated on `kDebugMode` (`!dart.vm.product && !profile`), not on assertions. That covers both the same-frame `StateError` in `ProviderScheduler` and `DevtoolObserver`.
- An earlier version of this section said asserts were what mattered. That was wrong; it was corrected here and in the riverpod issue on 2026-12-02.
- **Root cause of the spin, from source:**
  1. `ProviderScheduler._task` completes `_pendingTaskCompleter` before `_performRefresh()`.
  2. When `_performRefresh()` throws, the completer is never cleared.
  3. `RiverpodDevtool.addEvent` (`devtool.dart`, debug only) loops `while (true) { await Future.wait(pending) }` over that permanently completed future. That turns into an endless microtask chain. It was captured with a zone `scheduleMicrotask` hook: 100,000 microtasks, all scheduled from `devtool.dart:203`.

**About the cycle in release builds:** riverpod's cycle checks run only in debug builds. Issue #2336 calls them "circular dependencies asserts". Release builds have no check, so a cycle that appears at runtime is not reported:
- the synchronous read returns a wrong value (`x = 25711` in the minimal repro);
- then a stack overflow escapes from riverpod's scheduler as an unhandled error.

Minimal repro: `packages/orvo_benchmarks/tool/riverpod_cycle.dart` (pure riverpod). orvo detects the cycle with `CycleError` in every build mode.

**Reproduce:**

```
cd packages/orvo_benchmarks
dart test
dart run bin/correctness.dart                          # debug (JIT)
dart compile exe bin/correctness.dart -o /tmp/c && /tmp/c   # release (AOT)
dart compile exe tool/riverpod_cycle.dart -o /tmp/rc && /tmp/rc
dart compile exe bin/compare.dart -o /tmp/compare && /tmp/compare
```

## Memory: 10k sources + 10k derived (F0.7), 2026-12-01

**Method:** each library runs `bin/memory.dart` in its own AOT process (`packages/orvo_benchmarks`). The process builds and reads 10,000 sources and 10,000 derived nodes and keeps them reachable until exit. The maximum resident set size comes from `/usr/bin/time -l`; the `baseline` run, which allocates nothing, is subtracted. There is no portable way to force GC in Dart, so peak RSS per process is used instead of in-process deltas. Three runs each varied by less than 1%. Environment: Apple M1, macOS 27.0.1, Dart 3.14.0.

| Library | Peak RSS | Above baseline (20k nodes) | Per node |
|---|---|---|---|
| preact_signals 7.0.0 | 21.0–21.1 MB | +6.2 MB | ~310 B |
| **orvo** | 24.4–24.8 MB | +9.7 MB | ~485 B |
| riverpod 3.5.0 | 89.9–90.5 MB | +75 MB | ~3.75 KB |

**Change:** before this measurement, orvo used 30.3 MB (+15.5 MB, ~775 B per node). Two allocations were removed:
- the default label string built for every node; labels are now built on first use;
- an empty observer list allocated for every node; it is now allocated on the first observer.

Timing was rechecked afterwards: diamond 108.8 ms, chain 193.6 ms (unchanged); creating 10k + 10k nodes now takes 2.1 ms (was 3.5–8.6 ms).

**Reproduce:**

```
cd packages/orvo_benchmarks
dart compile exe bin/memory.dart -o /tmp/memory
for lib in baseline 0 2 3; do /usr/bin/time -l /tmp/memory $lib; done
```

## Widget rebuild frame timing (0.x P2), 2026-12-01

**Code:** `packages/orvo_flutter_benchmarks/`. There are 1000 cells, each showing its own value through the library's idiomatic widget: `OrvoBuilder`, flutter_riverpod `Consumer`, signals_flutter `SignalBuilder`. Every frame updates every cell, batched where the library supports it. The integration test runs 20 warm-up frames, then traces 120 frames with `traceAction`.

**Environment:** Apple M1, macOS 27.0.1, Flutter 3.50.0, profile mode (`flutter drive --profile -d macos`), three runs.

| Library | Average frame build time, runs 1 / 2 / 3 | p99, runs 1 / 2 / 3 |
|---|---|---|
| orvo | 21.2 / 21.7 / 22.7 ms | 22.8 / 23.4 / 26.6 ms |
| preact_signals 7.1.0 (`SignalBuilder`) | 22.0 / 22.2 / 22.4 ms | 25.7 / 25.8 / 23.8 ms |
| riverpod 3.5.0 (`Consumer`) | 22.9 / 22.6 / 23.3 ms | 26.3 / 26.2 / 26.9 ms |

Rasterizer time was about 1.5 ms for all three. Every frame missed the 16 ms build budget: the workload re-lays out 1000 `Text` widgets per frame by design.

**Result:** in this workload, the libraries do not differ meaningfully. orvo's run-to-run spread overlaps signals, and riverpod is consistently about 3–5% higher. Frame time is dominated by widget rebuild and layout, not by the state library. The core differences measured above (orvo vs signals vs riverpod on write+read) do not show up at the frame level here.

**Method notes:** three setup problems were found and fixed along the way.
- **macOS sandbox:** the debug/profile entitlements needed `network.client`, because `traceAction` connects to the app's own VM service over localhost.
- **Frame policy:** the `benchmarkLive` policy ignores frame requests from `pump()`, so `fullyLive` is used.
- **Traced streams:** tracing the `all` stream let VM API events overflow the timeline buffer and push out the frame events, so only `Dart`, `Embedder` and `GC` are traced.

**Reproduce:**

```
cd packages/orvo_flutter_benchmarks
flutter drive --profile -d macos \
  --driver=test_driver/perf_driver.dart \
  --target=integration_test/rebuild_test.dart
# Summaries: build/rebuild_<library>.timeline_summary.json
```

## F0.8 performance work (in progress), 2026-12-01

**Profiling method:** the AOT `sample` output had no symbols, so the Dart VM's own CPU profiler is used instead. `packages/orvo_benchmarks/tool/profile.dart` connects to a process started with `--observe` and prints functions by exclusive samples. These are JIT profiles; the hot spots carry over, the absolute numbers do not.

```
cd packages/orvo_benchmarks
dart --observe=8181 --disable-service-auth-codes tool/diamond_loop.dart &
dart run tool/profile.dart ws://127.0.0.1:8181/ws 6
```

**Changes driven by the profile:**

| Change | Profile evidence | AOT diamond / chain |
|---|---|---|
| Baseline (F0.7) | — | 195 / 277 ms |
| Position-by-position dependency matching (F0.7) | per-run Set and list allocations | 109 / 194 ms |
| Intrusive computing chain instead of a List | `_GrowableList.length=` and `_shrink` from `removeLast` (~4%) | 99 / 170 ms (together with the next row) |
| `peek()` without a closure | `AllocateClosure1` from `untracked(() => value)` | (combined above) |
| Inline equality, inline dispose check | `InstantiateTypeArgumentsMayShareInstantiatorTA` (~2.6%) | 99.6 / 175.7 ms: no measurable gain |

**Where it stands:** preact_signals measures 58 / 108 ms on the same workloads, so orvo is now about 1.7× / 1.6× slower (it was 3.4× / 2.6× at F0.7's first measurement). Profiles of both libraries on the same loop show:
- **Adapter share:** the benchmark adapter's own closures and casts take roughly half the samples for both libraries.
- **Library share:** signals' own code takes about 40% (`internalRefresh`, `cleanupSources`, `prepareSources`, `needsToRecompute`); orvo's own code takes 50% or more (`_updateIfNeeded`, `_recompute`, `_addDependency`, `_track`).

**Next, structural (target ≤1.2×):**
- one flags integer instead of several booleans and the `_State` enum;
- dependencies as linked edge nodes that carry their version, reused across runs, instead of two parallel lists;
- a single `try/finally` level on the hot path.

This changes the core data structures, so it will be done as a separate step behind the full invariant and property test suites.

## F0.8 round 2: primitive operations, 2026-12-02

`packages/orvo_benchmarks/tool/primitives.dart`, AOT, Apple M1, 5M operations (fan-in: 1M). It splits the composite gap into single operations:

| Operation | orvo | preact_signals 7.0.0 | Ratio |
|---|---|---|---|
| Write an unobserved source | 23 ms | 51 ms | **0.45x** |
| Read a clean derived (untracked) | 14 ms | 21 ms | **0.67x** |
| Write, then read one derived | 323 ms | 167 ms | 1.93x |
| Write one of 10 sources, read the derived | 285 ms | 135 ms | 2.11x |
| Write with an effect observing a derived | 1090 ms | 355 ms | 3.07x |

Changes kept this round (each measured on its own):
- `peek()` no longer clears the active computation in a `try/finally`: nothing is tracked there. Clean reads went from 29 ms to 14 ms.
- A write to a source nobody observes returns right after bumping the global version: there is nothing to mark and nothing to flush. Writes went from 33 ms to 23 ms.

Tried and rejected, because there was no measurable AOT gain:
- inlining tracking into `_recompute` (no generic `_track` call);
- `late T` instead of `T?` for the derived value;
- removing the cycle-chain bookkeeping and its `try/finally`;
- `identical` instead of `==` for equality.

The ablations show the remaining cost is not in one place. It is spread over the recompute and push paths: validation, tracking, subscription lists, and the effect queue. The composite benchmarks therefore barely moved: diamond 99.8 to 97.1 ms, chain about 171 ms. The structural step is next, and it targets the "write, then read" and "observed" rows above:
- one flags int instead of `_State` plus booleans;
- dependency edges as linked nodes that carry the version, instead of parallel lists;
- an intrusive effect queue.

The F0.8 criterion (at most 1.2x on diamond and chain) is **not met yet**.

## F0.8 round 3: AOT profile, 2026-12-02

**Profiling method:** AOT builds are now sampled directly. `tool/aot_profile.sh` (in `packages/orvo_benchmarks`) builds `tool/aot_target.dart` with DWARF debug info and samples it with macOS `sample`. `tool/symbolize.dart` then maps the sampled addresses to Dart functions and lines with `package:native_stack_traces`. This replaces the JIT profiles of round 1, whose hot spots did not match AOT behaviour.

```
cd packages/orvo_benchmarks
tool/aot_profile.sh diamond      # or wr, observed, chain, listeners
```

**Changes kept, in order.** Each was measured on its own: AOT, Apple M1, `tool/primitives.dart` and `bin/compare.dart`.

| Change | Profile evidence | Measured effect |
|---|---|---|
| List fields never hold `const []`: shared, never-mutated growable empty lists instead | 24% of a stale read in non-inlined `List.[]` (two list classes reached the same call sites) | write+read 324 → 215 ms, fan-in 285 → 175 ms, observed 1070 → 627 ms |
| Flush: no list copy per pass, the flush tear-off is cached, the error list is allocated only on error; after an effect run, dependencies are re-validated only if something was written during the run | `List.of`, `AllocateClosure1` and list allocation in `_flush` | observed 627 → 542 ms |
| Pending effects in an intrusive queue (a link field on each computation) instead of a list | `List.clear` dropped the backing store; `_allocateData` and `_shrink` on every flush | observed 542 → 487 ms |
| `kind` is a getter, not a field; one error field instead of error plus stack | per-node fields | peak RSS 22.63 → 22.27 MB |
| Recompute tracks without the generic `_track<R>` call; equality is inlined | `InstantiateTypeArgumentsMayShareInstantiatorTA`, a non-inlined `_equalsValue` (~9%) | write+read 215 → 208 ms; diamond ~67 → ~65 ms |
| `Graph._track` inlined | a separate frame on every tracked read | fan-in 175 → 165 ms, observed 485 → 468 ms |
| Validation tests `is SourceNode` instead of calling the virtual `_refresh` | a dispatch-table call per dependency | write+read 210 → 185 ms, observed 468 → 443 ms, diamond ~66 → ~60 ms |
| The fresh check is inlined at read sites; a source without a pending write is not called | call overhead on clean reads | clean read 13 → 8 ms, fan-in 159 → 149 ms |
| `_changedDependency` inlined: one frame per level instead of two when validation recurses | 27% in its prologue on the 1000-node chain | chain ~118 → ~104 ms, diamond ~60 → ~57.5 ms |

**Tried and rejected:**
- Fixed-length dependency lists: peak RSS rose by about 1 MB, because of the copies made when the lists are built.
- Packing the three booleans of a derived node into one int: no change in peak RSS. Objects are allocated in 16-byte steps.
- Removing the `try/finally` in `_updateIfNeeded`: no gain.

In round 2, tracking without the generic call showed no gain. Re-measured after the list fix, it gave the small gain in the table.

**Result.** Three `bin/compare.dart` runs (each cell is already a median), AOT, Apple M1, macOS 27.0.1, Dart 3.14.0:

| Workload | orvo (sync) | preact_signals 7.0.0 | Ratio | riverpod 3.5.0 |
|---|---|---|---|---|
| Diamond (10 middles), 100k write+read | 57.4–58.8 ms | 58.6–59.1 ms | ~0.98–1.0x | 1350–1456 ms |
| Chain of 1000, 2k write+read | 105.2–107.8 ms | 110.8–112.2 ms | ~0.95x | 2777–2817 ms |
| Create + read 10k sources and 10k derived | 1436–1612 µs | 984–1164 µs | ~1.4x | 54–58 ms |
| 10k writes in one turn, 100 listeners (sync) | 43.3–45.8 ms | 34.7–42.3 ms | ~1.1–1.3x | 5.9–6.6 ms (100 calls) |
| 10k writes in a batch, 100 listeners | 182–201 µs | 196–206 µs | ~0.95x | n/a |

Primitives (`tool/primitives.dart`, one run):

| Operation | orvo | preact_signals 7.0.0 |
|---|---|---|
| Write an unobserved source | 21 ms | 53 ms |
| Read a clean derived | 9 ms | 24 ms |
| Write, then read one derived | 181 ms | 180 ms |
| Write one of 10 sources, read the derived | 147 ms | 147 ms |
| Write with an effect observing a derived | 427 ms | 369 ms |

Memory (`bin/memory.dart`, three runs):

| Library | Peak RSS | Above baseline (14.89–14.99 MB) | Per node |
|---|---|---|---|
| preact_signals 7.0.0 | 21.10–21.20 MB | ~6.2 MB | ~310 B |
| **orvo** | 22.33–22.38 MB | ~7.4 MB | ~370 B |
| riverpod 3.5.0 | 89.98–90.05 MB | ~75 MB | ~3.75 KB |

**F0.8 criterion:** at most 1.2x on diamond and chain, and on memory per node.
- **Diamond and chain: met.** orvo is level with or faster than preact_signals.
- **Memory: met at the limit** (~1.2x).

Still slower than signals:
- creating nodes, ~1.4x;
- one effect over a derived, ~1.16x;
- a synchronous write storm with 100 listeners, up to 1.3x. With `MicrotaskScheduler` that workload makes 100 listener calls instead of 1,000,000 and takes ~0.17 ms.

All invariant and property tests pass on the VM, dart2js, dart2wasm, ddc and Flutter Wasm.

## Simplicity: one feature in three libraries (2026-12-02)

**Code:** `packages/orvo_benchmarks/lib/simplicity/`. A debounced search box is written with orvo, riverpod 3.5.0 and bloc 9.2.1, each in the library's documented idiom:
- **riverpod:** the debounce and cancel recipe from its docs (`riverpod@a16873f97a:website/docs/how_to/cancel/detail_screen_debounce/raw.dart`).
- **bloc:** the `stream_transform` debounce from its search example (`bloc@85beeb3dc2:examples/github_search/common_github_search/lib/src/github_search_bloc/github_search_bloc.dart:7-8`).

**Behavior contract:**
- the query is applied once typing pauses;
- a newer query aborts the request in flight;
- results stay visible while the next query loads;
- an error is shown with the earlier results kept;
- an empty query sends no request.

`test/simplicity_test.dart` runs the same four tests against all three. They pass for each, and removing orvo's abort hook makes the abort test fail.

**Size of the feature code** (non-blank, non-comment lines between the `#region feature` markers; printed by the same test):

| Library | Lines | Types written | Extra packages |
|---|---|---|---|
| orvo | 13 | 0 | 0 |
| riverpod 3.5.0 | 22 | 1 | 0 |
| bloc 9.2.1 | 41 | 3 | 1 (`stream_transform`) |

**What the difference comes from:**
- **orvo:** debouncing is a policy of the action (`Concurrency.debounce`), and the cancel signal is passed straight to the request.
- **riverpod:** waits and checks a dispose flag inside the provider, and turns `onDispose` into an abort.
- **bloc:** needs an event class, a state class, a stream transformer from another package, and an abort completer kept by hand. bloc has no hook to abort I/O when a handler is superseded.

**Limits:**
- One feature, written by the orvo author. Line counts measure the code, not how long the API takes to learn, so no learning-time claim is made.
- The two other implementations follow their own documentation. Improvements to them are welcome as pull requests.

## Round 4 (2026-12-02): current versions, MobX, spread, keyed data and async chains

**What changed in the method**
- **Libraries at their latest versions** (checked on pub.dev the same day): riverpod 3.5.0, preact_signals 7.0.0, bloc 9.2.2. **MobX 2.7.0** is new in the comparison, with its idiomatic API (`Observable`, `Computed`, `reaction`, `runInAction`) and `Computed(keepAlive: true)`: by default MobX does not cache a computed value nothing observes and recomputes it on every read, while the other libraries cache it. The adapter test checks that all five adapters compute the same values first.
- **7 rounds** after a warm-up instead of 5. Each cell shows the median and the spread of the rounds, (max − min) / median, so a noisy measurement is visible as one. `--json` writes every round's statistics; CI keeps them as an artifact.
- **A second benchmark** (`bin/keyed_async.dart`) compares, through the public APIs, orvo's `family` and `def.future` with riverpod's `Provider.autoDispose.family` and `FutureProvider` with `ref.watch(provider.future)`. preact_signals and MobX have no equivalent of either. riverpod recomputes dependents lazily, so its "write" row also reads every key, the work orvo's synchronous listeners do inside the write.

**Environment:** Apple M1 (8 cores), macOS 27.0.1, Dart 3.14.0, AOT.

| Workload | orvo (sync) | orvo (microtask) | preact_signals 7.0.0 | riverpod 3.5.0 | mobx 2.7.0 |
|---|---|---|---|---|---|
| Diamond (10 middles), 100k write+read | 58.2 ms ±5% | 57.9 ms ±23% | 60.6 ms ±7% | 1346.8 ms ±7% | 160.8 ms ±2% |
| Chain of 1000, 2k write+read | 105.4 ms ±2% | 109.3 ms ±35% | 109.8 ms ±5% | 2831.4 ms ±22% | 348.1 ms ±7% |
| Create + read 10k sources and 10k derived | 1312 µs ±90% | 1313 µs ±75% | 967 µs ±77% | 56.8 ms ±47% | 5595 µs ±108% |
| 10k writes in one turn, 100 listeners | 43.4 ms ±2%, 1000000 listener calls | 169 µs ±4%, 100 listener calls | 33.2 ms ±5%, 1000000 listener calls | 6577 µs ±18%, 100 listener calls | 611.7 ms ±17%, 1000000 listener calls |
| 10k writes in a batch, 100 listeners | 178 µs ±5%, 100 listener calls | 177 µs ±4%, 100 listener calls | 214 µs ±16%, 100 listener calls | n/a (no batch API) | 1222 µs ±22%, 100 listener calls |

| Workload | orvo | riverpod 3.5.0 |
|---|---|---|
| Watch 10k keys | 15.9 ms ±53% | 20.8 ms ±48% |
| Write their input, 10k keys update | 1734 µs ±269% | 330.9 ms ±11% |
| Stop watching 10k keys, until released | 6358 µs ±50% | 171.1 ms ±23% |
| Async chain of 3, 2000 updates awaited | 5823 µs ±6% | 11.9 ms ±10% |

**Three quadratic costs found and fixed.** The first run of the keyed benchmark showed orvo releasing 10k keys in 312 ms, twice riverpod's time. Profiling by elimination found three separate causes:
1. A node's observer list removed entries with `List.remove`, which shifts the rest. All 10k keys depended on one node, so releasing them was O(n²). Now the last observer is swapped into the hole, and nodes with more than 32 observers keep an index of positions, built on the first removal, so a removal is O(1). Small lists are unchanged.
2. `container.listen` kept its listeners in a list and removed each with `List.remove`. It is a set now.
3. The release loop took `first` from a `LinkedHashSet` and removed it, which walks over the holes earlier removals leave. It takes whole batches now. Releases made together also apply their unsubscriptions in one pass per shared node (`Graph.bulkUnsubscribe`).

| Release 10k keys | Before | After |
|---|---|---|
| orvo | 312–324 ms | 6.4 ms |
| riverpod 3.5.0 (same run) | 157–164 ms | 171 ms |

At 20k keys orvo's release took 20 ms (riverpod: 730 ms; its cost grows quadratically too). A property test with random subscribe and unsubscribe sequences around the 32-observer threshold covers the index, and fails if the index is not kept up to date.

**Effect on the hot paths:** diamond 57.0–57.2 ms before and 58.2–58.3 ms after in alternating runs (+2%, inside the ±5% spread); chain unchanged (104–111 ms before, 104 ms after).

**Scaling (checked for 1.0.1):** medians from 10k to 20k keys grew 2.2–3.7×, which looked superlinear. The minimum of 7 rounds per size, which filters out GC rounds, is flat per key (`tool/keyed_scaling.dart`):

| Keys | Watch, per key | Write, per key | Release, per key |
|---|---|---|---|
| 5,000 | 0.77 µs | 0.16 µs | 0.56 µs |
| 10,000 | 1.50 µs | 0.13 µs | 0.56 µs |
| 20,000 | 1.63 µs | 0.17 µs | 0.65 µs |
| 40,000 | 1.64 µs | 0.22 µs | 0.80 µs |

The costs are linear. The step between 5k and 10k for watching is a memory and cache threshold, and the medians grew faster because more rounds hit a GC.

**MobX in short:** about 2.8× slower than orvo on the diamond, 3.3× on the chain, 4.3× on creation, and 756 bytes per node against orvo's 371 (peak RSS, same method as above). A synchronous write storm makes 1,000,000 reaction calls in 612 ms; inside `runInAction` it makes 100.


## Round 5 (2026-12-02): `query` against riverpod, cached_query and fquery

`query` (ADR-0023) against riverpod 3.5.0 and the two query packages for Dart, cached_query 3.7.1 and fquery_core 3.1.0 (fquery's core, without the hooks). Code: `packages/orvo_benchmarks/query_compare/`. It is outside the workspace: fquery_core lists the code generator `freezed` as a runtime dependency, which pins analyzer below what current `package:test` needs.

**Behavior** (`test/query_scenarios_test.dart`, real time; stale time 300 ms, cache time 1 s, 3 retries 50 ms apart):

| Scenario | orvo | riverpod 3.5.0 | cached_query 3.7.1 | fquery_core 3.1.0 |
|---|---|---|---|---|
| 3 watchers of one key at once: backend calls | 1 | 1 | 1 | 1 |
| Watched again while fresh | 1 call | 2 calls (no stale time, #1664) | 1 call | 1 call |
| Watched again after the stale time | 2 calls | 2 calls | 2 calls | 2 calls |
| Back online, stale and watched | reloads | no trigger | reloads | no trigger |
| Invalidated while watched | reloads | reloads | reloads | reloads |
| The only watcher leaves during a retry wait: calls in the next 500 ms | 0 | 0 | 3 | 0 |

cached_query's retry loop stops only when the query is deleted (`cached_query@3.7.1:lib/src/query/query_controller.dart:258-296`). orvo had the same gap until the property test for INV-37 found it, before release: a retry that comes due while nothing watches waits for the next watcher.

**Performance** (`bin/query_bench.dart`, AOT, 7 rounds after a warm-up; the backend answers on the next microtask, so the times are the libraries' own work). riverpod has no stale time, so its keys use `ref.keepAlive()`: kept means never refetched, which is a cache hit too.

**Environment:** Apple M1 (8 cores), macOS 27.0.1, Dart 3.14.0, AOT.

| Workload | orvo | riverpod 3.5.0 | cached_query 3.7.1 | fquery_core 3.1.0 |
|---|---|---|---|---|
| Watch 1000 fresh keys again (cache hit) | 0.83 ms ±29%, 0 calls | 0.72 ms ±147%, 0 calls | 2.81 ms ±21%, 0 calls | 1.38 ms ±17%, 0 calls |
| 1000 watchers of one key start at once | 0.80 ms ±60%, 1 call | 0.78 ms ±32%, 1 call | 2.16 ms ±30%, 1 call | 10.24 ms ±36%, 1 call |
| Invalidate 1000 watched keys, until all reloaded | 1.52 ms ±27%, 1000 calls | 2.87 ms ±43%, 1000 calls | 2.94 ms ±57%, 1000 calls | 841.81 ms ±1%, 1000 calls |

Three runs gave the same picture. orvo and riverpod are level on the first two rows, which are inside each other's spread; orvo also keeps a stale time and a cache-time timer per key there. On invalidation orvo is about 2× faster than riverpod and cached_query.

- **Why 1000 keys, not 10k:** fquery_core subscribes every observer to the whole cache and notifies all of them on every change. Loading 10k keys runs about 10⁸ callbacks in one burst of microtasks; it did not finish in minutes.
- **fquery's invalidation:** `invalidateQueries` scans every query and serializes its key to compare (`fquery_core@3.1.0:lib/src/query_cache.dart:290-301`), so invalidating 1000 keys one by one is quadratic.

**Cost of the change on the hot paths.** The release adds a guard against a definition re-entering its own creation and the query hooks. HEAD and the change, alternating, AOT, same machine: diamond 57.7 → 57.3 ms, chain 105.8 → 104.3 ms, creation 1323 → 1379 µs (±33–145% spread), keyed watch, write, release and the async chain within 0–4%. Every difference is inside the spread.

**CI guard:** the benchmark job runs `query_bench --guard`. It fails if orvo makes a different number of backend calls than 0, 1 and 1000, or if an orvo time is more than 5× riverpod's in the same run.

## Round 6 (2026-12-02): core v2 (ADR-0024), the community reactivity suite, alien_signals

**What changed in the method**
- **A benchmark we did not write.** The Dart port of the JS reactivity benchmark (`medz/dart-reactivity-benchmark`, MIT, commit 03663d6) is in `packages/orvo_benchmarks/reactivity_suite`:
  - 35 tests (kairo, mol, S, cellx, dynamic graphs);
  - every library at its current version;
  - orvo added twice: its core graph, and its public API (`state`/`derived` read with `container.watch`, which is `ref.watch` inside a computation).
  - `python3 run.py` compiles each library, runs every library once per round in turn (so slow periods fall on all of them alike), and keeps the median of the rounds.
  - The suite's own README calls it a casual reference, not a rigorous comparison; we use it next to our own benchmarks, not instead of them.
- **alien_signals 2.5.0** joins compare.dart and memory.dart. It is the fastest Dart signals library in that suite,.
- **A quiet machine.** The first run of this round was distorted by an Android emulator left running in the background (load average 17; every library but the first in each round slowed by 1.5–2.4×). It was stopped, and everything below was measured again with nothing else running (load average 3).
- **Before and after in the same rounds.** The pre-change core (`main`) ran as a separate library next to the new one.

**Environment:** Apple M1 (8 cores), macOS 27.0.1, Dart 3.14.0, AOT.

**Community suite**, 3 rounds, total of the 35 medians:

| Rank | Library | Total | vs fastest |
|---|---|---|---|
| 1 | alien_signals 2.5.0 | 2.47 s | 1.00× |
| 2 | **orvo, core graph** | **2.89 s** | 1.17× |
| 3 | state_beacon_core 3.1.5 | 3.07 s | 1.24× |
| 4 | solidart 2.8.6 | 3.74 s | 1.51× |
| 5 | **orvo, public API** | **4.31 s** | 1.74× |
| 6 | orvo before this change, core graph | 7.13 s | 2.88× |
| 7 | mobx 2.7.0 | 7.94 s | 3.21× |
| 8 | preact_signals 7.0.0 | 9.22 s | 3.73× |
| 9 | signals_core 7.0.0 | 9.50 s | 3.84× |
| 10 | orvo before this change, public API | 11.69 s | 4.73× |

All 35 tests pass for every library. Every cell: `reactivity_suite/results/report.md`; every round: `results.json`.

- **The change:** the core is 2.47× faster, the public API 2.71×.
- **Where orvo is still behind alien_signals (core):** 29 of the 35 tests. The largest gaps:
  - cellx5000 2.51×, unstable 1.97×, avoidablePropagation 1.51×;
  - the large dynamic graph 1.38×, broadPropagation 1.31×, deepPropagation 1.28×;
  - mux 1.26×, diamond 1.25×.
- **Where orvo is ahead (core):** six tests:
  - computed fan-in and fan-out: comp_2to1, comp_4to1, comp_1to2, comp_1to4;
  - two dynamic graphs: 10x10 and 100x15.

**Our own benchmarks** (compare.dart, 7 rounds):

| Workload | orvo (sync) | preact_signals 7.0.0 | alien_signals 2.5.0 | riverpod 3.5.0 | mobx 2.7.0 |
|---|---|---|---|---|---|
| Diamond (10 middles), 100k write+read | **45.4 ms** ±2% | 58.5 ms ±7% | 52.6 ms ±11% | 1592.3 ms ±20% | 176.7 ms ±73% |
| Chain of 1000, 2k write+read | 130.8 ms ±16% | 108.1 ms ±3% | **83.0 ms** ±5% | 3040.6 ms ±12% | 371.8 ms ±20% |
| Create + read 10k sources and 10k derived | 1534 µs ±158% | 963 µs ±75% | **848 µs** ±78% | 55.7 ms ±11% | 6421 µs ±153% |
| 10k writes in one turn, 100 listeners | 33.9 ms ±8% | 35.6 ms ±9% | **23.5 ms** ±10% | 6165 µs ±17% (100 calls) | 650.0 ms ±13% |
| 10k writes in a batch, 100 listeners | 128 µs ±3% | 210 µs ±1% | **108 µs** ±4% | n/a | 1304 µs ±41% |

Peak memory per node (20k nodes): orvo 481 bytes, preact_signals 309, alien_signals 256, mobx 751, riverpod 3746.

**What the change cost** (round 4 to now):
- the diamond went from 57 to 45 ms;
- the chain from 105 to 131 ms;
- creating 20k nodes from 1.36 to 1.53 ms;
- memory from 366 to 481 bytes per node.

The last three are the price of keeping read nodes linked: a write in a chain both marks and validates, and every linked node carries a list of observers (ADR-0024, "Sonuç"). They are targets of the 1.2 rewrite.

**Query workloads** (`query_compare/bin/query_bench.dart`; the two short workloads now run 20 times per round):

| Workload | orvo | riverpod 3.5.0 | cached_query 3.7.1 | fquery_core 3.1.0 |
|---|---|---|---|---|
| Watch 1000 fresh keys again (cache hit), 20 times | 3.87 ms ±30% | 3.93 ms ±17% | 27.98 ms ±18% | 35.08 ms ±8% |
| 1000 watchers of one key start at once, 20 keys | 4.26 ms ±8% | **3.54 ms** ±5% | 10.12 ms ±8% | 203.97 ms ±4% |
| Invalidate 1000 watched keys, until all reloaded | **0.93 ms** ±9% | 1.26 ms ±47% | 1.39 ms ±55% | 1054.61 ms ±4% |

Before the query-path work, re-watching was 2.5× slower than riverpod (8.9 ms). Three changes fixed it:
- **Bookkeeping in the node:** the container keeps its per-node bookkeeping in the node, not in maps.
- **Fewer timers:** keys released together share one cache-time timer.
- **No rebuilds:** `Family.call` reuses the definition built for a recent key instead of running the builder again.

**What the README shows.** The README and pub.dev summary compare orvo with preact_signals, MobX and riverpod, as before. alien_signals is measured and reported here and in the suite's results, but is not in the README summary.

## Round 7 (2026-12-03): core v3 (ADR-0025), dependency links

**What changed:** each dependency is one link object in two doubly linked lists (the dependent's dependencies, the dependency's dependents), instead of parallel lists of nodes and versions. The goal was to undo what core v2 cost in memory, the chain and creation (round 6).

**Rivals.** From this round on, the comparisons that matter are riverpod, bloc, mobx and provider. alien_signals and the other signals libraries stay in the tables as measured, but orvo no longer aims to beat them. bloc and provider are not in the timing benchmarks yet: their update models (streams; the widget tree) need a Flutter benchmark, so no timing claim is made against them.

**Environment:** Apple M1 (8 cores), macOS 27.0.1, Dart 3.14.0, AOT, load average 2.

**Community suite**, 3 rounds, total of the 35 medians:

| Rank | Library | Total | Round 6 |
|---|---|---|---|
| 1 | alien_signals 2.5.0 | 2.36 s | 2.47 s |
| 2 | **orvo, core graph** | **2.67 s** | 2.89 s |
| 3 | state_beacon_core 3.1.5 | 2.94 s | 3.07 s |
| 4 | solidart 2.8.6 | 3.67 s | 3.74 s |
| 5 | **orvo, public API** | **3.79 s** | 4.31 s |
| 6 | mobx 2.7.0 | 7.81 s | 7.94 s |
| 7 | signals_core 7.0.0 | 8.69 s | 9.50 s |
| 8 | preact_signals 7.0.0 | 8.88 s | 9.22 s |

All 35 tests pass for every library. The other libraries also moved by 1–9% between the two days, so compare orvo with them within one round, not across rounds: the core went from 1.17× to 1.14× alien_signals' time, the public API from 1.74× to 1.61×. Against mobx, the core is 2.9× faster and the public API 2.1×.

**Our own benchmarks** (compare.dart, 7 rounds):

| Workload | orvo (sync) | Round 6 | preact_signals 7.0.0 | alien_signals 2.5.0 | riverpod 3.5.0 | mobx 2.7.0 |
|---|---|---|---|---|---|---|
| Diamond (10 middles), 100k write+read | **43.6 ms** ±8% | 45.4 ms | 59.9 ms ±7% | 52.2 ms ±2% | 1328.7 ms ±3% | 163.0 ms ±9% |
| Chain of 1000, 2k write+read | 118.9 ms ±38% | 130.8 ms | 131.4 ms ±15% | **86.1 ms** ±9% | 2624.2 ms ±9% | 337.5 ms ±0% |
| Create + read 10k sources and 10k derived | 1096 µs ±200% | 1534 µs | 963 µs ±34% | **835 µs** ±140% | 55.5 ms ±24% | 5569 µs ±115% |
| 10k writes in one turn, 100 listeners | 25.4 ms ±3% | 33.9 ms | 33.1 ms ±2% | **22.2 ms** ±0% | 6166 µs ±10% (100 calls) | 595.2 ms ±4% |
| 10k writes in a batch, 100 listeners | 112 µs ±2% | 128 µs | 205 µs ±1% | **101 µs** ±1% | n/a | 1206 µs ±16% |

The chain and creation rows have a wide spread (±38%, ±200%); their direction matches three earlier quick runs (chain 113–119 ms, creation 1.1–1.2 ms).

Peak memory per node (20k nodes, 3 runs, baseline subtracted): orvo 376 bytes (round 6: 481), preact_signals 310, alien_signals 261, mobx 756, riverpod 3754.

**Keyed and async workloads** (keyed_async.dart; round 4 values in brackets): watch 10k keys 9.8 ms (15.9), write their input 1.4 ms (1.7), stop watching until released 3.0 ms (6.4), async chain of 3 5.7 ms (5.8). riverpod: 21.3 ms, 329 ms, 157 ms, 12.4 ms.

**Query workloads** (query_bench, `--guard` passes): cache hit 3.65 ms (riverpod 5.70), 1000 watchers of one key 4.63 ms (riverpod 3.25; both spreads ±27–72%), invalidate 1000 keys 1.16 ms (riverpod 4.37).

**Against riverpod and mobx**, the libraries in the timing benchmarks that orvo competes with: orvo is ahead in every row of compare.dart except "10k writes in one turn", where riverpod notifies a listener once per turn (100 calls) and orvo's sync scheduler notifies on every write (1,000,000 calls); orvo's microtask scheduler does the same work as riverpod in 106 µs. In the community suite riverpod is not included (the suite has no adapter for it).

## Round 8 (2026-12-03): Flutter widgets, with bloc and provider

> **Corrected in [round 18](#round-18-2027-01-01-all-writes-timed-and-the-clock-of-the-phone):** the 100-writes numbers of bloc with one list are too low. Most of its work was not timed (#129). The other numbers are not affected.

**Why:** bloc and provider were missing from the timing benchmarks. Their update models need Flutter: bloc delivers state on a stream, and provider notifies through the widget tree. So all five libraries now run the same app in `packages/orvo_flutter_benchmarks`.

**The app.** There are 1000 cells, each showing its own value, written the way each library's docs model a list:

| Library | State | Widget per cell |
|---|---|---|
| orvo | a `state` per cell | `OrvoBuilder` + `ref.watch` |
| riverpod 3.5.0 | a `StateProvider` per cell | `Consumer` + `ref.watch` |
| signals_flutter 7.1.0 | a `signal` per cell | `SignalBuilder` |
| flutter_bloc 9.1.2 | one `Cubit<List<int>>`; every change emits a new list | `BlocSelector` |
| provider 6.1.5+1 | one `ChangeNotifier` holding the list | `Selector` |

**Workloads, per frame:**
- **all:** every cell is written, batched where the library can.
- **one:** one cell is written.
- **100 writes:** 100 separate writes to different cells, not batched, like events arriving one by one.

**What is measured:**
- **Writes:** the update call plus the microtasks it queued, timed with a stopwatch before each frame. bloc delivers state changes in a microtask, so this includes its delivery.
- **Build:** the frame's build time on the UI thread, from the timeline.

Each test has 20 warm-up frames, then 120 traced frames.

**Environment:**
- Apple M1, macOS 27.0.1, Flutter 3.50.0, profile mode (`flutter drive --profile -d macos`).
- 3 runs; each cell below is the median of the three per-run averages.
- Spotlight indexing used about one core during the runs. Every library ran under the same conditions within a run.
- Frame build times are higher than in the 2026-12-01 table (32 vs 21 ms for "all"), which had no indexing running. Compare libraries within this table, not across days.

| Workload | Library | Writes (ms) | Build (ms) | Writes + build (ms) |
|---|---|---|---|---|
| all | **orvo** | 0.31 | 31.90 | **32.23** |
| all | signals | 0.34 | 32.25 | 32.59 |
| all | provider | 0.05 | 33.00 | 33.06 |
| all | bloc | 0.52 | 34.07 | 34.70 |
| all | riverpod | 2.09 | 35.26 | 37.40 |
| one | riverpod | 0.03 | 4.16 | 4.19 |
| one | signals | 0.02 | 4.19 | 4.21 |
| one | orvo | 0.03 | 4.25 | 4.28 |
| one | provider | 0.02 | 4.57 | 4.59 |
| one | bloc | 0.69 | 4.11 | 4.82 |
| 100 writes | **orvo** | 0.05 | 6.36 | **6.40** |
| 100 writes | signals | 0.06 | 6.65 | 6.72 |
| 100 writes | riverpod | 0.29 | 7.18 | 7.47 |
| 100 writes | provider | 0.03 | 7.76 | 7.79 |
| 100 writes | bloc | 6.18 | 8.14 | 14.33 |

**Reading:**
- **all:** layout of 1000 `Text` widgets dominates. orvo has the lowest total:
  - 3% below provider;
  - 7% below bloc;
  - 16% below riverpod, whose 1000 unbatched writes cost 2 ms.
- **one:** no meaningful difference except bloc. orvo, riverpod and signals are within each other's run-to-run spread. bloc pays 0.7 ms per write: it copies the 1000-item list and runs all 1000 selectors.
- **100 writes:** here the update model shows:
  - **bloc:** 2.2× orvo's time. Each emit copies the list, and every `BlocSelector` runs its selector in its stream listener for every state (`flutter_bloc@9.1.2:lib/src/bloc_selector.dart:116-118`): 100 × 1000 selector calls per frame. The timeline had 102 of bloc's 120 frames in every run. bloc did draw all 120: the engine's `FrameTiming` reports every one (checked on 2026-12-31, `benchmark.yml`), so the timeline lost them.
  - **provider:** writes are cheap, but each notification makes every `Selector` element rebuild and rerun its selector (`provider@6.1.5+1:lib/src/selector.dart:75`), so its build is 22% above orvo's.
  - **riverpod:** 17% above orvo.
- **The limits:**
  - bloc and provider could also give each cell its own cubit or notifier; that is not how their docs model a list, so it was not measured.
  - The differences in "all" and "one" are small next to the frame; only "100 writes" separates the libraries clearly.

**Reproduce:**

```
cd packages/orvo_flutter_benchmarks
flutter drive --profile -d macos \
  --driver=test_driver/perf_driver.dart \
  --target=integration_test/rebuild_test.dart
python3 tool/frame_report.py build
```

CI runs the same test on Linux (xvfb) and writes the table to the job summary.

## Round 9 (2026-12-03): the cost of `paged` (ADR-0026)

**Code:** `packages/orvo_benchmarks/bin/paged.dart`.
- Pages of 20 items. The backend answers at once, so the times are orvo's own work: the list copy, the state writes, the notification and the `await` of `loadMore`.
- One listener watches the list.
- "At ~N items": the list is filled to N items, then 200 more pages are added and timed. So the list grows from N to N + 4000 during the measurement.

**Environment:** Apple M1, macOS 27.0.1, Dart 3.14.0, AOT, median of 7 rounds after a warm-up.

| Workload | Time |
|---|---|
| One page of 20 at ~1,000 items | 61.9 µs |
| One page of 20 at ~10,000 items | 212.6 µs |
| One page of 20 at ~50,000 items | 1640.3 µs |
| 500 pages one after another, up to 10,000 items | 45.4 ms |

**Reading:**
- **Cost grows with the list.** Each page builds a new unmodifiable list of every item, so the cost per page grows linearly with the list's length.
- **At 10k items** a page costs 0.2 ms.
- **At 50k items** it costs 1.6 ms, a tenth of a 60 Hz frame.
- **If lists that long become common,** a chunked list (one array per page) would make adding a page constant time. It is not done now because nothing has measured a need.

## Round 10 (2026-12-03): `persisted` next to hydrated_bloc (ADR-0028)

**Code:** `packages/orvo_benchmarks/bin/persist.dart`.
- Both libraries write to an in-memory store that counts writes, so the numbers are the libraries' own work.
- hydrated_bloc 11.0.1 uses a `HydratedCubit` whose `toJson` returns the list.
- orvo uses a `persisted` list with a JSON codec and a 50 ms debounce.

**Environment:** Apple M1, macOS 27.0.1, Dart 3.14.0, AOT, median of 7 rounds after a warm-up. Two runs gave the same picture.

| Workload | orvo | hydrated_bloc 11.0.1 |
|---|---|---|
| 1000 changes to a 100-item list, main-thread time | 0.16–0.18 ms | 27.9–28.4 ms |
| Store writes for those changes | 1 | 1000 |
| Restore 1.03 MB of JSON at start | 11.4–11.6 ms | n/a |

**Reading:**
- **hydrated_bloc** serializes the state and writes it on every change (`hydrated_bloc@11.0.1:lib/src/hydrated_bloc.dart:216-227`), so 1000 changes are 1000 `toJson` calls and 1000 writes.
- **orvo** debounces, so the burst is one write. The main-thread time above does not include that write's single encode, which runs once after the burst.
- **Restoring 1 MB** takes 11.5 ms on an M1, about two-thirds of a 60 Hz frame at startup, and longer on a phone.
  - For values that large, the codec can be asynchronous and decode in an isolate (Flutter's `compute`); the guide says so, and the tests cover asynchronous codecs.
  - hydrated_bloc's storage keeps decoded maps in hive, so it has no text to decode at this point; its cost moves to opening the box, which this benchmark does not measure.
- **Migration:** hydrated_bloc has no schema versions (#4639). Its `_migration` moves hive storage formats (`hydrated_storage.dart:115`). There is no behavior to compare it on, so the migration tests are orvo's own (`test/persist/persist_test.dart`).

## Round 11 (2026-12-03): the 1.2.0 release measurement

`tool/ci_bench.dart` on the release commit; it feeds the README chart and the benchmark page (`benchmark/latest/`).

**Environment:** Apple M1, macOS 27.0.1, Dart 3.14.0, AOT, median of 7 rounds.
- Load average 5.3 at the start, against 2–3 for round 7. A browser and the editor were running; no emulator.
- The numbers agree with round 7 within its spread: diamond 42.9 ms (round 7: 43.6), 10k writes in one turn 25.8 ms (25.4), memory 375 bytes per node (376).

| Workload | orvo (sync) | preact_signals 7.0.0 | alien_signals 2.5.0 | riverpod 3.5.0 | mobx 2.7.0 |
|---|---|---|---|---|---|
| Diamond (10 middles), 100k write+read | 42.9 ms ±1% | 58.0 ms ±1% | 52.7 ms ±3% | 1366.7 ms ±20% | 161.4 ms ±2% |
| Chain of 1000, 2k write+read | 105.8 ms ±26% | 108.9 ms ±53% | 83.2 ms ±11% | 2708.1 ms ±17% | 354.7 ms ±4% |
| Create + read 10k sources and 10k derived | 1124 µs ±227% | 978 µs ±29% | 844 µs ±138% | 59.0 ms ±38% | 5748 µs ±127% |

**Chain of 1000:**
- It reads as level with preact_signals (0.97×), and the README summary says so.
- Both spreads are wide (±26%, ±53%). Round 7 measured 118.9 ms, so the chain is between 1.0's 105 ms and round 7's number, not clearly better.

## Round 12 (2026-12-03): the 1.3.0 release measurement

`tool/ci_bench.dart` on the release commit. It feeds the README chart and the benchmark page.

**Environment:** Apple M1, macOS 27.0.1, Dart 3.14.0, AOT, median of 7 rounds, load average 1.8 (quiet, no emulator).

**Results** (1.3.0 does not change the core; round 11 in brackets):
- diamond 42.2 ms (42.9)
- chain of 1000 108.5 ms (105.8)
- creating 20k nodes 1153 µs (1124)
- memory 373 bytes per node (375)
- releasing 10k keys 3.1 ms (3.5)
- async chain of 3 5.4 ms (5.5)

**Against the others:** diamond 1.37× faster than preact_signals, 3.8× faster than MobX, 31× faster than riverpod. The chain of 1000 is level with preact_signals (1.02×, spreads ±14–15%).

## Round 13 (2026-12-03): the 1.4.0 release measurement, subtree scopes

`tool/ci_bench.dart` on the release commit. It feeds the README chart and the benchmark page, and now includes `bin/scopes.dart` (ADR-0031).

**Environment:** Apple M1, macOS 27.0.1, Dart 3.14.0, AOT, median of 7 rounds.

**The core with no scope** (round 12 in brackets):
- diamond 45.7 ms ±9% (42.2)
- chain of 1000 108.8 ms ±19% (108.5)
- memory 374 bytes per node (373)
- async chain of 3 6.7 ms (5.4)
- releasing 10k keys 4.1 ms ±72% (3.1)

**Subtree scopes against riverpod 3.5.0's scoped providers** (1000 rows, each in a scope overriding its item). A correctness gate runs first: both libraries produce the same values, and the value every row shares is computed once.

| Workload | orvo | riverpod 3.5.0 |
|---|---|---|
| Mount 1000 row scopes | 5.58 ms ±58% | 7.72 ms ±80% |
| Select 100 times, 1000 rows current | 17.54 ms ±43% | 557.95 ms ±27% |
| Unmount 1000 row scopes | 2.32 ms ±45% | 8.30 ms ±27% |

- **Same order on CI:** the PR #21 run on GitHub's Linux runner gave select 14.9 ms against 679 ms, and unmount 3.2 ms against 9.8 ms.
- **Mounting:** 1.4× faster than riverpod.
- **Unmounting:** riverpod removes each disposed child container from its parent's `List` of children (`riverpod@3.5.0:lib/src/core/provider_container.dart:1100, 1388`), so disposing rows one by one is quadratic.
- **Selection:** riverpod's time grows faster than linear with the number of rows (400 → 800 rows: ×2.6 to ×3.5).

## Round 14 (2026-12-04): the 1.5.0 release measurement

`tool/ci_bench.dart` on the release commit. 1.5 adds DevTools features and `history`, `optimisticAll` and `listenable`; the core's write and compute paths keep the same shape.

**Environment:** Apple M1, macOS 27.0.1, Dart 3.14.0, AOT, median of 7 rounds.

**Results** (round 13 in brackets):
- diamond 49.5 ms (45.7)
- chain of 1000 114.9 ms (108.8)
- creating 20k nodes 1105 µs
- memory 372 bytes per node (374)
- 1000 row scopes against riverpod 3.5.0: select 15.9 ms against 499.5 ms (31×), unmount 2.1 ms against 7.3 ms, mount 4.7 ms against 6.3 ms.

## Round 15 (2026-12-04): a whole feature from a real app, in three libraries

`packages/orvo_benchmarks/lib/torture/`, checked by `test/torture_test.dart`.

**The feature:** a story feed.
- Debounced search; a newer query aborts the one in flight, and its result never shows.
- Infinite scroll: no double load, the end is known, a new query starts again.
- A like shown at once in the detail and the list row, rolled back in both with the error when the server refuses.
- Likes made offline: shown, stored, sent when the connection returns, also after a restart.
- After process death: the same query and the same open story.

**Method:**
- Each library is written in its documented idiom, with its sources cited in the file:
  - riverpod's debounce recipe and its experimental `persist`;
  - bloc's search example with `stream_transform`, `bloc_concurrency` and `hydrated_bloc`.
- One behavior test of eight scenarios runs against the three, with a fake backend whose latency, failures and connection the test controls. A restart drops everything in memory and keeps the backend and the device storage.

**Results:** all three pass all eight scenarios.

| Library | Lines | Types written | Extra packages |
|---|---|---|---|
| orvo | 57 | 0 | 0 |
| riverpod 3.5.0 | 181 | 7 | 0 |
| bloc 9.2.1 | 223 | 12 | 3 |

**Notes:**
- Lines are non-blank, non-comment lines of the feature region, counted by the test (same rule as the simplicity round).
- riverpod and bloc have no offline queue and no state restoration, so those parts are hand-written there: in riverpod as persisted notifiers, in bloc as hydrated cubits.
- orvo's list holds ids and each row reads the story's `query`, so the detail and the row cannot disagree. The other two keep the rows in the list's state and update them on a like.
- orvo's `paged` does not reload on reconnect by itself (unlike `query`), so its fetch watches `online`, one line. The other two do the same by hand.
- **2026-12-31 (#107):** orvo's feature is 50 lines. The queued like declares what it changes (`queued(changes:)`, ADR-0054), so the definition that computed the waiting like by hand is gone. The same eight scenarios pass; the other two are unchanged.

## Round 16 (2026-12-31): orvo, bloc and riverpod on GitHub's machine

> **Corrected in [round 18](#round-18-2027-01-01-all-writes-timed-and-the-clock-of-the-phone):** the 100-writes numbers of bloc with one list are too low. Most of its work was not timed (#129). The other numbers are not affected.

The first full run of the public benchmark (`.github/workflows/benchmark.yml`, design: `specs/001-public-benchmark`). The page on the [`benchmark-results`](https://github.com/abdullahtas0/orvo/tree/benchmark-results) branch is replaced every week; this round keeps the first result: [run 52947156957](https://github.com/abdullahtas0/orvo/actions/runs/52947156957).

**What is new against round 8:** a baseline without a package, a `Cubit` per cell next to the `Cubit` with the list, riverpod's `Notifier` instead of `StateProvider`, 10 runs in a balanced order, and every frame's build time from the engine.

**Environment:** AMD EPYC 9V74 (4 cores), Linux desktop, profile mode, Flutter 3.50.4, orvo 1.13.0, flutter_riverpod 3.5.0, flutter_bloc 9.1.4.

**Added to plain Flutter per frame**, mean of the paired differences with the 95% confidence interval, in ms:

| Library | 100 separate writes | One cell | Every cell |
|---|---|---|---|
| orvo | +0.17 ±0.13 | +0.01 ±0.10 | +1.08 ±0.47 |
| bloc, a `Cubit` per cell | +0.10 ±0.14 | -0.08 ±0.11 | +1.18 ±0.45 |
| riverpod, a `Notifier` per cell | +0.55 ±0.17 | +0.04 ±0.13 | +5.71 ±0.66 |
| bloc, one `Cubit` with the list | +10.58 ±0.67 | +1.71 ±0.21 | +3.05 ±0.74 |

**Reading:**
- **orvo and bloc with a `Cubit` per cell are level** in all three workloads. The 2.2× of round 8 is the cost of one list in one `Cubit`, not of bloc: 2.64× here, with about 640 young collections against 26.
- **riverpod** is 1.23× orvo's time when every cell is written (slower in 10 of 10 runs). orvo batches these 1000 writes; riverpod has no batch. With 100 writes it was slower in 9 of 10 runs, which our rule does not call a clear difference.
- **One cell:** no difference between orvo, riverpod, bloc with a `Cubit` per cell, and Flutter alone. Two short runs before this one had orvo 0.1 to 0.4 ms behind riverpod; with 10 runs in a balanced order that is gone.
- **For orvo:** it adds about 1 µs per rebuilt widget. Nothing here calls for a change of the core.

**Limits:** a shared Linux machine, not a phone; many small updates on one screen; written by orvo's author.

## Round 17 (2026-12-31): the same benchmark on a phone, and a second run on GitHub

> **Corrected in [round 18](#round-18-2027-01-01-all-writes-timed-and-the-clock-of-the-phone):** the 100-writes numbers of bloc with one list are too low. Most of its work was not timed (#129). The cause of the noise with 100 writes on the phone is also there (#114).

**On the phone:** a Huawei P40 Pro (Kirin 990, Android 10, a 2020 flagship), the APKs of commit `58b8650`, profile mode, Flutter 3.50.4, orvo 1.13.0, flutter_riverpod 3.5.0, flutter_bloc 9.1.4. 10 runs in a balanced order with `packages/orvo_flutter_benchmarks/tool/phone.py`; the battery was at 31 to 35 °C before each run, and no measurement had to be repeated. The page and every run: [`phone/`](phone/README.md).

**Added to plain Flutter per frame**, mean of the paired differences with the 95% confidence interval, in ms:

| Library | 100 separate writes | One cell | Every cell |
|---|---|---|---|
| orvo | -0.62 ±1.05 | +0.09 ±0.27 | +0.60 ±0.30 |
| bloc, a `Cubit` per cell | -0.02 ±0.81 | -0.08 ±0.27 | +1.28 ±0.44 |
| riverpod, a `Notifier` per cell | +0.63 ±0.44 | -0.00 ±0.26 | +5.23 ±0.48 |
| bloc, one `Cubit` with the list | +3.23 ±2.69 | +1.23 ±0.38 | +3.23 ±0.43 |

**The second full run on GitHub** ([run 52959893167](https://github.com/abdullahtas0/orvo/actions/runs/52959893167), AMD EPYC 9V45, commit `4e207dd`), the same table:

| Library | 100 separate writes | One cell | Every cell |
|---|---|---|---|
| orvo | +0.03 ±0.19 | +0.06 ±0.13 | +0.50 ±0.26 |
| bloc, a `Cubit` per cell | +0.01 ±0.17 | +0.06 ±0.25 | +1.02 ±0.34 |
| riverpod, a `Notifier` per cell | +0.52 ±0.22 | +0.02 ±0.22 | +4.69 ±0.39 |
| bloc, one `Cubit` with the list | +9.62 ±0.45 | +1.79 ±0.20 | +2.54 ±0.51 |

**Reading:**
- **Every cell: the phone gives the same picture as the desktop.** riverpod takes 1.12× orvo's time and bloc with one list 1.06×, both slower in 10 of 10 runs. bloc with a `Cubit` per cell was slower than orvo in 9 of 10 runs, which our rule does not call a clear difference.
- **The share of the library is smaller on the phone.** riverpod adds about as many milliseconds as on the desktop, but to a frame of 38 ms instead of 20 ms.
- **One cell:** no difference between orvo, riverpod, bloc with a `Cubit` per cell and Flutter alone, now in three measurements. One list in one `Cubit` costs 1.2 ms more.
- **riverpod with 100 writes** was slower than orvo in 9 of 10 runs (round 16), in 10 of 10 (the second run on GitHub, 1.08×) and in 9 of 10 (phone). The README said "no clear difference" for this workload; it now gives the numbers.
- **The phone is not reliable for 100 writes.** Within a measurement the time of the same frame drops in one step to about two thirds, for every variant and also without a package. That looks like the clock speed of the CPU, which we did not record (#114). It also makes bloc with one list look better than it is: its writes keep the CPU busy, and then its builds take 7 ms where those of the plain app take 13 ms.
- **For orvo:** nothing here calls for a change of the core.

**What a frame time covers:** the writes and the build, until the picture goes to the raster thread. The semantics that follow are not in it; the test turns them on, and they are the same for every library.

**Limits:** one phone, and not a mid-range one of today; many small updates on one screen; written by orvo's author.

## Round 18 (2027-01-01): all writes timed, and the clock of the phone

**Why:** two errors of the frame benchmark, both in the workload with 100 separate writes.

**1. Work that was not timed (#129).** The stopwatch stopped one microtask after the writes. A bloc stream delivers one state per subscription and microtask, so after 100 writes to one `Cubit` with 1000 `BlocSelector`s only 1,000 of 100,000 deliveries were timed. Now the benchmark waits until all are delivered, equally long for every library (`packages/orvo_flutter_benchmarks/lib/writes.dart`). A test checks for every library and workload that no work is left.

**The full run on GitHub** ([run 53063062664](https://github.com/abdullahtas0/orvo/actions/runs/53063062664), Intel Xeon Platinum 8370C, commit `c1f9882`, 10 runs, versions as in round 16). Added to plain Flutter per frame, mean of the paired differences with the 95% confidence interval, in ms:

| Library | 100 separate writes | One cell | Every cell |
|---|---|---|---|
| orvo | -0.03 ±0.20 | -0.03 ±0.08 | +0.45 ±0.54 |
| bloc, a `Cubit` per cell | +0.12 ±0.16 | -0.05 ±0.06 | +0.89 ±0.35 |
| riverpod, a `Notifier` per cell | +0.50 ±0.24 | +0.00 ±0.09 | +4.72 ±0.37 |
| bloc, one `Cubit` with the list | +85.01 ±1.91 | +1.34 ±0.12 | +1.96 ±0.49 |

**Reading:**
- **bloc with one list and 100 writes** takes 92 ms per frame, 12× orvo's time, and not 2.64×. Each write copies the list and runs every selector: 100,000 selector calls per frame.
- **That is the cost of one list in one `Cubit`, not of bloc.** A `Cubit` per cell is level with orvo in all three workloads. Writes that are made together can also be one `emit`; this workload stands for events that arrive one by one.
- **riverpod** was slower than orvo in 10 of 10 runs with 100 writes (1.08×) and with every cell (1.19×). With one cell there is no difference.
- **The other numbers** agree with rounds 16 and 17: the change affects only this one cell of the table.
- **For orvo:** nothing here calls for a change of the core.

**2. The clock of the phone (#114).** 10 runs on the Huawei P40 Pro with the clock of every CPU recorded (`phone.py --clock`), before the change below:
- With 100 writes the UI thread has little to do, and the fastest CPU was at 1.55 to 2.07 GHz, except for bloc with one list, at 2.6 to 2.8 GHz. With every cell written it was at about 2.8 GHz for all libraries. (The speed of the fastest CPU; which CPU ran the UI thread was not recorded.)
- For orvo the spread of the runs (standard deviation / mean) is 9.0% in time and 3.2% in clock cycles; for riverpod 8.2% and 3.0%; for bloc with a `Cubit` per cell 8.6% and 2.1%. So the step within a measurement was the clock.
- The benchmark now keeps the UI thread busy between the frames on a phone. In a trial of 2 runs 27 of 30 measurements were at 2.86 GHz. There is no full measurement with this change, so the phone has no reliable numbers for 100 writes, and the README gives none.

**Limits:** a shared Linux machine, not a phone, and another CPU than in round 16: compare within one table. Many small updates on one screen; written by orvo's author.

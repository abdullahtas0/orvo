# Upstream contributions

Problems in other projects that were found while building orvo, and what was sent upstream. Each entry links to the evidence in this repository.

| Date | Project | Contribution | Status | Evidence |
|---|---|---|---|---|
| 2026-12-01 | flutter/flutter | [PR #197717](https://github.com/flutter/flutter/pull/197717): retry `open` when foregrounding a macOS app (fixes #176850) | Ready for review; Gemini review comment addressed in `752eb5c88e` | `docs/PLATFORMS.md` §7 (known issue), root cause traced with a PATH shim (`-600` procNotFound) |
| 2026-12-01 | rrousselGit/riverpod | [Comment on #4808](https://github.com/rrousselGit/riverpod/issues/4808#issuecomment-7324935461): the devtools livelock shipped in 3.5.0; root cause (`_pendingTaskCompleter` completed before `_performRefresh`, never cleared on throw, so `devtool.dart:197-203` spins on a completed future); offered a narrow PR | Posted; waiting for the maintainer | `packages/orvo/benchmark/RESULTS.md` (#4808 scenario), `packages/orvo_benchmarks/bin/correctness.dart` |

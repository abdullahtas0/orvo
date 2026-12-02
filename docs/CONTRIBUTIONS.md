# Upstream contributions

Problems in other projects that were found while building orvo, and what was sent upstream. Each entry links to the evidence in this repository.

| Date | Project | Contribution | Status | Evidence |
|---|---|---|---|---|
| 2026-12-01 | flutter/flutter | [PR #197717](https://github.com/flutter/flutter/pull/197717): retry `open` when foregrounding a macOS app (fixes #176850) | Ready for review; Gemini review comment addressed in `752eb5c88e` | `docs/PLATFORMS.md` §7 (known issue), root cause traced with a PATH shim (`-600` procNotFound) |
| 2026-12-01 | rrousselGit/riverpod | [Comment on #4808](https://github.com/rrousselGit/riverpod/issues/4808#issuecomment-7324935461): the devtools livelock shipped in 3.5.0; root cause (`_pendingTaskCompleter` completed before `_performRefresh`, never cleared on throw, so `devtool.dart:197-203` spins on a completed future); offered a narrow PR | Posted; waiting for the maintainer. Corrected on 2026-12-02: the loop is gated on `kDebugMode`, not on asserts, and AOT builds are not affected (the first version said asserts mattered) | `packages/orvo/benchmark/RESULTS.md` (#4808 scenario), `packages/orvo_benchmarks/bin/correctness.dart` |
| 2026-12-02 | flutter/flutter | [Draft PR #197748](https://github.com/flutter/flutter/pull/197748): `TestTextInput` throws a descriptive error instead of silently dropping text when it is not registered and assertions are off (profile/release integration tests; #87990, #161417) | Draft: waiting for the author's review before it is marked ready (Flutter AI contribution policy) | `docs/PLATFORMS.md` §7 (build modes): orvo's e2e failed in profile for this reason |

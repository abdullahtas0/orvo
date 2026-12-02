# Contributing to orvo

Thank you for looking. orvo is built on three rules; a contribution that follows them is easy to accept.

1. **Decisions go through design records.** Behavior that users can observe is decided in an ADR under [`docs/adr`](docs/adr) (Turkish, like the rest of the design documents; an English summary in the pull request is fine). Code that contradicts an accepted ADR is not merged; propose a new ADR instead.
2. **Behavior goes through tests, written first.** A new behavior starts as an invariant or a scenario test, then the code. Core rules have IDs (`INV-xx`, [`docs/INVARIANTS.md`](docs/INVARIANTS.md)); tests that check one start with its ID, so `grep -rn "INV-22" packages/orvo/test` finds them. Bug fixes come with a test that fails without the fix.
3. **Performance claims go through benchmarks.** No "faster" in code, docs or commit messages without a measurement in [`packages/orvo/benchmark/RESULTS.md`](packages/orvo/benchmark/RESULTS.md) ([ADR-0013](docs/adr/0013-olcum-kapisi.md)). Claims about other packages cite their source (`package@version:file:line`) or an issue.

## Boundaries

- `packages/orvo/lib/src/core/` never imports Flutter or `dart:ui` ([ADR-0004](docs/adr/0004-core-flutterdan-bagimsiz.md)).
- No public import path imports `dart:io` or `dart:isolate` unconditionally: the web and Wasm must always work. Conditional imports use `dart.library.io` / `dart.library.js_interop`, never `dart.library.html`.
- Runtime dependencies of `orvo`: the Flutter SDK, `meta` and `collection`. A new one needs an ADR.
- No code generation, no reflection ([ADR-0003](docs/adr/0003-codegen-yok.md)).

`packages/orvo/test/architecture_test.dart` enforces most of these.

## Before you open a pull request

```sh
flutter pub get
dart format packages apps
flutter analyze --fatal-infos
cd packages/orvo && flutter test && flutter test --platform chrome
```

- Code blocks in the README and guides are generated from compiled snippets: edit `packages/orvo/example/lib/snippets/` and `packages/orvo/tool/doc_templates/`, then run `python3 tool/gen_docs.py tool/doc_templates` (and `tool/skill_templates` for the agent skills) in `packages/orvo`.
- Public API needs dartdoc (`public_member_api_docs` is on), and the 1.x public surface only grows ([ADR-0022](docs/adr/0022-1.0-api-dondurma.md)).
- Commit messages say what changed and why, in plain words.

## Reporting a bug

Use the bug report template. The fastest bugs to fix come with a failing test or a minimal reproduction, the platform (Android, iOS, web JS or Wasm, macOS, Windows, Linux) and the build mode (debug, profile, release).

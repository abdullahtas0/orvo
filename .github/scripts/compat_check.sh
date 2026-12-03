#!/usr/bin/env bash
# The checks a new Flutter or Dart release must pass: analysis and every
# test suite of the repository, on the Flutter SDK on PATH. Used by the
# weekly compatibility run and the release watcher.
set -euo pipefail

flutter --version
flutter pub get
(cd packages/orvo_benchmarks/query_compare && dart pub get)
(cd packages/orvo_lint && dart pub get)
(cd packages/orvo_benchmarks/reactivity_suite && for d in frameworks/*/; do (cd "$d" && dart pub get); done)

echo "::group::analyze"
# Errors and warnings fail; new infos (lints a newer SDK adds) are reported.
flutter analyze --no-fatal-infos
echo "::endgroup::"

run() {
  echo "::group::$1"
  (cd "$2" && shift 2 && "$@")
  echo "::endgroup::"
}

run "orvo (VM)" packages/orvo flutter test
run "example" packages/orvo/example flutter test
run "orvo news" apps/orvo_news flutter test
run "devtools extension" packages/orvo_devtools_extension flutter test
run "benchmarks" packages/orvo_benchmarks dart test
run "orvo_lint" packages/orvo_lint dart test
run "orvo (Chrome, dart2js)" packages/orvo flutter test --platform chrome
run "orvo (Chrome, Wasm)" packages/orvo flutter test --platform chrome --wasm
run "web build (Wasm)" packages/orvo/example flutter build web --wasm

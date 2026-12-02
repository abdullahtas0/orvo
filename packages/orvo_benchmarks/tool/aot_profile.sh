#!/bin/sh
# Samples an AOT build of tool/aot_target.dart on macOS and prints where the
# time goes, per source line. JIT profiles do not predict AOT behaviour
# (F0.8), so performance work is guided by this instead.
#
#   tool/aot_profile.sh <wr|observed|diamond|chain|listeners|broad|repeated|broad_public|rewatch> [top] [filter]
#
# Needs macOS (`sample`). Run from packages/orvo_benchmarks.
set -eu
mode=${1:-wr}
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

dart compile exe tool/aot_target.dart -o "$out/target" \
  -S "$out/target.dbg" \
  --extra-gen-snapshot-options=--dwarf-stack-traces >/dev/null
"$out/target" "$mode" >"$out/stdout.txt" &
pid=$!
sleep 1.5 # Past start-up and warm-up.
sample "$pid" 4 -f "$out/sample.txt" >/dev/null 2>&1
kill "$pid"
wait "$pid" 2>/dev/null || true
instructions=$(grep -o 'isolate_instructions: [0-9a-f]*' "$out/stdout.txt" |
  awk '{print $2}')
dart run tool/symbolize.dart "$out/target.dbg" "$out/sample.txt" \
  "$instructions" "${2:-30}" ${3:+"$3"}

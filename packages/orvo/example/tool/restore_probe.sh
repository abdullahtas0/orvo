#!/usr/bin/env bash
# State restoration on a real Android device or emulator (ADR-0029, INV-46).
# Builds lib/restore_probe.dart, then: start the app, send it to the
# background, kill its process there (`am kill`, what Android does under
# memory pressure), and bring it back from the launcher, three times. The
# probe logs the value its first build sees: it must go 0, 1, 2, 3. Without
# restoration it would stay 0.
#
#   tool/restore_probe.sh [device-serial]
set -euo pipefail
cd "$(dirname "$0")/.."
ADB="adb${1:+ -s $1}"
PKG=dev.orvo.orvo_example

flutter build apk --debug -t lib/restore_probe.dart
$ADB install -r build/app/outputs/flutter-apk/app-debug.apk >/dev/null
$ADB shell pm clear "$PKG" >/dev/null

wait_for_value() {
  for _ in $(seq 1 120); do
    line=$($ADB logcat -d -s flutter | grep -o 'orvo-restore-probe: first build value=[0-9]*' | tail -1 || true)
    if [ -n "$line" ]; then echo "${line##*=}"; return; fi
    sleep 1
  done
  echo "timeout"
}

launch() {
  $ADB logcat -c
  # The launcher's intent: brings the existing task back, like a tap on the
  # app icon, so Android hands the saved state to the recreated activity.
  $ADB shell am start -a android.intent.action.MAIN \
    -c android.intent.category.LAUNCHER -f 0x10200000 -n "$PKG/.MainActivity" >/dev/null
  wait_for_value
}

# To the background, then the process is killed there.
background() {
  $ADB shell input keyevent KEYCODE_HOME
  sleep 3
  $ADB shell am kill "$PKG"
  sleep 2
}

values=()
for _ in 1 2 3; do
  values+=("$(launch)"); sleep 2; background
done
values+=("$(launch)")

echo "restored values at first build: ${values[*]}"
if [ "${values[*]}" = "0 1 2 3" ]; then
  echo "state restoration: ok"
else
  echo "state restoration: FAILED (expected 0 1 2 3)"
  exit 1
fi

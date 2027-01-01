# orvo_flutter_benchmarks

Frame-time benchmark for orvo, flutter_riverpod, signals_flutter,
flutter_bloc and provider (not published). 1000 cells each show their own
value, written the way each library's docs model a list (`lib/main.dart`).

Three workloads run per library:
- every cell written per frame;
- one cell written per frame;
- 100 separate writes per frame.

The integration test runs 20 warm-up frames, then traces 120 frames. It
times the writes before each frame (until all of them are delivered to the
widgets, `lib/writes.dart`), and
reads the frame build time from the timeline.

```sh
flutter drive --profile -d <macos|linux> \
  --driver=test_driver/perf_driver.dart \
  --target=integration_test/rebuild_test.dart
python3 tool/frame_report.py build
```

Results and method: `packages/orvo/benchmark/RESULTS.md`. CI runs it on
Linux under xvfb and reports the table in the job summary; hosted runners
are noisy, so the numbers are not gated.

## The public benchmark

`.github/workflows/benchmark.yml` measures orvo, riverpod (`Notifier`), bloc
(one `Cubit` with the list, and a `Cubit` per cell) and the same app without a
package, every week and on every release. There are 10 runs, each in a new
process, in an order that is balanced over the runs (`lib/order.dart`). The
page is on the [`benchmark-results`](https://github.com/abdullahtas0/orvo/tree/benchmark-results)
branch. `--dart-define=BENCH_LIBS=plain,orvo` chooses the libraries and
`--dart-define=BENCH_ROUND=1` chooses the order.

## On a phone

`tool/phone.py` runs the public benchmark on a connected Android phone (USB
debugging on): 10 runs in the same balanced order, and the same report with
the phone's name. It keeps the screen on, waits until the phone has cooled
down before each run, and removes the app afterwards.

A phone lowers its clock speed when a thread waits, so the library that does
the least would be measured on the slowest CPU. The APKs are therefore built
with `--dart-define=BENCH_BUSY=true`, which keeps the UI thread busy between
frames (`lib/busy.dart`). `--clock` records the clock speeds during the
measurement, to check that. `--resume` goes on after the cable came loose.

```sh
python3 tool/phone.py --name "Huawei P40 Pro (Kirin 990)" out
```

Without an Android toolchain, let GitHub build the APKs (the workflow **phone
benchmark APKs**) and pass them:

```sh
gh run download <run> -n phone-apks -D apks
python3 tool/phone.py --apks apks --name "Huawei P40 Pro (Kirin 990)" out
```

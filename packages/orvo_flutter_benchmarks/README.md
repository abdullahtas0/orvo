# orvo_flutter_benchmarks

Frame-time benchmark for orvo, flutter_riverpod and signals_flutter (not
published). 1000 cells each show their own value through the library's
idiomatic widget; every frame updates every cell. The integration test runs
20 warm-up frames, then traces 120 frames per library.

```sh
flutter drive --profile -d <macos|linux> \
  --driver=test_driver/perf_driver.dart \
  --target=integration_test/rebuild_test.dart
python3 tool/frame_report.py build
```

Results and method: `packages/orvo/benchmark/RESULTS.md`. CI runs it on
Linux under xvfb and reports the table in the job summary; hosted runners
are noisy, so the numbers are not gated.

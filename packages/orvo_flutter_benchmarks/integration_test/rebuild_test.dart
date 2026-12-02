// Frame timings for updating every cell, per library. Run in profile mode:
//   flutter drive --profile -d macos \
//     --driver=test_driver/perf_driver.dart \
//     --target=integration_test/rebuild_test.dart
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:orvo_flutter_benchmarks/main.dart';

const int frames = 120;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // fullyLive: every frame the framework requests is drawn, and pump()
  // waits for it. benchmarkLive would ignore those requests (frames only via
  // pumpBenchmark) and breaks pumpAndSettle (flutter_test binding.dart).
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  // Not measured: the first frames of a process also pay for the raster
  // pipeline and shader warm-up, which made whichever library ran first look
  // slower (CI, 2026-12-02: raster 40.6 ms for the first, ~28 ms for the
  // others). Every library is warmed up once before any is measured.
  testWidgets('warm up every library', (tester) async {
    for (final lib in Lib.values) {
      late UpdateAll update;
      await tester.pumpWidget(buildBenchApp(lib, (u) => update = u));
      await tester.pumpAndSettle();
      for (var round = 1; round <= frames; round++) {
        update(round);
        await tester.pump();
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  for (final lib in Lib.values) {
    testWidgets('update $cellCount cells per frame: ${lib.name}', (
      tester,
    ) async {
      late UpdateAll update;
      await tester.pumpWidget(buildBenchApp(lib, (u) => update = u));
      await tester.pumpAndSettle();
      // Warm up.
      for (var round = 1; round <= 20; round++) {
        update(round);
        await tester.pump();
      }
      await binding.traceAction(
        () async {
          for (var round = 100; round < 100 + frames; round++) {
            update(round);
            await tester.pump();
          }
        },
        // 'all' would include the VM API stream, whose events overflow the
        // timeline buffer and push out the frame events.
        streams: const ['Dart', 'Embedder', 'GC'],
        reportKey: 'rebuild_${lib.name}',
      );
      // Every cell must show the last value.
      final last = (100 + frames - 1).toString();
      expect(find.text(last), findsNWidgets(cellCount));
      await tester.pumpWidget(const SizedBox());
    });
  }
}

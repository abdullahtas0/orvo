// Frame timings per workload and library: every cell written per frame,
// and one cell written per frame. Run in profile mode:
//   flutter drive --profile -d macos \
//     --driver=test_driver/perf_driver.dart \
//     --target=integration_test/rebuild_test.dart
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:orvo_flutter_benchmarks/busy.dart';
import 'package:orvo_flutter_benchmarks/main.dart';
import 'package:orvo_flutter_benchmarks/order.dart';
import 'package:orvo_flutter_benchmarks/writes.dart';

const int frames = 120;

/// The libraries to measure: by default those of RESULTS.md.
const String _libNames = String.fromEnvironment(
  'BENCH_LIBS',
  defaultValue: 'orvo,riverpod,signals,bloc,provider',
);

/// Changes the order from run to run (see [balancedOrder]).
const int _round = int.fromEnvironment('BENCH_ROUND');

/// Keeps the UI thread busy between the frames of a measurement: for a phone,
/// whose clock speed follows the load (see [BusyThread]). Not between the
/// measurements: it would slow down reading the timeline, from seconds to
/// minutes.
const bool _busy = bool.fromEnvironment('BENCH_BUSY');

final List<Lib> _libs = balancedOrder([
  for (final name in _libNames.split(',')) Lib.values.byName(name),
], _round);

/// Waits until the engine has reported the frames drawn so far: it sends
/// them in batches, at most 100 ms apart in profile mode, after their raster.
/// With [builds], waits for all [frames] of them, for at most 5 seconds.
Future<void> _reportedFrames([List<FrameTiming>? builds]) async {
  await Future<void>.delayed(const Duration(milliseconds: 500));
  if (builds == null) return;
  for (var i = 0; i < 45 && builds.length < frames; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

/// When the build of a frame started, in microseconds since the epoch: the
/// phone's clock speed is recorded with the same clock (tool/phone.py).
int _startOf(FrameTiming t) =>
    t.timestampInMicroseconds(FramePhase.rasterFinishWallTime) -
    t.timestampInMicroseconds(FramePhase.rasterFinish) +
    t.timestampInMicroseconds(FramePhase.buildStart);

/// How often a measurement is repeated when the engine did not report every
/// frame. A phone can drop one (Huawei P40 Pro: 118 of 120 reported).
const int _maxRepeats = 3;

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
    for (final lib in _libs) {
      late Update update;
      await tester.pumpWidget(
        buildBenchApp(lib, Workload.all, (u) => update = u),
      );
      await tester.pumpAndSettle();
      for (var round = 1; round <= frames; round++) {
        update(round);
        await tester.pump();
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  for (final workload in Workload.values) {
    // The first measurement of a workload got a lower clock on the phone
    // (Huawei P40 Pro: 2.5 GHz, all others 2.9). So one is made and not
    // used; the real one of this library replaces its timeline.
    if (_busy) {
      testWidgets('${workload.name}: not used', (tester) async {
        await _measure(tester, binding, workload, _libs.first, [], []);
        await tester.pumpWidget(const SizedBox());
      });
    }
    for (final lib in _libs) {
      testWidgets('${workload.name} of $cellCount cells per frame: '
          '${lib.name}', (tester) async {
        final builds = <FrameTiming>[];
        final writes = <int>[];
        var repeats = -1;
        do {
          repeats++;
          builds.clear();
          writes.clear();
          await tester.pumpWidget(const SizedBox());
          await _measure(tester, binding, workload, lib, writes, builds);
        } while (builds.length != frames && repeats < _maxRepeats);
        expect(builds, hasLength(frames));
        binding.reportData!['repeats_${workload.name}_${lib.name}'] = repeats;
        binding.reportData!['writes_${workload.name}_${lib.name}'] = writes;
        binding.reportData!['builds_${workload.name}_${lib.name}'] = [
          for (final t in builds) t.buildDuration.inMicroseconds,
        ];
        binding.reportData!['starts_${workload.name}_${lib.name}'] = [
          for (final t in builds) _startOf(t),
        ];
        final last = (100 + frames - 1).toString();
        switch (workload) {
          case Workload.all:
            // Every cell must show the last value.
            expect(find.text(last), findsNWidgets(cellCount));
          case Workload.one:
            // Each traced frame wrote a different cell; each shows its round.
            for (var round = 100; round < 100 + frames; round++) {
              expect(find.text('$round'), findsOneWidget);
            }
            expect(find.text('0'), findsNWidgets(cellCount - frames - 20));
          case Workload.burst:
            // The last cellCount / burstSize rounds wrote every cell once.
            for (var k = 0; k < cellCount ~/ burstSize; k++) {
              expect(
                find.text('${100 + frames - 1 - k}'),
                findsNWidgets(burstSize),
              );
            }
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}

/// Draws the app of [lib] and collects the times of [frames] frames.
Future<void> _measure(
  WidgetTester tester,
  IntegrationTestWidgetsFlutterBinding binding,
  Workload workload,
  Lib lib,
  List<int> writes,
  List<FrameTiming> builds,
) async {
  late Update update;
  await tester.pumpWidget(buildBenchApp(lib, workload, (u) => update = u));
  await tester.pumpAndSettle();
  // From the warm-up on: the clock needs a moment to go up.
  final busy = _busy ? BusyThread() : null;
  // Warm up.
  for (var round = 1; round <= 20; round++) {
    update(round);
    await tester.pump();
  }
  // The build time of every frame, from the engine: until the picture goes to
  // the raster thread. The timeline's 'Frame' also has what follows, such as
  // the semantics (RendererBinding.drawFrame), and it had only 89 to 102 of
  // bloc's 120 frames.
  await _reportedFrames();
  final onTimings = builds.addAll;
  binding.addTimingsCallback(onTimings);
  // The writes run before each frame, outside the traced frame build, so they
  // are timed separately: the update call and the microtasks it queued (bloc
  // delivers state changes in microtasks).
  final sw = Stopwatch();
  await binding.traceAction(
    () async {
      for (var round = 100; round < 100 + frames; round++) {
        sw
          ..reset()
          ..start();
        update(round);
        await writesDelivered();
        sw.stop();
        writes.add(sw.elapsedMicroseconds);
        await tester.pump();
      }
      // Here, not after traceAction: that also reads the timeline.
      busy?.stop();
    },
    // 'all' would include the VM API stream, whose events overflow the
    // timeline buffer and push out the frame events.
    streams: const ['Dart', 'Embedder', 'GC'],
    reportKey: 'rebuild_${workload.name}_${lib.name}',
  );
  await _reportedFrames(builds);
  binding.removeTimingsCallback(onTimings);
}

// Writes a timeline summary per workload and library to
// build/<key>.timeline_summary.json, and the times of the writes and of the
// frame builds, in microseconds, to build/<key>.json (keys starting with
// `writes_` and `builds_`; `starts_` is when each build started, in
// microseconds since the epoch; `repeats_` is how often it was measured again
// because the engine did not report every frame).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_driver/flutter_driver.dart' as driver;
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  responseDataCallback: (data) async {
    if (data == null) return;
    for (final MapEntry(:key, :value) in data.entries) {
      if (const [
        'writes_',
        'builds_',
        'starts_',
        'repeats_',
      ].any(key.startsWith)) {
        await File('build/$key.json').writeAsString(jsonEncode(value));
        continue;
      }
      final timeline = driver.Timeline.fromJson(value as Map<String, dynamic>);
      final summary = driver.TimelineSummary.summarize(timeline);
      await summary.writeTimelineToFile(
        key,
        pretty: true,
        includeSummary: true,
      );
    }
  },
);

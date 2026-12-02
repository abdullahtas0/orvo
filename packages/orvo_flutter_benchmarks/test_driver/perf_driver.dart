// Writes a timeline summary per workload and library to
// build/<key>.timeline_summary.json, and the timed writes to
// build/<key>.json (keys starting with `writes_`).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_driver/flutter_driver.dart' as driver;
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  responseDataCallback: (data) async {
    if (data == null) return;
    for (final MapEntry(:key, :value) in data.entries) {
      if (key.startsWith('writes_')) {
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

import 'package:flutter_test/flutter_test.dart';
import 'package:orvo_flutter_benchmarks/busy.dart';

/// How many events this thread got to in [time]: many when it is free, at
/// most one per piece of work when it is busy.
Future<int> _eventsIn(Duration time) async {
  final watch = Stopwatch()..start();
  var events = 0;
  while (watch.elapsed < time) {
    await Future<void>.delayed(Duration.zero);
    events++;
  }
  return events;
}

void main() {
  test('the thread is busy until stop, and other events still run', () async {
    const time = Duration(milliseconds: 200);
    final busy = BusyThread();
    final during = await _eventsIn(time);
    busy.stop();
    final after = await _eventsIn(time);

    // The pieces are 1 ms long.
    expect(during, inInclusiveRange(1, 201));
    expect(after, greaterThan(during * 2));
  });
}

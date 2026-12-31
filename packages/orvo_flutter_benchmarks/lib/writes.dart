import 'main.dart';

/// Waits until every write of a frame has reached the widgets.
///
/// A stream, which is how bloc delivers its states, hands over one state per
/// subscription and microtask. So after [burstSize] writes one microtask is
/// not enough, and what is left would run outside the measured time. The
/// number is fixed, so that every library waits equally long.
Future<void> writesDelivered() async {
  for (var i = 0; i <= burstSize; i++) {
    await Future<void>.microtask(() {});
  }
}

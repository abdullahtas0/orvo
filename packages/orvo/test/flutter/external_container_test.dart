// A container created by the app and passed to OrvoScope.withContainer,
// using only the public library (found while dogfooding: the scheduler the
// docs asked for was not exported, docs/dogfood.md D1).
@Tags(['flutter'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/orvo.dart';

final count = state((ref) => 0, name: 'count');

int builds = 0;

class CountText extends OrvoWidget {
  const CountText({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    builds++;
    return Text('${ref.watch(count)}', textDirection: TextDirection.ltr);
  }
}

void main() {
  testWidgets('an external container with FrameAwareScheduler rebuilds '
      'once per frame', (tester) async {
    final container = OrvoContainer(scheduler: FrameAwareScheduler());
    addTearDown(container.dispose);
    await tester.pumpWidget(
      OrvoScope.withContainer(container: container, child: const CountText()),
    );
    builds = 0;
    container
      ..set(count.to(1))
      ..set(count.to(2));
    // flutter_test: the first pump runs the microtask flush (its setState
    // schedules a frame), the second builds that frame.
    await tester.pump();
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
    expect(builds, 1);
  });
}

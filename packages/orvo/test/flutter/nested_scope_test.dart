// Nested scopes before 1.0 (ADR-0022): an OrvoScope with its own container
// under another one is an error (OV010), so hierarchical scopes (ADR-0005)
// can be added later without changing what a nested scope means. An
// explicitly isolated container (OrvoScope.withContainer) is allowed.
@Tags(['flutter'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/orvo.dart';

final count = state((ref) => 1, name: 'count');

class CountText extends OrvoWidget {
  const CountText({super.key});

  @override
  Widget build(BuildContext context, Ref ref) =>
      Text('${ref.watch(count)}', textDirection: TextDirection.ltr);
}

void main() {
  testWidgets('an OrvoScope inside another OrvoScope is OV010', (tester) async {
    await tester.pumpWidget(
      const OrvoScope(child: OrvoScope(child: CountText())),
    );
    final error = tester.takeException();
    expect(error, isA<NestedScopeError>());
    expect('$error', contains('OV010'));
  });

  testWidgets('OrvoScope.withContainer inside a scope is an explicitly '
      'isolated container', (tester) async {
    final isolated = OrvoContainer(scheduler: FrameAwareScheduler());
    addTearDown(isolated.dispose);
    isolated.set(count.to(7));
    await tester.pumpWidget(
      OrvoScope(
        child: OrvoScope.withContainer(
          container: isolated,
          child: const CountText(),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('7'), findsOneWidget);
  });

  testWidgets('sibling scopes are independent', (tester) async {
    await tester.pumpWidget(
      const Column(
        children: [
          OrvoScope(child: CountText()),
          OrvoScope(child: CountText()),
        ],
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('1'), findsNWidgets(2));
  });
}

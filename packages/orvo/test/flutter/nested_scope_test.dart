// Nested scopes (ADR-0031): an OrvoScope under another one is a subtree
// scope of its container. Only the root takes root options (observer,
// name, retry, restorationId, describeValue): a nested scope that sets one
// is OV010. An explicitly isolated container (OrvoScope.withContainer) is
// still allowed.
@Tags(['flutter'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/orvo.dart';

final count = state((ref) => 1, name: 'count');
final item = state((ref) => 'root item', name: 'item');
final title = derived((ref) => 'Title: ${ref.watch(item)}', name: 'title');

int doubledRuns = 0;
final doubled = derived((ref) {
  doubledRuns++;
  return ref.watch(count) * 2;
}, name: 'doubled');

class CountText extends OrvoWidget {
  const CountText({super.key});

  @override
  Widget build(BuildContext context, Ref ref) =>
      Text('${ref.watch(count)}', textDirection: TextDirection.ltr);
}

class TitleText extends OrvoWidget {
  const TitleText({super.key});

  @override
  Widget build(BuildContext context, Ref ref) => Text(
    '${ref.watch(title)} ${ref.watch(doubled)}',
    textDirection: TextDirection.ltr,
  );
}

void main() {
  setUp(() => doubledRuns = 0);

  testWidgets('a nested scope overrides for its subtree only', (tester) async {
    await tester.pumpWidget(
      OrvoScope(
        child: Column(
          children: [
            const TitleText(),
            OrvoScope(
              overrides: [item.overrideWithValue('row 1')],
              child: const TitleText(),
            ),
          ],
        ),
      ),
    );
    expect(find.text('Title: root item 2'), findsOneWidget);
    expect(find.text('Title: row 1 2'), findsOneWidget);
    // What does not depend on the override is computed once.
    expect(doubledRuns, 1);
  });

  testWidgets('a write from the subtree reaches a shared state', (
    tester,
  ) async {
    late Ref inner;
    await tester.pumpWidget(
      OrvoScope(
        child: Column(
          children: [
            const CountText(),
            OrvoScope(
              overrides: [item.overrideWithValue('row')],
              child: OrvoBuilder(
                builder: (context, ref) {
                  inner = ref;
                  return const SizedBox();
                },
              ),
            ),
          ],
        ),
      ),
    );
    inner.set(count.to(5));
    await tester.pump();
    await tester.pump();
    expect(find.text('5'), findsOneWidget);
  });

  testWidgets('a new override value rebuilds the subtree', (tester) async {
    Widget app(String value) => OrvoScope(
      child: OrvoScope(
        overrides: [item.overrideWithValue(value)],
        child: const TitleText(),
      ),
    );
    await tester.pumpWidget(app('a'));
    expect(find.text('Title: a 2'), findsOneWidget);
    await tester.pumpWidget(app('b'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Title: b 2'), findsOneWidget);
  });

  testWidgets('removing the subtree disposes its scope', (tester) async {
    late OrvoContainer root;
    late OrvoContainer scoped;
    Widget app({required bool show}) => OrvoScope(
      child: Builder(
        builder: (context) {
          root = OrvoScope.containerOf(context);
          return show
              ? OrvoScope(
                  overrides: [item.overrideWithValue('x')],
                  child: Builder(
                    builder: (context) {
                      scoped = OrvoScope.containerOf(context);
                      return const TitleText();
                    },
                  ),
                )
              : const SizedBox();
        },
      ),
    );
    await tester.pumpWidget(app(show: true));
    expect(scoped.read(title), 'Title: x');
    await tester.pumpWidget(app(show: false));
    expect(() => scoped.read(title), throwsStateError);
    expect(root.read(title), 'Title: root item');
  });

  testWidgets('a nested scope with a root option is OV010', (tester) async {
    await tester.pumpWidget(
      const OrvoScope(
        child: OrvoScope(name: 'inner', child: CountText()),
      ),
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

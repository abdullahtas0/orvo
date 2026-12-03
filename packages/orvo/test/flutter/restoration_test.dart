// ADR-0029: restorable states and OrvoScope(restorationId:), INV-46.
@Tags(['flutter'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo/restore.dart';

final intCodec = PersistCodec<int>(encode: (v) => '$v', decode: int.parse);

final selectedTab = restorable<int>(
  (ref) => 0,
  id: 'selectedTab',
  codec: intCodec,
);

/// Shows the tab and how many times its value was read as something other
/// than the restored one at build.
class Tabs extends OrvoWidget {
  const Tabs({super.key});

  static final List<int> builtWith = [];

  @override
  Widget build(BuildContext context, Ref ref) {
    final tab = ref.watch(selectedTab);
    builtWith.add(tab);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: GestureDetector(
        onTap: () => ref.set(selectedTab.to(tab + 1)),
        child: Text('tab $tab'),
      ),
    );
  }
}

void main() {
  setUp(Tabs.builtWith.clear);

  testWidgets('INV-46: a restorable state comes back after a restart, '
      'already at the first build', (tester) async {
    await tester.pumpWidget(
      const OrvoScope(restorationId: 'app', child: Tabs()),
    );
    await tester.pumpAndSettle();
    expect(find.text('tab 0'), findsOneWidget);
    await tester.tap(find.text('tab 0'));
    await tester.pump();
    await tester.tap(find.text('tab 1'));
    await tester.pump();
    expect(find.text('tab 2'), findsOneWidget);

    Tabs.builtWith.clear();
    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    expect(find.text('tab 2'), findsOneWidget);
    expect(Tabs.builtWith.first, 2, reason: 'never built with the initial');
  });

  testWidgets('inside a RestorationScope, its bucket is used', (tester) async {
    await tester.pumpWidget(
      const RootRestorationScope(
        restorationId: 'root',
        child: OrvoScope(restorationId: 'app', child: Tabs()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('tab 0'));
    await tester.pump();
    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    expect(find.text('tab 1'), findsOneWidget);
  });

  testWidgets('without a restorationId nothing is restored, without an error', (
    tester,
  ) async {
    await tester.pumpWidget(
      const RootRestorationScope(
        restorationId: 'root',
        child: OrvoScope(child: Tabs()),
      ),
    );
    await tester.tap(find.text('tab 0'));
    await tester.pump();
    expect(find.text('tab 1'), findsOneWidget);
    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    expect(find.text('tab 0'), findsOneWidget);
  });

  test('outside Flutter (no restoration store) a restorable state is an '
      'ordinary state', () {
    final container = OrvoContainer();
    addTearDown(container.dispose);
    expect(container.read(selectedTab), 0);
    container.set(selectedTab.to(3));
    expect(container.read(selectedTab), 3);
  });

  testWidgets('versions and migrations work as for persisted', (tester) async {
    await tester.pumpWidget(
      const OrvoScope(restorationId: 'app', child: Tabs()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('tab 0'));
    await tester.pump(); // stored as version 1: "orvo:v1\n1"

    // The next app version stores tens; version 1 data is migrated.
    final v2 = restorable<int>(
      (ref) => 0,
      id: 'selectedTab',
      codec: intCodec,
      version: 2,
      migrate: {1: (d) => '${int.parse(d) * 10}'},
    );
    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    final container = OrvoScope.containerOf(tester.element(find.byType(Tabs)));
    expect(container.read(v2), 10);
  });

  testWidgets('debug builds warn about values over 50 KB', (tester) async {
    final big = restorable<String>(
      (ref) => '',
      id: 'big',
      codec: PersistCodec.string,
    );
    final logs = <String>[];
    final previous = debugPrint;
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
    addTearDown(() => debugPrint = previous);
    await tester.pumpWidget(
      const OrvoScope(restorationId: 'app', child: Tabs()),
    );
    await tester.pumpAndSettle();
    final container = OrvoScope.containerOf(tester.element(find.byType(Tabs)));
    container.set(big.to('x' * (60 * 1024)));
    await tester.pump(); // written in a microtask of the same frame
    expect(logs.single, contains('over 50 KB'));
  });
}

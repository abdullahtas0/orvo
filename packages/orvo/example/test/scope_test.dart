// The scope snippets of doc/guide/12-scopes.md, run as real tests.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo_example/snippets/scope.dart';

void main() {
  test('the container snippet', rowOutsideWidgets);

  testWidgets('each row sees its own todo; selecting is shared', (
    tester,
  ) async {
    await tester.pumpWidget(
      OrvoScope(
        overrides: [todoApi.overrideWithValue(FakeTodoApi())],
        child: const MaterialApp(home: Scaffold(body: TodoList())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Buy milk'), findsOneWidget);
    expect(find.text('Write the report'), findsOneWidget);
    expect(find.text('Preview user'), findsNWidgets(2));
    await tester.tap(find.text('Buy milk'));
    await tester.pumpAndSettle();
    final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
    expect([for (final t in tiles) t.selected], [true, false]);
  });

  testWidgets('the preview sees the fake api; the app does not', (
    tester,
  ) async {
    await tester.pumpWidget(
      const OrvoScope(
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Expanded(child: TodoList()),
                Expanded(child: TodosPreview()),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The app's api returns no todos; the preview's returns two.
    expect(find.byType(ListTile), findsNWidgets(2));
    expect(find.text('Preview user'), findsNWidgets(2));
  });
}

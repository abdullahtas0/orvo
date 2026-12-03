// The history snippet, run as a real test.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo_example/snippets/history.dart';

void main() {
  testWidgets('undo and redo from the toolbar', (tester) async {
    late OrvoContainer container;
    await tester.pumpWidget(
      OrvoScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                container = OrvoScope.containerOf(context);
                return const EditorToolbar();
              },
            ),
          ),
        ),
      ),
    );
    container.set(title.to('Hello'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.undo));
    await tester.pumpAndSettle();
    expect(container.read(title), '');
    await tester.tap(find.byIcon(Icons.redo));
    await tester.pumpAndSettle();
    expect(container.read(title), 'Hello');
  });
}

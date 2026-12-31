// The widget of doc/guide/09-query.md and the README.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo/query.dart';
import 'package:orvo_example/snippets/query.dart';

class ManualApi extends TodoApi {
  Completer<Todo> answer = Completer();
  @override
  Future<Todo> todo(int id, {required CancelSignal cancel}) => answer.future;
}

void main() {
  testWidgets('the title stays while it reloads and when that fails', (
    tester,
  ) async {
    final api = ManualApi();
    await tester.pumpWidget(
      OrvoScope(
        overrides: [todoApi.overrideWithValue(api)],
        retry: RetryPolicy.none,
        child: const MaterialApp(home: TodoTitle(1)),
      ),
    );
    expect(find.text('…'), findsOneWidget);
    api.answer.complete(const Todo(1, 'milk'));
    await tester.pumpAndSettle();
    expect(find.text('milk'), findsOneWidget);

    api.answer = Completer();
    final container = OrvoScope.containerOf(
      tester.element(find.byType(TodoTitle)),
    )..invalidate(todo(1));
    // The first pump marks the widget dirty, the second builds it.
    await tester.pump();
    await tester.pump();
    expect(container.read(todo(1)).isLoading, isTrue);
    expect(find.text('milk'), findsOneWidget);

    api.answer.completeError(const FormatException('offline'));
    await tester.pumpAndSettle();
    expect(container.read(todo(1)), isA<AsyncError<Todo>>());
    expect(find.text('milk'), findsOneWidget);
  });
}

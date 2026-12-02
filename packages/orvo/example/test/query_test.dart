// Snippets used in doc/guide/09-query.md. Also real tests: they run with
// `flutter test` in example/.
import 'package:orvo/query.dart';
import 'package:orvo/testing.dart';
import 'package:orvo_example/snippets/query.dart';
import 'package:test/test.dart';

class CountingApi extends TodoApi {
  int calls = 0;
  @override
  Future<Todo> todo(int id, {required CancelSignal cancel}) async =>
      Todo(id, 'todo $id (${++calls})');
}

class FailingApi extends TodoApi {
  @override
  Future<Todo> todo(int id, {required CancelSignal cancel}) async =>
      throw const FormatException('offline');
}

// #region query_test
void retryTests() {
  test('a failure shows at once when retries are off', () async {
    final container = testContainer(
      overrides: [todoApi.overrideWithValue(FailingApi())],
      retry: RetryPolicy.none,
    );
    addTearDown(container.dispose);
    container.listen(todo(1), (_, _) {});
    await settle();
    expect(container.read(todo(1)).error, isA<FormatException>());
  });
}
// #endregion query_test

void main() {
  retryTests();

  test('completing a todo reloads it while it is on screen', () async {
    final api = CountingApi();
    final container = testContainer(
      overrides: [todoApi.overrideWithValue(api)],
    );
    addTearDown(container.dispose);
    container.listen(todo(1), (_, _) {});
    await settle();
    expect(container.read(todo(1)).valueOrNull?.title, 'todo 1 (1)');
    await container.run(completeTodo, 1);
    await settle();
    expect(container.read(todo(1)).valueOrNull?.title, 'todo 1 (2)');
  });
}

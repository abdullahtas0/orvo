// Snippets used in README.md and skills/ (see lib/snippets/counter.dart).
// Also a real test: it runs with `flutter test` in example/.
import 'package:orvo/testing.dart';
import 'package:test/test.dart';

// #region testing
final counter = state((ref) => 0, name: 'counter');
final doubled = derived((ref) => ref.watch(counter) * 2, name: 'doubled');

void main() {
  test('doubled follows counter', () {
    final container = testContainer(overrides: [counter.overrideWithValue(2)]);
    addTearDown(container.dispose);
    final values = record(container, doubled);
    container.set(counter.to(5));
    expect(values.values, [4, 10]);
  });
}
// #endregion testing

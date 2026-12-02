---
name: orvo-testing
description: >-
  Use when the user is writing tests for code that uses orvo:
  package:orvo/testing.dart, testContainer, overrides, record, FakeClock,
  settle, and lifecycle simulation.
---

# Testing orvo code

## Guidelines

- Import `package:orvo/testing.dart`. It works with plain `package:test`; Flutter is not required for logic tests.
- Create a container per test with `testContainer(overrides: [...])` and dispose it with `addTearDown(container.dispose)`.
- Replace dependencies (APIs, repositories, clocks) with `overrideWithValue` or `overrideWith`; do not mock orvo itself.
- `record(container, def)` collects every value a definition takes, starting with the current one. Assert the whole sequence.
- `testContainer` flushes synchronously, so listeners see a `set` right away. After starting async work (`asyncDerived`, actions) whose futures complete without real delays, `await settle()`.
- Control time instead of sleeping: pass `testContainer(clock: FakeClock())` and call `advance` for timestamps such as `AsyncData.updatedAt`; use `package:fake_async` for debounce and other timers.
- Simulate the app going to the background with `simulateLifecycle` and a `LifecycleScript`, then check what was saved.
- For widgets, wrap the widget under test in `OrvoScope(overrides: [...])` and use `flutter_test` as usual.

## Examples

```dart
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
```

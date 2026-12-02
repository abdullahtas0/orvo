// Snippets used in doc/guide/06-testing.md. Also real tests: they run with
// `flutter test` in example/.
import 'dart:async';

import 'package:orvo/testing.dart';
import 'package:test/test.dart';

class Api {
  Future<String> greet(String name) async => 'hello $name';
}

final api = state((ref) => Api(), name: 'api');
final name = state((ref) => 'ada', name: 'name');

// #region guide_test_async
final greetingText = asyncDerived(
  (ref) => ref.watch(api).greet(ref.watch(name)),
  name: 'greetingText',
);

class FakeApi implements Api {
  @override
  Future<String> greet(String name) async => 'hi $name';
}

void asyncTests() {
  test('greets with the overridden api', () async {
    final container = testContainer(
      overrides: [api.overrideWithValue(FakeApi())],
    );
    addTearDown(container.dispose);
    expect(await container.read(greetingText.future), 'hi ada');
    container.set(name.to('grace'));
    expect(await container.read(greetingText.future), 'hi grace');
  });
}
// #endregion guide_test_async

// #region guide_test_clock
void clockTests() {
  test('freshness is measured with a clock you control', () async {
    final clock = FakeClock(DateTime.utc(2026, 1, 1, 9));
    final container = testContainer(clock: clock);
    addTearDown(container.dispose);
    await container.read(greetingText.future);
    final loaded = container.read(greetingText) as AsyncData<String>;
    clock.advance(const Duration(minutes: 10));
    expect(clock.now().difference(loaded.updatedAt).inMinutes, 10);
  });
}
// #endregion guide_test_clock

// #region guide_test_lifecycle
void lifecycleTests() {
  test('saves when the app goes to the background, on every platform', () {
    for (final script in [
      LifecycleScript.mobileToBackground,
      LifecycleScript.webTabHidden,
      LifecycleScript.desktopMinimized,
    ]) {
      final container = testContainer();
      var saved = 0;
      container.lifecycle.on(LifecycleTransition.hidden, () => saved++);
      simulateLifecycle(container, script);
      expect(saved, 1);
      container.dispose();
    }
  });
}
// #endregion guide_test_lifecycle

// #region guide_test_causes
final celsius = state((ref) => 20, name: 'celsius');
final fahrenheit = derived((ref) => ref.watch(celsius) * 9 / 5 + 32);

void causeTests() {
  test('knows why a value changed', () {
    final events = EventRecorder();
    final container = testContainer(observer: events);
    addTearDown(container.dispose);
    container.listen(fahrenheit, (_, _) {});
    events.clear();
    container.set(celsius.to(25));
    final written = events.of<SourceWritten>().single;
    expect(written.node?.label, 'celsius');
    expect(container.read(fahrenheit), 77);
  });
}
// #endregion guide_test_causes

void main() {
  asyncTests();
  clockTests();
  lifecycleTests();
  causeTests();
  test('anchors', () => expect(unawaited, isNotNull));
}

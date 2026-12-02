# Testing

State that lives in definitions is easy to test: create a container, override what talks to the outside world, write, read, assert. `package:orvo/testing.dart` adds the few helpers that make the async and time-dependent parts as easy, and it does not depend on `flutter_test`, so your state tests run with `package:test` on the VM, with dart2js and with dart2wasm.

## Containers and overrides

`testContainer()` is an `OrvoContainer` with synchronous effects: a listener sees a write before `set` returns. Override the edges, never the logic:

```dart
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
```

Await `def.future` to wait for an async value. For other async work, `settle()` lets pending microtasks and zero-delay timers run.

## Time

Pass a `FakeClock` and move it by hand. `AsyncData.updatedAt` comes from the container's clock, so "is this data stale?" is testable without waiting:

```dart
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
```

## The lifecycle, per platform

`LifecycleScript` holds the raw sequences each platform delivers; `simulateLifecycle` feeds them to a container:

```dart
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
```

## Why something happened

An `EventRecorder` captures graph events: writes, recomputations, effect runs, each with its cause. Assert on behavior, not just on results:

```dart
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
```

## Recording values over time

`record(container, def)` collects every value a definition takes, which turns "it updated in this order" into one assertion. The README's testing example uses it.

## Widget tests

Widgets are tested with `flutter_test` as usual, wrapped in an `OrvoScope` with overrides. Two flutter_test details matter:

- After a write, `pump()` twice: the first runs the scheduled flush (which marks widgets dirty), the second builds the frame.
- Keyed nodes are released by a zero-duration timer, which flutter_test runs only when time advances: use `pump(Duration.zero)` to see a release.

Next: [DevTools and debugging](07-devtools.md).

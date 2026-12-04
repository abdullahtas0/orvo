// The public testing kit (Phase 0.x P5), through package:orvo/testing.dart.
import 'dart:async';

import 'package:orvo/testing.dart';
import 'package:test/test.dart';

final counter = state((ref) => 0, name: 'counter');
final doubled = derived((ref) => ref.watch(counter) * 2, name: 'doubled');

void main() {
  test('FakeClock drives AsyncData.updatedAt', () async {
    final clock = FakeClock(DateTime.utc(2026, 1, 1));
    final container = testContainer(clock: clock);
    addTearDown(container.dispose);
    final loaded = asyncDerived((ref) async => 1);
    container.read(loaded);
    await settle();
    expect(
      (container.read(loaded) as AsyncData<int>).updatedAt,
      DateTime.utc(2026, 1, 1),
    );
    clock.advance(const Duration(minutes: 5));
    unawaited(container.refresh(loaded));
    await settle();
    expect(
      (container.read(loaded) as AsyncData<int>).updatedAt,
      DateTime.utc(2026, 1, 1, 0, 5),
    );
  });

  test('record collects every value, starting with the current one', () {
    final container = testContainer();
    addTearDown(container.dispose);
    final recording = record(container, doubled);
    container
      ..set(counter.to(1))
      ..set(counter.to(2));
    expect(recording.values, [0, 2, 4]);
    recording.stop();
    container.set(counter.to(3));
    expect(recording.values, [0, 2, 4]);
  });

  test('overrides and the event recorder answer "why did this change?"', () {
    final events = EventRecorder();
    final container = testContainer(
      overrides: [counter.overrideWithValue(10)],
      observer: events,
    );
    addTearDown(container.dispose);
    expect(container.read(doubled), 20);
    events.clear();
    container
      ..listen(doubled, (_, _) {})
      ..set(counter.to(11));
    final change = events.of<NodeChanged>().last;
    expect(change.node!.label, 'doubled');
    expect(change.cause.changedDependency!.label, 'counter');
  });

  group('lifecycle scripts behave like the platforms (docs/PLATFORMS.md)', () {
    late OrvoContainer container;
    late List<String> hooks;
    setUp(() {
      container = testContainer();
      hooks = [];
      for (final transition in LifecycleTransition.values) {
        container.lifecycle.on(transition, () => hooks.add(transition.name));
      }
    });
    tearDown(() => container.dispose());

    test('mobile background and back', () {
      simulateLifecycle(container, LifecycleScript.mobileToBackground);
      simulateLifecycle(container, LifecycleScript.mobileToForeground);
      expect(hooks, [
        'hidden',
        'suspended',
        'resumedFromSuspension',
        'visible',
      ]);
    });

    test('web tab hidden and shown', () {
      simulateLifecycle(container, LifecycleScript.webTabHidden);
      simulateLifecycle(container, LifecycleScript.webTabShown);
      expect(hooks, ['hidden', 'visible']);
    });

    test('desktop minimized and restored', () {
      simulateLifecycle(container, LifecycleScript.desktopMinimized);
      simulateLifecycle(container, LifecycleScript.desktopRestored);
      expect(hooks, ['hidden', 'visible']);
    });
  });

  test('settle lets async work finish', () async {
    final container = testContainer();
    addTearDown(container.dispose);
    final chained = asyncDerived((ref) async {
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      return 'done';
    });
    container.read(chained);
    await settle();
    expect(container.read(chained).valueOrNull, 'done');
  });
}

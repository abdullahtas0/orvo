// Lifecycle normalization and hooks (ADR-0012, INV-23, INV-24), with the
// event sequences each platform actually delivers (docs/PLATFORMS.md §1).
import 'package:orvo/src/core/graph.dart';
import 'package:orvo/src/core/lifecycle.dart';
import 'package:test/test.dart';

const resumed = RawLifecycleState.resumed;
const inactive = RawLifecycleState.inactive;
const hidden = RawLifecycleState.hidden;
const paused = RawLifecycleState.paused;
const detached = RawLifecycleState.detached;

/// Records which hooks ran, in order.
(LifecycleController, List<String>) setUpController(Graph graph) {
  final controller = LifecycleController(graph);
  final log = <String>[];
  for (final transition in LifecycleTransition.values) {
    controller.on(transition, () => log.add(transition.name));
  }
  return (controller, log);
}

void main() {
  test('every raw state maps to the documented normalized state', () {
    expect(AppLifecycle.fromRaw(resumed), AppLifecycle.running);
    expect(
      AppLifecycle.fromRaw(inactive),
      const AppLifecycle(visible: true, focused: false, suspended: false),
    );
    expect(
      AppLifecycle.fromRaw(hidden),
      const AppLifecycle(visible: false, focused: false, suspended: false),
    );
    expect(
      AppLifecycle.fromRaw(paused),
      const AppLifecycle(visible: false, focused: false, suspended: true),
    );
    expect(AppLifecycle.fromRaw(detached).detached, isTrue);
  });

  group('INV-24: hidden hooks run on every platform, once, before '
      'suspension', () {
    // Sequences as delivered to Dart after the framework synthesizes
    // intermediate states (services/binding.dart), per docs/PLATFORMS.md §1.
    final platforms = <String, (List<RawLifecycleState>, List<String>)>{
      'Android/iOS: to background': (
        [inactive, hidden, paused],
        ['hidden', 'suspended'],
      ),
      'Android/iOS: background and back': (
        [inactive, hidden, paused, hidden, inactive, resumed],
        ['hidden', 'suspended', 'resumedFromSuspension', 'visible'],
      ),
      'web: tab hidden and shown': (
        [inactive, hidden, inactive, resumed],
        ['hidden', 'visible'],
      ),
      'web multi-view: last view removed': (
        [inactive, hidden, paused, detached],
        ['hidden', 'suspended'],
      ),
      'macOS/Windows/Linux: minimized and restored': (
        [inactive, hidden, inactive, resumed],
        ['hidden', 'visible'],
      ),
      'desktop: focus lost and regained': ([inactive, resumed], <String>[]),
    };

    for (final MapEntry(key: name, value: (events, expected))
        in platforms.entries) {
      test(name, () {
        final (controller, log) = setUpController(Graph());
        for (final event in events) {
          controller.handle(event);
        }
        expect(log, expected);
      });
    }

    test('a hide that jumps straight to paused still saves before '
        'suspending', () {
      final (controller, log) = setUpController(Graph());
      controller.handle(paused);
      expect(log, ['hidden', 'suspended']);
    });
  });

  group('INV-23: hooks are deterministic', () {
    test('hooks of one transition run in registration order', () {
      final controller = LifecycleController(Graph());
      final order = <int>[];
      for (var i = 0; i < 5; i++) {
        controller.on(LifecycleTransition.hidden, () => order.add(i));
      }
      controller.handle(hidden);
      expect(order, [0, 1, 2, 3, 4]);
    });

    test('a repeated state does not run hooks again', () {
      final (controller, log) = setUpController(Graph());
      controller
        ..handle(hidden)
        ..handle(hidden)
        ..handle(inactive)
        ..handle(inactive);
      expect(log, ['hidden', 'visible']);
    });

    test('a cancelled hook does not run, even if cancelled by an earlier '
        'hook of the same transition', () {
      final controller = LifecycleController(Graph());
      final ran = <String>[];
      late LifecycleHook second;
      controller.on(LifecycleTransition.hidden, () {
        ran.add('first');
        second.cancel();
      });
      second = controller.on(LifecycleTransition.hidden, () => ran.add('x'));
      controller.handle(hidden);
      expect(ran, ['first']);
    });
  });

  group('hook errors', () {
    test('a failing save does not stop the other saves or the suspension '
        'hooks (OV006)', () {
      final controller = LifecycleController(Graph());
      final ran = <String>[];
      controller
        ..on(LifecycleTransition.hidden, () => throw StateError('disk full'))
        ..on(LifecycleTransition.hidden, () => ran.add('save b'))
        ..on(LifecycleTransition.suspended, () => throw ArgumentError('second'))
        ..on(LifecycleTransition.suspended, () => ran.add('suspend'));
      expect(
        () => controller.handle(paused),
        throwsA(
          isA<LifecycleHookErrors>()
              .having((e) => e.code, 'code', 'OV006')
              .having((e) => e.errors, 'errors', hasLength(2)),
        ),
      );
      expect(ran, ['save b', 'suspend']);
      expect(controller.state.peek().suspended, isTrue);
    });
  });

  test('the state is a graph node: effects react to visibility', () {
    final graph = Graph();
    final controller = LifecycleController(graph);
    final polling = <bool>[];
    graph.effect(() => polling.add(controller.state.value.visible));
    controller
      ..handle(inactive) // Still visible: no change in the derived fact.
      ..handle(hidden)
      ..handle(resumed);
    expect(polling, [true, true, false, true]);
  });
}

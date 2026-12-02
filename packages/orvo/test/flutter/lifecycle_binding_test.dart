// FlutterLifecycleBinding with lifecycle messages sent through the real
// platform channel, so the framework's own state synthesis is exercised.
@Tags(['flutter'])
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/src/core/graph.dart';
import 'package:orvo/src/core/lifecycle.dart';
import 'package:orvo/src/flutter/lifecycle_binding.dart';

/// Sends a lifecycle message the way the engine does.
Future<void> sendLifecycle(WidgetTester tester, AppLifecycleState state) =>
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.lifecycle.name,
      SystemChannels.lifecycle.codec.encodeMessage(state.toString()),
      (_) {},
    );

void main() {
  testWidgets('maps every Flutter state', (tester) async {
    for (final state in AppLifecycleState.values) {
      expect(rawFromFlutter(state).name, state.name);
    }
  });

  testWidgets('INV-24: going to the background through the platform channel '
      'saves once, before suspending', (tester) async {
    final controller = LifecycleController(Graph());
    final log = <String>[];
    for (final transition in LifecycleTransition.values) {
      controller.on(transition, () => log.add(transition.name));
    }
    final binding = FlutterLifecycleBinding(controller);
    addTearDown(binding.dispose);
    await sendLifecycle(tester, AppLifecycleState.resumed);
    log.clear();

    // The engine reports a jump from resumed to paused; the framework
    // synthesizes inactive and hidden in between.
    await sendLifecycle(tester, AppLifecycleState.paused);
    expect(log, ['hidden', 'suspended']);
    expect(
      controller.state.peek(),
      AppLifecycle.fromRaw(RawLifecycleState.paused),
    );

    await sendLifecycle(tester, AppLifecycleState.resumed);
    expect(log, ['hidden', 'suspended', 'resumedFromSuspension', 'visible']);
  });

  testWidgets('starts from the binding\'s current state', (tester) async {
    await sendLifecycle(tester, AppLifecycleState.hidden);
    final controller = LifecycleController(Graph());
    final binding = FlutterLifecycleBinding(controller);
    addTearDown(binding.dispose);
    expect(controller.state.peek().visible, isFalse);
  });

  testWidgets('web: a page opened in a background tab starts hidden', (
    tester,
  ) async {
    await sendLifecycle(tester, AppLifecycleState.resumed);
    final controller = LifecycleController(Graph());
    final binding = FlutterLifecycleBinding(
      controller,
      isWeb: true,
      isDocumentHidden: () => true,
    );
    addTearDown(binding.dispose);
    expect(controller.state.peek().visible, isFalse);
  });

  testWidgets('web: a visible page is left as reported', (tester) async {
    await sendLifecycle(tester, AppLifecycleState.resumed);
    final controller = LifecycleController(Graph());
    final binding = FlutterLifecycleBinding(
      controller,
      isWeb: true,
      isDocumentHidden: () => false,
    );
    addTearDown(binding.dispose);
    expect(controller.state.peek(), AppLifecycle.running);
  });

  testWidgets('after dispose, events no longer reach the controller', (
    tester,
  ) async {
    await sendLifecycle(tester, AppLifecycleState.resumed);
    final controller = LifecycleController(Graph());
    FlutterLifecycleBinding(controller).dispose();
    await sendLifecycle(tester, AppLifecycleState.hidden);
    expect(controller.state.peek(), AppLifecycle.running);
    // Leave the test binding resumed for the next test.
    await sendLifecycle(tester, AppLifecycleState.resumed);
  });
}

// End-to-end test for the example app, run on real targets:
//   flutter test integration_test -d <macos|linux|windows|ios|android id>
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/app_test.dart -d web-server  (web)
//
// It drives orvo through the real engine on each platform: taps update a
// source, a derived node and an effect re-render through the frame-aware
// scheduler, and a lifecycle message sent through the platform channel runs
// the save hook (INV-24).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orvo_example/main.dart';

Future<void> sendLifecycle(WidgetTester tester, AppLifecycleState state) =>
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.lifecycle.name,
      SystemChannels.lifecycle.codec.encodeMessage(state.toString()),
      (_) {},
    );

String textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('taps update derived state, hiding the app saves it', (
    tester,
  ) async {
    final store = CounterStore();
    await tester.pumpWidget(OrvoExampleApp(store: store));
    await tester.pumpAndSettle();
    expect(textOf(tester, 'count'), 'count: 0');
    expect(textOf(tester, 'saved'), 'saved: -');

    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('increment')));
      await tester.pumpAndSettle();
    }
    expect(textOf(tester, 'count'), 'count: 3');
    expect(textOf(tester, 'doubled'), 'doubled: 6');

    // Hiding the app runs the save hook synchronously (INV-24); the
    // framework synthesizes the intermediate states from the message.
    // No frame is awaited while hidden: Flutter disables frames for hidden,
    // paused and detached (scheduler/binding.dart), so on a real device a
    // pump would wait forever.
    await sendLifecycle(tester, AppLifecycleState.resumed);
    await sendLifecycle(tester, AppLifecycleState.hidden);
    expect(store.saved.peek(), 3, reason: 'saved as soon as it was hidden');

    // Visible again: frames resume and the UI shows the saved value.
    await sendLifecycle(tester, AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(textOf(tester, 'saved'), 'saved: 3');

    await tester.tap(find.byKey(const Key('increment')));
    await tester.pumpAndSettle();
    expect(textOf(tester, 'count'), 'count: 4');
    expect(textOf(tester, 'saved'), 'saved: 3', reason: 'saved only on hide');
  });
}

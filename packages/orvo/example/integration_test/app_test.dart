// End-to-end test of the notes example on real targets:
//   flutter test integration_test -d <macos|linux|windows|ios|android id>
//   flutter drive --profile --driver=test_driver/integration_test.dart \
//     --target=integration_test/app_test.dart -d <device>  (AOT, no asserts)
//   flutter drive --release ... -d web-server  (web)
//
// A user flow through the public API: the list loads asynchronously, a tap
// adds a note through a queued action, typing searches through a debounced
// action, and hiding the app saves a snapshot (INV-24).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo_example/main.dart';

Future<void> sendLifecycle(WidgetTester tester, AppLifecycleState state) =>
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.lifecycle.name,
      SystemChannels.lifecycle.codec.encodeMessage(state.toString()),
      (_) {},
    );

String statusText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('status'))).data!;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // `tester.enterText` without a registered TestTextInput sends text to
  // client id -1, which the framework accepts only in debug builds (an
  // assert in services/text_input.dart). Registering it makes text entry
  // work in profile and release builds too (flutter/flutter#161417).
  binding.testTextInput.register();

  testWidgets('load, add, search, and save on hide', (tester) async {
    final repo = NotesRepository()..latency = const Duration(milliseconds: 50);
    await tester.pumpWidget(
      OrvoScope(
        overrides: [repository.overrideWithValue(repo)],
        child: const NotesApp(),
      ),
    );

    // Async load: loading first, then the three notes.
    expect(statusText(tester), 'Loading…');
    await tester.pumpAndSettle();
    expect(statusText(tester), 'Up to date');
    expect(find.byType(ListTile), findsNWidgets(3));

    // Add a note through the queued action; the list reloads.
    await tester.tap(find.byKey(const Key('add')));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNWidgets(4));

    // Search: typing is debounced (300 ms), then the list filters. Only the
    // final result is checked here: e2e runs in real time, and entering text
    // can itself take longer than the debounce on some targets (iOS), so an
    // "still typing" check would be timing-dependent. The debounce timing is
    // verified deterministically with fake_async in test/api/action_test.dart.
    await tester.enterText(find.byKey(const Key('search')), 'ada');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    expect(find.text('Call Ada'), findsOneWidget);

    // Hiding the app saves synchronously (INV-24). No frame is awaited
    // while hidden: Flutter disables frames then.
    await sendLifecycle(tester, AppLifecycleState.resumed);
    await sendLifecycle(tester, AppLifecycleState.hidden);
    expect(repo.savedSnapshot, hasLength(4));
    await sendLifecycle(tester, AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  });
}

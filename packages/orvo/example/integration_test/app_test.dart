// End-to-end test for the example app, run on real targets:
//   flutter test integration_test -d <macos|linux|windows|ios|android id>
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/app_test.dart -d chrome   (web)
//
// Phase 0: orvo has no public API yet, so this proves the app built with
// orvo boots and renders on each platform. Scenarios that exercise orvo
// (state updates, lifecycle, persistence) are added from F0.3 on.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:orvo_example/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('app boots and renders the first frame', (tester) async {
    await tester.pumpWidget(const OrvoExampleApp());
    await tester.pumpAndSettle();
    expect(find.text('orvo: Phase 0'), findsOneWidget);
  });
}

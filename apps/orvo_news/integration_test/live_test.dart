// Smoke test against the live Hacker News and Algolia APIs:
//   flutter test integration_test/live_test.dart -d <device>
//
// It needs the network and the real services, so it is not part of CI; it
// shows that the app works on a target against the real backend.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo_news/src/state.dart';
import 'package:orvo_news/src/storage.dart';
import 'package:orvo_news/src/ui.dart';

Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
  final end = DateTime.now().add(const Duration(seconds: 30));
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(end)) fail('timed out waiting for $finder');
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.testTextInput.register();

  testWidgets('feed, story and search against the live API', (tester) async {
    await tester.pumpWidget(
      OrvoScope(
        overrides: [store.overrideWithValue(MemoryStore())],
        child: const NewsApp(),
      ),
    );

    await pumpUntil(tester, find.byType(StoryTile));
    expect(find.byType(StoryTile), findsWidgets);

    await tester.tap(find.byType(StoryTile).first);
    await pumpUntil(tester, find.byKey(const Key('thread')));

    await tester.pageBack();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const Key('nav-search')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byKey(const Key('search-field')), 'flutter');
    await pumpUntil(
      tester,
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('hit-'),
      ),
    );
  });
}
